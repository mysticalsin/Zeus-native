import AppKit
import AVFoundation
import CoreGraphics
import CoreText
import ImageIO
import Observation
import PDFKit
import SwiftUI
import UniformTypeIdentifiers
import Vision
import ZeusCore

private final class ActiveExportBox: @unchecked Sendable {
    private let lock = NSLock()
    private var session: AVAssetExportSession?
    private var canceled = false

    func install(_ session: AVAssetExportSession) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if canceled {
            session.cancelExport()
            return false
        }
        self.session = session
        return true
    }

    func clear() {
        lock.lock()
        session = nil
        lock.unlock()
    }

    func cancel() {
        lock.lock()
        canceled = true
        let current = session
        session = nil
        lock.unlock()
        current?.cancelExport()
    }
}

/// Strictly on-device Local Media Tools (#56):
/// - Video compress & trim (`AVAssetExportSession`)
/// - Batch image convert, resize, and watermark (`ImageIO` + `CGContext`)
/// - GIF maker from local video (`AVAssetImageGenerator` + `CGImageDestination`)
/// - Local image & PDF OCR (`Vision` + `PDFKit`)
///
/// Zero cloud uploads, zero background work at launch.
@MainActor
@Observable
final class MediaToolsController {
    static let shared = MediaToolsController()

    enum Tab: String, CaseIterable, Identifiable {
        case video = "Video"
        case images = "Images"
        case gif = "GIF"
        case ocr = "OCR"
        var id: String { rawValue }
    }

    enum StatusTone {
        case neutral
        case success
        case error
    }

    private(set) var isVisible = false
    private(set) var busy = false
    private(set) var statusMessage: String?
    private(set) var statusTone: StatusTone = .neutral
    private(set) var ocrOutputText: String = ""
    private(set) var lastOutputURLs: [URL] = []

    var selectedTab: Tab = .video
    var videoPreset: MediaToolsPolicy.VideoCompressPreset = .medium
    var videoTrimStart: Double = 0
    var videoTrimEndText: String = ""
    var imageFormat: MediaToolsPolicy.ImageOutputFormat = .jpeg
    var imageQuality: Double = 0.85
    var imageMaxLongSideText: String = "1920"
    var imageWatermarkText: String = ""
    var gifFPS: Double = 12
    var gifMaxWidth: Int = 720
    var gifStartSeconds: Double = 0
    var gifEndSecondsText: String = ""

    @ObservationIgnored private var window: NSWindow?
    @ObservationIgnored private var closeObserver: NSObjectProtocol?
    @ObservationIgnored private weak var topBar: TopBarModel?
    @ObservationIgnored private var activeJobTask: Task<Void, Never>?
    @ObservationIgnored private var activeExportBox: ActiveExportBox?
    @ObservationIgnored private var jobGeneration: UInt64 = 0

    func open(topBar: TopBarModel, tab: Tab = .video) {
        guard !TopBarStyle.isSnapshot else { return }
        self.topBar = topBar
        selectedTab = tab
        let size = NSSize(width: 560, height: 420)
        let screen = NSScreen.main
        let origin = screen.map {
            NSPoint(x: $0.visibleFrame.midX - size.width / 2, y: $0.visibleFrame.midY - size.height / 2)
        } ?? NSPoint(x: 280, y: 200)
        let win = window ?? NSWindow(
            contentRect: NSRect(origin: origin, size: size),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        ZeusWindowSharing.applyCurrent(to: win)
        win.isReleasedWhenClosed = false
        win.title = "Zeus Media Tools"
        win.minSize = NSSize(width: 480, height: 360)
        win.contentView = NSHostingView(rootView: MediaToolsStudioView(controller: self))
        ZeusWindowSharing.apply(to: win, visibleInShare: false, surface: .zeusStandard)
        if let closeObserver { NotificationCenter.default.removeObserver(closeObserver) }
        closeObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification,
            object: win,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.isVisible = false }
        }
        window = win
        NSApp.activate(ignoringOtherApps: true)
        win.makeKeyAndOrderFront(nil)
        isVisible = true
    }

    func close() {
        isVisible = false
        if let closeObserver { NotificationCenter.default.removeObserver(closeObserver) }
        closeObserver = nil
        window?.orderOut(nil)
    }

    func cancelActiveJob() {
        guard busy else { return }
        jobGeneration &+= 1
        activeExportBox?.cancel()
        activeExportBox = nil
        activeJobTask?.cancel()
        activeJobTask = nil
        busy = false
        statusMessage = "Canceled."
        statusTone = .neutral
    }

    func handleDroppedFiles(_ urls: [URL]) {
        guard !busy, !urls.isEmpty else { return }
        let videoExts: Set<String> = ["mp4", "mov", "m4v", "mkv", "webm", "avi"]
        let imageExts: Set<String> = ["png", "jpg", "jpeg", "webp", "heic", "heif", "tiff", "tif", "bmp", "gif"]
        let exts = urls.map { $0.pathExtension.lowercased() }

        if selectedTab == .ocr, urls.contains(where: { MediaToolsPolicy.isSupportedOCRFile(extension: $0.pathExtension.lowercased()) }) {
            runLocalOCR(urls: urls)
            return
        }
        if let firstVideo = urls.first(where: { videoExts.contains($0.pathExtension.lowercased()) }) {
            if selectedTab == .gif {
                makeGIF(fromVideoURL: firstVideo)
            } else {
                selectedTab = .video
                compressVideo(inputURL: firstVideo)
            }
            return
        }
        let images = urls.filter { imageExts.contains($0.pathExtension.lowercased()) }
        if !images.isEmpty {
            if selectedTab == .ocr {
                runLocalOCR(urls: images)
            } else {
                selectedTab = .images
                convertImages(urls: images)
            }
            return
        }
        if exts.contains("pdf") {
            selectedTab = .ocr
            runLocalOCR(urls: urls)
            return
        }
        statusMessage = "Unsupported file type for Media Tools."
        statusTone = .error
    }

    func copyOCRText() {
        guard !ocrOutputText.isEmpty else { return }
        if let topBar {
            ScreenUtilitiesController.copyPlainString(ocrOutputText, topBar: topBar)
        } else {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(ocrOutputText, forType: .string)
        }
    }

    // MARK: Video Compress & Trim

    func pickAndCompressVideo() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.movie, .mpeg4Movie, .quickTimeMovie]
        panel.prompt = "Compress"
        guard panel.runModal() == .OK, let input = panel.url else { return }
        compressVideo(inputURL: input)
    }

    func compressVideo(inputURL: URL) {
        guard !busy else { return }
        jobGeneration &+= 1
        let gen = jobGeneration
        let exportBox = ActiveExportBox()
        activeExportBox = exportBox
        busy = true
        statusTone = .neutral
        statusMessage = "Compressing \(inputURL.lastPathComponent)…"
        let preset = videoPreset
        let trimStart = videoTrimStart
        let trimEnd = Double(videoTrimEndText.trimmingCharacters(in: .whitespaces))
        activeJobTask = Task { @MainActor [weak self] in
            let worker = Task.detached(priority: .userInitiated) {
                await Self.runVideoExport(
                    inputURL: inputURL,
                    preset: preset,
                    trimStart: trimStart,
                    trimEnd: trimEnd,
                    exportBox: exportBox
                )
            }
            let result = await withTaskCancellationHandler {
                await worker.value
            } onCancel: {
                exportBox.cancel()
                worker.cancel()
            }
            guard let self, self.jobGeneration == gen else { return }
            self.activeJobTask = nil
            self.activeExportBox = nil
            self.busy = false
            switch result {
            case .success(let outURL):
                self.lastOutputURLs = [outURL]
                self.statusTone = .success
                self.statusMessage = "Saved \(outURL.lastPathComponent)."
                self.topBar?.show(.hint("Compressed video saved."))
            case .failure(let err):
                self.statusTone = .error
                self.statusMessage = err.localizedDescription
            }
        }
    }

    private struct MediaToolError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    private nonisolated static func runVideoExport(
        inputURL: URL,
        preset: MediaToolsPolicy.VideoCompressPreset,
        trimStart: Double,
        trimEnd: Double?,
        exportBox: ActiveExportBox
    ) async -> Result<URL, MediaToolError> {
        defer { exportBox.clear() }
        if Task.isCancelled { return .failure(MediaToolError(message: "Canceled.")) }
        let asset = AVURLAsset(url: inputURL)
        guard let durationTime = try? await asset.load(.duration) else {
            return .failure(MediaToolError(message: "Could not read video duration."))
        }
        if Task.isCancelled { return .failure(MediaToolError(message: "Canceled.")) }
        guard let spec = MediaToolsPolicy.validateTrim(start: trimStart, end: trimEnd, totalDuration: durationTime.seconds) else {
            return .failure(MediaToolError(message: "Trim range is too short."))
        }
        let outputURL = uniqueURL(
            in: inputURL.deletingLastPathComponent(),
            filename: MediaToolsPolicy.outputFilename(
                stem: inputURL.deletingPathExtension().lastPathComponent,
                suffix: "compressed",
                fileExtension: "mp4"
            )
        )
        let chosenPreset = preset.avExportPresetName
        guard let session = AVAssetExportSession(asset: asset, presetName: chosenPreset)
            ?? AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetMediumQuality) else {
            return .failure(MediaToolError(message: "Could not initialize video exporter."))
        }
        session.shouldOptimizeForNetworkUse = true
        session.timeRange = CMTimeRange(
            start: CMTime(seconds: spec.start, preferredTimescale: 600),
            duration: CMTime(seconds: spec.duration, preferredTimescale: 600)
        )
        if #available(macOS 15.0, *) {
            guard exportBox.install(session) else {
                return .failure(MediaToolError(message: "Canceled."))
            }
            do {
                try await session.export(to: outputURL, as: .mp4)
                if Task.isCancelled {
                    try? FileManager.default.removeItem(at: outputURL)
                    return .failure(MediaToolError(message: "Canceled."))
                }
                return .success(outputURL)
            } catch {
                try? FileManager.default.removeItem(at: outputURL)
                return .failure(MediaToolError(message: Task.isCancelled ? "Canceled." : error.localizedDescription))
            }
        } else {
            session.outputURL = outputURL
            session.outputFileType = .mp4
            guard exportBox.install(session) else {
                return .failure(MediaToolError(message: "Canceled."))
            }
            await session.export()
            if session.status == .completed && !Task.isCancelled {
                return .success(outputURL)
            }
            try? FileManager.default.removeItem(at: outputURL)
            if session.status == .cancelled || Task.isCancelled {
                return .failure(MediaToolError(message: "Canceled."))
            }
            return .failure(MediaToolError(message: session.error?.localizedDescription ?? "Video export failed."))
        }
    }

    // MARK: Batch Image Convert, Resize & Watermark

    func pickAndConvertImages() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.image]
        panel.prompt = "Convert"
        guard panel.runModal() == .OK, !panel.urls.isEmpty else { return }
        convertImages(urls: panel.urls)
    }

    func convertImages(urls: [URL]) {
        guard !busy, !urls.isEmpty else { return }
        jobGeneration &+= 1
        let gen = jobGeneration
        busy = true
        statusTone = .neutral
        statusMessage = "Converting \(urls.count) image(s)…"
        let format = imageFormat
        let quality = imageQuality
        let maxSide = Int(imageMaxLongSideText.trimmingCharacters(in: .whitespaces))
        let watermark = ScreenshotWatermark(text: imageWatermarkText)
        activeJobTask = Task { @MainActor [weak self] in
            let worker = Task.detached(priority: .userInitiated) {
                Self.runBatchImageConvert(urls: urls, format: format, quality: quality, maxLongSide: maxSide, watermark: watermark)
            }
            let outputs = await withTaskCancellationHandler {
                await worker.value
            } onCancel: {
                worker.cancel()
            }
            guard let self, self.jobGeneration == gen else { return }
            self.activeJobTask = nil
            self.busy = false
            self.lastOutputURLs = outputs
            if outputs.isEmpty {
                self.statusTone = .error
                self.statusMessage = "No images could be converted."
            } else {
                self.statusTone = .success
                self.statusMessage = "Converted \(outputs.count) of \(urls.count) images to \(format.rawValue)."
                self.topBar?.show(.hint("Converted \(outputs.count) image(s)."))
            }
        }
    }

    nonisolated static func runBatchImageConvert(
        urls: [URL],
        format: MediaToolsPolicy.ImageOutputFormat,
        quality: Double,
        maxLongSide: Int?,
        watermark: ScreenshotWatermark
    ) -> [URL] {
        var written: [URL] = []
        for url in urls {
            if Task.isCancelled { break }
            guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let cgImage = CGImageSourceCreateImageAtIndex(src, 0, nil) else { continue }
            guard let dims = MediaToolsPolicy.scaledDimensions(
                width: cgImage.width,
                height: cgImage.height,
                maxLongSide: maxLongSide
            ) else { continue }

            var finalImage = cgImage
            if dims.width != cgImage.width || dims.height != cgImage.height || watermark.isActive {
                if let resized = redraw(cgImage, width: dims.width, height: dims.height, watermark: watermark) {
                    finalImage = resized
                }
            }
            let outURL = uniqueURL(
                in: url.deletingLastPathComponent(),
                filename: MediaToolsPolicy.outputFilename(
                    stem: url.deletingPathExtension().lastPathComponent,
                    suffix: "converted",
                    fileExtension: format.fileExtension
                )
            )
            if CaptureEditorController.writeImage(finalImage, to: outURL, format: format, quality: quality) {
                written.append(outURL)
            }
        }
        return written
    }

    private nonisolated static func redraw(_ image: CGImage, width: Int, height: Int, watermark: ScreenshotWatermark) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                  data: nil,
                  width: width,
                  height: height,
                  bitsPerComponent: 8,
                  bytesPerRow: 0,
                  space: space,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else { return nil }
        ctx.interpolationQuality = .high
        let rect = CGRect(x: 0, y: 0, width: width, height: height)
        ctx.draw(image, in: rect)
        if watermark.isActive {
            let fontSize = max(14, CGFloat(width) * 0.025)
            let font = CTFontCreateUIFontForLanguage(.system, fontSize, nil) ?? CTFontCreateWithName("HelveticaNeue-Medium" as CFString, fontSize, nil)
            let color = CGColor(srgbRed: 1, green: 1, blue: 1, alpha: CGFloat(watermark.opacity))
            let attrs: [NSAttributedString.Key: Any] = [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): color,
            ]
            let attributed = NSAttributedString(string: watermark.text, attributes: attrs)
            let line = CTLineCreateWithAttributedString(attributed)
            let inset = max(14, CGFloat(width) * 0.025)
            ctx.textPosition = CGPoint(x: inset, y: inset)
            CTLineDraw(line, ctx)
        }
        return ctx.makeImage()
    }

    // MARK: GIF Maker

    func pickVideoAndMakeGIF() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.movie, .mpeg4Movie, .quickTimeMovie]
        panel.prompt = "Make GIF"
        guard panel.runModal() == .OK, let input = panel.url else { return }
        makeGIF(fromVideoURL: input)
    }

    func makeGIF(fromVideoURL inputURL: URL) {
        guard !busy else { return }
        jobGeneration &+= 1
        let gen = jobGeneration
        busy = true
        statusTone = .neutral
        statusMessage = "Creating GIF…"
        let start = gifStartSeconds
        let end = Double(gifEndSecondsText.trimmingCharacters(in: .whitespaces))
        let fps = gifFPS
        let maxW = gifMaxWidth
        activeJobTask = Task { @MainActor [weak self] in
            let worker = Task.detached(priority: .userInitiated) {
                await Self.runGIFMaker(inputURL: inputURL, start: start, end: end, fps: fps, maxLongSide: maxW)
            }
            let result = await withTaskCancellationHandler {
                await worker.value
            } onCancel: {
                worker.cancel()
            }
            guard let self, self.jobGeneration == gen else { return }
            self.activeJobTask = nil
            self.busy = false
            switch result {
            case .success(let outURL):
                self.lastOutputURLs = [outURL]
                self.statusTone = .success
                self.statusMessage = "Saved \(outURL.lastPathComponent)."
                self.topBar?.show(.hint("GIF saved."))
            case .failure(let err):
                self.statusTone = .error
                self.statusMessage = err.localizedDescription
            }
        }
    }

    private nonisolated static func runGIFMaker(
        inputURL: URL,
        start: Double,
        end: Double?,
        fps: Double,
        maxLongSide: Int
    ) async -> Result<URL, MediaToolError> {
        if Task.isCancelled { return .failure(MediaToolError(message: "Canceled.")) }
        let asset = AVURLAsset(url: inputURL)
        guard let durationTime = try? await asset.load(.duration),
              let plan = MediaToolsPolicy.gifPlan(start: start, end: end, totalDuration: durationTime.seconds, fps: fps, maxLongSide: maxLongSide) else {
            return .failure(MediaToolError(message: "Could not plan GIF frames for this video."))
        }
        let outURL = uniqueURL(
            in: inputURL.deletingLastPathComponent(),
            filename: MediaToolsPolicy.outputFilename(
                stem: inputURL.deletingPathExtension().lastPathComponent,
                suffix: "clip",
                fileExtension: "gif"
            )
        )
        guard let dest = CGImageDestinationCreateWithURL(outURL as CFURL, UTType.gif.identifier as CFString, plan.times.count, nil) else {
            return .failure(MediaToolError(message: "Could not create GIF destination."))
        }
        CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFLoopCount as String: 0]] as CFDictionary)
        let frameProps: [String: Any] = [kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFDelayTime as String: plan.frameDelay]]

        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: plan.maxLongSide, height: plan.maxLongSide)
        let times = plan.times.map { CMTime(seconds: $0, preferredTimescale: 600) }
        var added = 0
        for await item in generator.images(for: times) {
            if Task.isCancelled {
                try? FileManager.default.removeItem(at: outURL)
                return .failure(MediaToolError(message: "Canceled."))
            }
            if let img = try? item.image {
                CGImageDestinationAddImage(dest, img, frameProps as CFDictionary)
                added += 1
            }
        }
        guard added > 0, CGImageDestinationFinalize(dest) else {
            try? FileManager.default.removeItem(at: outURL)
            return .failure(MediaToolError(message: "Could not finalize GIF."))
        }
        return .success(outURL)
    }

    // MARK: Local Image & PDF OCR

    func pickFilesForOCR() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.image, .pdf]
        panel.prompt = "Extract Text"
        guard panel.runModal() == .OK, !panel.urls.isEmpty else { return }
        runLocalOCR(urls: panel.urls)
    }

    func runLocalOCR(urls: [URL]) {
        guard !busy, !urls.isEmpty else { return }
        jobGeneration &+= 1
        let gen = jobGeneration
        busy = true
        statusTone = .neutral
        statusMessage = "Extracting text from \(urls.count) file(s)…"
        activeJobTask = Task { @MainActor [weak self] in
            let worker = Task.detached(priority: .userInitiated) {
                Self.extractTextFromFiles(urls)
            }
            let combined = await withTaskCancellationHandler {
                await worker.value
            } onCancel: {
                worker.cancel()
            }
            guard let self, self.jobGeneration == gen else { return }
            self.activeJobTask = nil
            self.busy = false
            self.ocrOutputText = combined
            if combined.isEmpty {
                self.statusTone = .error
                self.statusMessage = "No text recognized."
            } else {
                self.statusTone = .success
                self.statusMessage = "Extracted \(combined.count) characters."
                self.copyOCRText()
            }
        }
    }

    nonisolated static func extractTextFromFiles(_ urls: [URL]) -> String {
        var sections: [String] = []
        for url in urls {
            if Task.isCancelled { break }
            let ext = url.pathExtension.lowercased()
            guard MediaToolsPolicy.isSupportedOCRFile(extension: ext) else { continue }
            if ext == "pdf" {
                if let text = extractTextFromPDF(url: url), !text.isEmpty {
                    sections.append(urls.count > 1 ? "[\(url.lastPathComponent)]\n\(text)" : text)
                }
            } else if let src = CGImageSourceCreateWithURL(url as CFURL, nil),
                      let img = CGImageSourceCreateImageAtIndex(src, 0, nil) {
                let text = recognizeText(on: img)
                if !text.isEmpty {
                    sections.append(urls.count > 1 ? "[\(url.lastPathComponent)]\n\(text)" : text)
                }
            }
        }
        return sections.joined(separator: "\n\n")
    }

    private nonisolated static func extractTextFromPDF(url: URL) -> String? {
        guard let doc = PDFDocument(url: url) else { return nil }
        var pages: [String] = []
        let limit = min(doc.pageCount, 40)
        for idx in 0..<limit {
            if Task.isCancelled { break }
            guard let page = doc.page(at: idx) else { continue }
            let embedded = page.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !embedded.isEmpty {
                pages.append(embedded)
                continue
            }
            // Fall back to Vision OCR on scanned image-only PDF pages.
            let bounds = page.bounds(for: .mediaBox)
            guard bounds.minX.isFinite, bounds.minY.isFinite,
                  bounds.width.isFinite, bounds.height.isFinite,
                  bounds.width > 0, bounds.height > 0 else { continue }
            let maxSide = max(bounds.width, bounds.height)
            let scale = min(CGFloat(2.0), CGFloat(4096.0) / maxSide)
            guard scale.isFinite, scale > 0 else { continue }
            let w = min(4096, max(1, Int((bounds.width * scale).rounded())))
            let h = min(4096, max(1, Int((bounds.height * scale).rounded())))
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { continue }
            ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
            ctx.scaleBy(x: scale, y: scale)
            ctx.translateBy(x: -bounds.minX, y: -bounds.minY)
            page.draw(with: .mediaBox, to: ctx)
            if let rendered = ctx.makeImage() {
                let ocr = recognizeText(on: rendered)
                if !ocr.isEmpty { pages.append(ocr) }
            }
        }
        return pages.joined(separator: "\n\n")
    }

    private nonisolated static func recognizeText(on image: CGImage) -> String {
        let req = VNRecognizeTextRequest()
        req.recognitionLevel = .accurate
        req.usesLanguageCorrection = true
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        do {
            try handler.perform([req])
            return (req.results ?? [])
                .compactMap { $0.topCandidates(1).first?.string }
                .joined(separator: "\n")
                .trimmingCharacters(in: .whitespacesAndNewlines)
        } catch {
            return ""
        }
    }

    private nonisolated static func uniqueURL(in dir: URL, filename: String) -> URL {
        let fm = FileManager.default
        var candidate = dir.appendingPathComponent(filename)
        if !fm.fileExists(atPath: candidate.path) { return candidate }
        let stem = candidate.deletingPathExtension().lastPathComponent
        let ext = candidate.pathExtension
        var n = 2
        while fm.fileExists(atPath: candidate.path) {
            candidate = dir.appendingPathComponent("\(stem)-\(n).\(ext)")
            n += 1
        }
        return candidate
    }
}

private struct MediaToolsStudioView: View {
    @Bindable var controller: MediaToolsController
    @State private var dropTargeted = false
    @State private var copiedOCR = false

    private var statusColor: Color {
        switch controller.statusTone {
        case .neutral: Theme.cloudSecondary
        case .success: Theme.leaf
        case .error: Theme.danger
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Tool", selection: $controller.selectedTab) {
                ForEach(MediaToolsController.Tab.allCases) { tab in
                    Text(tab.rawValue).tag(tab)
                }
            }
            .pickerStyle(.segmented)

            switch controller.selectedTab {
            case .video: videoTab
            case .images: imagesTab
            case .gif: gifTab
            case .ocr: ocrTab
            }

            Spacer(minLength: 4)

            if let msg = controller.statusMessage {
                HStack(spacing: 8) {
                    if controller.busy { ProgressView().controlSize(.small) }
                    Text(msg)
                        .font(TopBarStyle.label(11))
                        .foregroundStyle(statusColor)
                        .lineLimit(2)
                    Spacer()
                    if controller.busy {
                        Button("Cancel") { controller.cancelActiveJob() }
                            .buttonStyle(GSButtonStyle(destructive: true))
                    } else if let first = controller.lastOutputURLs.first {
                        Button("Reveal") { NSWorkspace.shared.activateFileViewerSelecting(controller.lastOutputURLs) }
                            .buttonStyle(GSButtonStyle())
                        Button("Share") { FloatingShelfController.shared.shareItems(controller.lastOutputURLs) }
                            .buttonStyle(GSButtonStyle())
                            .help("Share \(first.lastPathComponent)")
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(hex: 0x11131A))
        .overlay(
            RoundedRectangle(cornerRadius: 0)
                .strokeBorder(dropTargeted ? Theme.accent : .clear, lineWidth: 2)
        )
        .preferredColorScheme(.dark)
        .onDrop(of: [.fileURL], isTargeted: $dropTargeted) { providers in
            guard !controller.busy else { return false }
            let target = controller
            let group = DispatchGroup()
            let collector = DroppedURLCollector()
            for provider in providers {
                if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                    group.enter()
                    provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                        defer { group.leave() }
                        if let data = item as? Data, let url = URL(dataRepresentation: data, relativeTo: nil) {
                            collector.append(url)
                        } else if let url = item as? URL {
                            collector.append(url)
                        }
                    }
                }
            }
            group.notify(queue: .main) {
                let urls = collector.snapshot()
                MainActor.assumeIsolated { target.handleDroppedFiles(urls) }
            }
            return true
        }
    }

    private var videoTab: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("Preset", selection: $controller.videoPreset) {
                ForEach(MediaToolsPolicy.VideoCompressPreset.allCases) { p in
                    Text(p.rawValue).tag(p)
                }
            }
            HStack(spacing: 10) {
                Text("Start (s)").font(TopBarStyle.label(11))
                TextField("0", value: $controller.videoTrimStart, format: .number)
                    .font(TopBarStyle.label(12).monospacedDigit())
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 70)
                Text("End (s, optional)").font(TopBarStyle.label(11))
                TextField("Full", text: $controller.videoTrimEndText)
                    .font(TopBarStyle.label(12).monospacedDigit())
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 70)
            }
            HStack(spacing: 10) {
                Button("Choose Video & Compress…") { controller.pickAndCompressVideo() }
                    .buttonStyle(GSButtonStyle())
                    .disabled(controller.busy)
                Text("Or drop a video anywhere in this window")
                    .font(TopBarStyle.label(10.5))
                    .foregroundStyle(Theme.cloudQuiet)
            }
        }
    }

    private var imagesTab: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("Format", selection: $controller.imageFormat) {
                ForEach(MediaToolsPolicy.ImageOutputFormat.allCases) { fmt in
                    Text(fmt.rawValue).tag(fmt)
                }
            }
            if controller.imageFormat.supportsLossyQuality {
                HStack {
                    Text("Quality \(Int((controller.imageQuality * 100).rounded()))%")
                        .font(TopBarStyle.label(11).monospacedDigit())
                    Slider(value: $controller.imageQuality, in: 0.3...1.0)
                }
            }
            HStack(spacing: 10) {
                Text("Max edge (px)").font(TopBarStyle.label(11))
                TextField("1920", text: $controller.imageMaxLongSideText)
                    .font(TopBarStyle.label(12).monospacedDigit())
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 90)
                Text("Watermark").font(TopBarStyle.label(11))
                TextField("Optional", text: $controller.imageWatermarkText)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 140)
            }
            HStack(spacing: 10) {
                Button("Choose Images & Convert…") { controller.pickAndConvertImages() }
                    .buttonStyle(GSButtonStyle())
                    .disabled(controller.busy)
                Text("Or drop images anywhere in this window")
                    .font(TopBarStyle.label(10.5))
                    .foregroundStyle(Theme.cloudQuiet)
            }
        }
    }

    private var gifTab: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("FPS \(Int(controller.gifFPS.rounded()))")
                    .font(TopBarStyle.label(11).monospacedDigit())
                Slider(value: $controller.gifFPS, in: 4...24, step: 1)
            }
            HStack(spacing: 10) {
                Text("Max width").font(TopBarStyle.label(11))
                TextField("720", value: $controller.gifMaxWidth, format: .number)
                    .font(TopBarStyle.label(12).monospacedDigit())
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 70)
                Text("Start (s)").font(TopBarStyle.label(11))
                TextField("0", value: $controller.gifStartSeconds, format: .number)
                    .font(TopBarStyle.label(12).monospacedDigit())
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 60)
                Text("End (s)").font(TopBarStyle.label(11))
                TextField("Auto", text: $controller.gifEndSecondsText)
                    .font(TopBarStyle.label(12).monospacedDigit())
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 60)
            }
            HStack(spacing: 10) {
                Button("Choose Video & Make GIF…") { controller.pickVideoAndMakeGIF() }
                    .buttonStyle(GSButtonStyle())
                    .disabled(controller.busy)
                Text("Or drop a video anywhere in this window")
                    .font(TopBarStyle.label(10.5))
                    .foregroundStyle(Theme.cloudQuiet)
            }
        }
    }

    private var ocrTab: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Button("Choose Images or PDFs…") { controller.pickFilesForOCR() }
                    .buttonStyle(GSButtonStyle())
                    .disabled(controller.busy)
                if !controller.ocrOutputText.isEmpty {
                    Button {
                        controller.copyOCRText()
                        copiedOCR = true
                        Task { @MainActor in
                            try? await Task.sleep(for: .seconds(1.2))
                            copiedOCR = false
                        }
                    } label: {
                        Label(copiedOCR ? "Copied" : "Copy Text", systemImage: copiedOCR ? "checkmark" : "doc.on.doc")
                    }
                    .buttonStyle(GSButtonStyle())
                }
            }
            ScrollView {
                if controller.ocrOutputText.isEmpty {
                    Text("Drop images or PDFs here, or choose files to extract text locally.")
                        .font(TopBarStyle.label(11.5))
                        .foregroundStyle(Theme.cloudQuiet)
                        .frame(maxWidth: .infinity, minHeight: 150, alignment: .center)
                } else {
                    Text(controller.ocrOutputText)
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(Theme.cloudPrimary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(8)
                }
            }
            .frame(minHeight: 170)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.white.opacity(0.04)))
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
        }
    }
}

private final class DroppedURLCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [URL] = []

    func append(_ url: URL) {
        lock.lock()
        items.append(url)
        lock.unlock()
    }

    func snapshot() -> [URL] {
        lock.lock()
        defer { lock.unlock() }
        return items
    }
}
