import AppKit
import CoreGraphics
import CoreImage
import CoreText
import ImageIO
import Observation
import ScreenCaptureKit
import SwiftUI
import UniformTypeIdentifiers
import ZeusCore

/// Unified Screen Capture Selector (#50), Full Screenshot Capture + Native Editor + Pin-on-Screen (#51),
/// and Opt-In User-Configured Expiring Link Uploader (#51/#52).
///
/// Nothing starts at launch and zero TCC prompts are triggered until the person clicks a capture action.
@MainActor
@Observable
final class CaptureEditorController {
    static let shared = CaptureEditorController()

    private(set) var selectorVisible = false
    private(set) var editorVisible = false
    private(set) var isScrollingCapture = false
    private(set) var scrollingFrameCount = 0
    private(set) var editorImage: CGImage?
    private(set) var renderedPreview: CGImage?
    private(set) var statusNote: String?
    private(set) var uploadingLink = false
    private(set) var pinnedWindowCount = 0

    var selectedTool: ScreenshotTool = .arrow
    var selectedColorHex: String = "#F59E0B"
    var strokeWidth: Double = 3.0
    var pendingTextLabel: String = "Note"
    var state = ScreenshotEditorState() {
        didSet {
            if !suppressStateRefresh {
                schedulePreviewRefresh(debounce: nil)
            }
        }
    }

    @ObservationIgnored private var selectorPanel: BorderlessKeyPanel?
    @ObservationIgnored private var selectorKeyMonitor: Any?
    @ObservationIgnored private var selectorResignObserver: NSObjectProtocol?
    @ObservationIgnored private var editorWindow: NSWindow?
    @ObservationIgnored private var editorCloseObserver: NSObjectProtocol?
    @ObservationIgnored private var dragOverlay: CaptureDragOverlay?
    @ObservationIgnored private var dragPrepareTask: Task<Void, Never>?
    @ObservationIgnored private var scrollTask: Task<Void, Never>?
    @ObservationIgnored private var scrollGeneration: UInt64 = 0
    @ObservationIgnored private var previewRenderTask: Task<Void, Never>?
    @ObservationIgnored private var previewGeneration: UInt64 = 0
    @ObservationIgnored private var previewDirty = false
    @ObservationIgnored private var suppressStateRefresh = false
    @ObservationIgnored private var pinnedWindows: [PinnedCaptureWindow] = []
    @ObservationIgnored private weak var topBar: TopBarModel?

    // MARK: Unified Screen Capture Selector (#50)

    func toggleSelector(topBar: TopBarModel) {
        if selectorVisible {
            closeSelector()
        } else {
            openSelector(topBar: topBar)
        }
    }

    func openSelector(topBar: TopBarModel) {
        guard !TopBarStyle.isSnapshot else { return }
        self.topBar = topBar
        let size = NSSize(width: 600, height: 112)
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        let origin = screen.map {
            NSPoint(x: $0.visibleFrame.midX - size.width / 2, y: $0.visibleFrame.minY + 120)
        } ?? NSPoint(x: 260, y: 180)
        let rect = NSRect(origin: origin, size: size)
        let host = selectorPanel ?? BorderlessKeyPanel(
            contentRect: rect,
            nonActivating: true,
            level: NSWindow.Level(rawValue: GlanceTopBar.windowLayer + 2)
        )
        host.onCancel = { [weak self] in self?.closeSelector() }
        selectorPanel = host
        host.setFrame(rect, display: false)
        host.contentView = FirstMouseHostingView(rootView: CaptureSelectorHUDView(controller: self))
        ZeusWindowSharing.apply(to: host, visibleInShare: false, surface: .zeusStandard)
        if let selectorResignObserver { NotificationCenter.default.removeObserver(selectorResignObserver) }
        selectorResignObserver = nil
        NSApp.activate(ignoringOtherApps: true)
        host.makeKeyAndOrderFront(nil)
        selectorVisible = true
        installSelectorKeys(for: host)
        selectorResignObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification,
            object: host,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.closeSelector() }
        }
    }

    func closeSelector() {
        selectorVisible = false
        if let selectorKeyMonitor { NSEvent.removeMonitor(selectorKeyMonitor) }
        selectorKeyMonitor = nil
        if let selectorResignObserver { NotificationCenter.default.removeObserver(selectorResignObserver) }
        selectorResignObserver = nil
        selectorPanel?.orderOut(nil)
    }

    func runMode(_ mode: CaptureSelectorMode) {
        let tb = topBar
        closeSelector()
        guard let tb else { return }
        switch mode {
        case .screenshotArea:
            startAreaScreenshot(topBar: tb)
        case .screenshotWindow:
            startWindowScreenshot(topBar: tb)
        case .screenshotScreen:
            Task { await captureFullScreen(topBar: tb) }
        case .screenshotScrolling:
            startScrollingScreenshot(topBar: tb)
        case .recordArea:
            startAreaRecordingSelection(topBar: tb)
        case .ocr:
            ScreenUtilitiesController.shared.startRegionOCR(topBar: tb)
        case .qr:
            ScreenUtilitiesController.shared.startQRScan(topBar: tb)
        case .colorPicker:
            ScreenUtilitiesController.shared.pickColor(topBar: tb)
        }
    }

    // MARK: Capture Entrypoints

    func startAreaScreenshot(topBar: TopBarModel) {
        guard ensureScreenRecording(topBar: topBar) else { return }
        self.topBar = topBar
        beginDragSelection(topBar: topBar, modeLabel: "Drag to capture area") { [weak self] rect, screen, backing in
            guard let self, let rect, let screen else { return }
            Task { @MainActor in
                if let cropped = await self.cropOrCapture(rect: rect, on: screen, backing: backing) {
                    self.openEditor(image: cropped, topBar: topBar)
                } else {
                    topBar.show(.hint("Could not capture that screen area."))
                }
            }
        }
    }

    func startWindowScreenshot(topBar: TopBarModel) {
        guard ensureScreenRecording(topBar: topBar) else { return }
        self.topBar = topBar
        Task { @MainActor in
            let mouse = NSEvent.mouseLocation
            let primaryHeight = NSScreen.screens.first?.frame.height ?? NSScreen.main?.frame.height ?? 900
            let cgPoint = CGPoint(x: mouse.x, y: primaryHeight - mouse.y)
            let ownPID = ProcessInfo.processInfo.processIdentifier
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
                let target = content.windows.first { win in
                    win.isOnScreen
                        && win.owningApplication?.processID != ownPID
                        && win.frame.width >= 60 && win.frame.height >= 60
                        && win.frame.contains(cgPoint)
                } ?? content.windows.first { win in
                    win.isOnScreen
                        && win.owningApplication?.processID != ownPID
                        && win.frame.width >= 120 && win.frame.height >= 120
                }
                guard let target else {
                    topBar.show(.hint("No eligible window found to capture."))
                    return
                }
                let filter = SCContentFilter(desktopIndependentWindow: target)
                let scale = NSScreen.main?.backingScaleFactor ?? 2.0
                let config = SCStreamConfiguration()
                config.width = max(2, Int((target.frame.width * scale).rounded()))
                config.height = max(2, Int((target.frame.height * scale).rounded()))
                config.showsCursor = false
                let img = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
                self.openEditor(image: img, topBar: topBar)
            } catch {
                topBar.show(.hint("Could not capture window."))
            }
        }
    }

    func captureFullScreen(topBar: TopBarModel) async {
        guard ensureScreenRecording(topBar: topBar) else { return }
        self.topBar = topBar
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        guard let screen, let image = await Self.captureDisplayImage(screen: screen) else {
            topBar.show(.hint("Could not capture display."))
            return
        }
        openEditor(image: image, topBar: topBar)
    }

    /// Opt-in scrolling screenshot: drag the scroll viewport, Zeus steps frames and stitches overlaps.
    func startScrollingScreenshot(topBar: TopBarModel) {
        guard ensureScreenRecording(topBar: topBar) else { return }
        self.topBar = topBar
        beginDragSelection(topBar: topBar, modeLabel: "Drag scrollable area") { [weak self] rect, screen, _ in
            guard let self, let rect, let screen else { return }
            self.runScrollingCapture(in: rect, on: screen, topBar: topBar)
        }
    }

    func stopScrollingCapture() {
        scrollGeneration &+= 1
        scrollTask?.cancel()
        scrollTask = nil
        isScrollingCapture = false
    }

    /// Area screen recording via Recordly with a verified display-local coordinate crop (#52).
    func startAreaRecordingSelection(topBar: TopBarModel) {
        guard ensureScreenRecording(topBar: topBar) else { return }
        self.topBar = topBar
        beginDragSelection(topBar: topBar, modeLabel: "Drag area to record") { rect, screen, _ in
            guard let rect, let screen,
                  let displayID = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else { return }
            let localTopLeft = CGRect(
                x: rect.minX - screen.frame.minX,
                y: screen.frame.maxY - rect.maxY,
                width: rect.width,
                height: rect.height
            )
            guard let crop = RecordlyVerifiedRegionCrop(
                displayID: displayID,
                localTopLeftRect: localTopLeft,
                displayWidthPoints: Double(screen.frame.width),
                displayHeightPoints: Double(screen.frame.height),
                backingScale: Double(screen.backingScaleFactor)
            ) else {
                topBar.show(.hint("Drag a larger area to record."))
                return
            }
            topBar.selectedTab = .recordly
            NotchControllerBridge.controller?.openFromAccessibility()
            Task { @MainActor in
                await RecordlyController.shared.startAreaRecording(crop: crop, topBar: topBar)
            }
        }
    }

    // MARK: Screenshot Editor Window (#51)

    func openEditor(image: CGImage, topBar: TopBarModel) {
        self.topBar = topBar
        previewGeneration &+= 1
        previewRenderTask?.cancel()
        previewRenderTask = nil
        editorImage = image
        suppressStateRefresh = true
        state = ScreenshotEditorState()
        suppressStateRefresh = false
        renderedPreview = image
        previewDirty = false
        statusNote = nil
        let size = NSSize(width: 820, height: 580)
        let screen = NSScreen.main
        let origin = screen.map {
            NSPoint(x: $0.visibleFrame.midX - size.width / 2, y: $0.visibleFrame.midY - size.height / 2)
        } ?? NSPoint(x: 200, y: 160)
        let window = editorWindow ?? makeEditorWindow(frame: NSRect(origin: origin, size: size))
        editorWindow = window
        if let editorCloseObserver { NotificationCenter.default.removeObserver(editorCloseObserver) }
        editorCloseObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification,
            object: window,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.previewGeneration &+= 1
                self?.previewRenderTask?.cancel()
                self?.previewRenderTask = nil
                self?.previewDirty = false
                self?.editorVisible = false
                self?.editorImage = nil
                self?.renderedPreview = nil
            }
        }
        window.title = "Zeus Screenshot Editor"
        window.contentView = NSHostingView(rootView: ScreenshotEditorWindowView(controller: self, topBar: topBar))
        ZeusWindowSharing.apply(to: window, visibleInShare: false, surface: .zeusStandard)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        editorVisible = true
    }

    func closeEditor() {
        previewGeneration &+= 1
        previewRenderTask?.cancel()
        previewRenderTask = nil
        previewDirty = false
        editorVisible = false
        editorImage = nil
        renderedPreview = nil
        editorWindow?.orderOut(nil)
    }

    func copyRenderedToClipboard() {
        guard let img = renderedImage(), let topBar else { return }
        let nsImage = NSImage(cgImage: img, size: NSSize(width: img.width, height: img.height))
        let board = NSPasteboard.general
        topBar.suppressClipboardReceipt = true
        board.clearContents()
        board.writeObjects([nsImage])
        statusNote = "Copied image to clipboard."
        topBar.show(.hint("Screenshot copied."))
    }

    func saveRendered(format: MediaToolsPolicy.ImageOutputFormat = .png) {
        guard let img = renderedImage() else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = ScreenshotEditorState.exportFilename(fileExtension: format.fileExtension)
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if Self.writeImage(img, to: url, format: format, quality: 0.92) {
            statusNote = "Saved \(url.lastPathComponent)."
            topBar?.show(.hint("Saved \(url.lastPathComponent)."))
        } else {
            statusNote = "Could not save image."
        }
    }

    func shareRendered(anchorView: NSView? = nil) {
        guard let img = renderedImage() else { return }
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("zeus-share-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let temp = tempDir.appendingPathComponent(ScreenshotEditorState.exportFilename(fileExtension: "png"))
        guard Self.writeImage(img, to: temp, format: .png, quality: 1.0) else { return }
        FloatingShelfController.shared.shareItems([temp], anchorView: anchorView ?? editorWindow?.contentView)
    }

    func pinRenderedOnScreen() {
        guard let img = renderedImage() else { return }
        let maxW: CGFloat = 520
        let maxH: CGFloat = 400
        let scale = min(1.0, min(maxW / max(1, CGFloat(img.width)), maxH / max(1, CGFloat(img.height))))
        let size = NSSize(width: max(140, CGFloat(img.width) * scale), height: max(90, CGFloat(img.height) * scale))
        let pinned = PinnedCaptureWindow(image: img, size: size, topBar: topBar) { [weak self] closed in
            self?.pinnedWindows.removeAll { $0 === closed }
            self?.pinnedWindowCount = self?.pinnedWindows.count ?? 0
        }
        pinnedWindows.append(pinned)
        pinnedWindowCount = pinnedWindows.count
        pinned.show()
        statusNote = "Pinned on screen."
    }

    func closeAllPinned() {
        let copy = pinnedWindows
        pinnedWindows.removeAll()
        pinnedWindowCount = 0
        for win in copy { win.closePinned() }
    }

    func uploadRenderedToExpiringLink() {
        guard !uploadingLink, let img = renderedImage(), let topBar else { return }
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("zeus-upload-\(UUID().uuidString)", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        } catch {
            statusNote = "Could not stage PNG for upload."
            return
        }
        let temp = tempDir.appendingPathComponent(ScreenshotEditorState.exportFilename(fileExtension: "png"))
        guard Self.writeImage(img, to: temp, format: .png, quality: 1.0) else {
            try? FileManager.default.removeItem(at: tempDir)
            statusNote = "Could not render PNG for upload."
            return
        }
        uploadingLink = true
        statusNote = "Uploading…"
        Task { @MainActor [weak self] in
            let outcome = await ExpiringLinkUploader.upload(fileURL: temp, contentType: "image/png")
            try? FileManager.default.removeItem(at: tempDir)
            guard let self else { return }
            self.uploadingLink = false
            switch outcome {
            case .success(let shareURL):
                ScreenUtilitiesController.copyPlainString(shareURL, topBar: topBar)
                self.statusNote = "Copied link: \(shareURL)"
            case .failure(let err):
                self.statusNote = err.localizedDescription
            }
        }
    }

    func setWatermarkTextDebounced(_ text: String) {
        guard state.watermark.text != text else { return }
        // Mutate watermark text without triggering an immediate full render, then schedule one 120 ms debounced pass.
        suppressStateRefresh = true
        state.watermark.text = text
        suppressStateRefresh = false
        schedulePreviewRefresh(debounce: .milliseconds(120))
    }

    func refreshPreview() {
        schedulePreviewRefresh(debounce: nil)
    }

    private func schedulePreviewRefresh(debounce: Duration?) {
        previewGeneration &+= 1
        let gen = previewGeneration
        previewRenderTask?.cancel()
        previewRenderTask = nil
        guard let base = editorImage else {
            renderedPreview = nil
            previewDirty = false
            return
        }
        let snapshot = state
        previewDirty = true
        previewRenderTask = Task { @MainActor [weak self] in
            if let debounce {
                try? await Task.sleep(for: debounce)
                guard !Task.isCancelled else { return }
            }
            let rendered = await Task.detached(priority: .userInitiated) {
                Self.renderComposite(base: base, state: snapshot)
            }.value
            guard let self, !Task.isCancelled, self.previewGeneration == gen else { return }
            self.renderedPreview = rendered
            self.previewDirty = false
            self.previewRenderTask = nil
        }
    }

    func renderedImage() -> CGImage? {
        if let renderedPreview, !previewDirty { return renderedPreview }
        guard let editorImage else { return nil }
        previewGeneration &+= 1
        previewRenderTask?.cancel()
        previewRenderTask = nil
        let img = Self.renderComposite(base: editorImage, state: state)
        renderedPreview = img
        previewDirty = false
        return img
    }

    // MARK: High-Resolution CoreGraphics + CoreImage Renderer

    /// Maps a drag location in the displayed SwiftUI preview back to full-base-image `[0...1]` normalized space,
    /// accounting for background padding and any active crop rectangle.
    nonisolated static func mapDisplayPointToBaseNormalized(
        location: CGPoint,
        displaySize: CGSize,
        renderedSize: CGSize,
        padding: Double,
        cropRect: NormalizedRect?
    ) -> NormalizedPoint {
        let pad = Double(max(0, Int(padding.rounded())))
        let outW = max(1.0, Double(renderedSize.width))
        let outH = max(1.0, Double(renderedSize.height))
        let contentW = max(1.0, outW - pad * 2.0)
        let contentH = max(1.0, outH - pad * 2.0)
        let px = (Double(location.x) / max(1.0, Double(displaySize.width))) * outW
        let py = (Double(location.y) / max(1.0, Double(displaySize.height))) * outH
        let cx = min(max((px - pad) / contentW, 0.0), 1.0)
        let cy = min(max((py - pad) / contentH, 0.0), 1.0)
        let activeCrop: NormalizedRect
        if let cropRect, !cropRect.isEmpty {
            activeCrop = cropRect
        } else {
            activeCrop = NormalizedRect(x: 0, y: 0, width: 1, height: 1)
        }
        return NormalizedPoint(
            x: activeCrop.x + cx * activeCrop.width,
            y: activeCrop.y + cy * activeCrop.height
        )
    }

    nonisolated static func renderComposite(base: CGImage, state: ScreenshotEditorState) -> CGImage? {
        var working = base

        // 1. Apply blur / pixelate redactions in full-base normalized coordinates so they stay locked across crops.
        let redactions = state.annotations.filter { $0.kind == .blurRedact || $0.kind == .pixelateRedact }
        if !redactions.isEmpty {
            working = applyRedactions(to: working, annotations: redactions) ?? working
        }

        // 2. Draw vector annotations in full-base normalized coordinates before cropping.
        let vectors = state.annotations.filter { $0.kind != .blurRedact && $0.kind != .pixelateRedact }
        if !vectors.isEmpty,
           let space = CGColorSpace(name: CGColorSpace.sRGB),
           let annCtx = CGContext(
               data: nil,
               width: working.width,
               height: working.height,
               bitsPerComponent: 8,
               bytesPerRow: 0,
               space: space,
               bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
           ) {
            let baseRect = CGRect(x: 0, y: 0, width: working.width, height: working.height)
            annCtx.draw(working, in: baseRect)
            for ann in vectors {
                drawAnnotation(ann, in: annCtx, imageRect: baseRect)
            }
            if let annotated = annCtx.makeImage() {
                working = annotated
            }
        }

        // 3. Crop after redactions and annotations so coordinates stay consistent with base image space.
        if let crop = state.cropRect, !crop.isEmpty {
            let pb = crop.pixelBounds(imageWidth: Double(working.width), imageHeight: Double(working.height))
            let rect = CGRect(x: pb.x, y: pb.y, width: pb.width, height: pb.height).integral
            let bounds = CGRect(x: 0, y: 0, width: working.width, height: working.height)
            let clamped = rect.intersection(bounds)
            if !clamped.isNull, clamped.width >= 4, clamped.height >= 4, let cropped = working.cropping(to: clamped) {
                working = cropped
            }
        }

        // 4. Composite optional background padding, rounded corners, and watermark on the visible output.
        let pad = max(0, Int(state.padding.rounded()))
        let outW = working.width + pad * 2
        let outH = working.height + pad * 2
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                  data: nil,
                  width: outW,
                  height: outH,
                  bitsPerComponent: 8,
                  bytesPerRow: 0,
                  space: space,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else { return working }

        let fullRect = CGRect(x: 0, y: 0, width: outW, height: outH)
        if pad > 0 && state.backgroundStyle != .none {
            drawBackground(state.backgroundStyle, in: ctx, rect: fullRect)
        }

        let imageRect = CGRect(x: pad, y: pad, width: working.width, height: working.height)
        ctx.saveGState()
        if state.cornerRadius > 0 {
            let clip = CGPath(roundedRect: imageRect, cornerWidth: CGFloat(state.cornerRadius), cornerHeight: CGFloat(state.cornerRadius), transform: nil)
            ctx.addPath(clip)
            ctx.clip()
        }
        ctx.draw(working, in: imageRect)
        ctx.restoreGState()

        if state.watermark.isActive {
            drawWatermark(state.watermark, in: ctx, rect: imageRect)
        }
        return ctx.makeImage()
    }

    private nonisolated static func applyRedactions(to image: CGImage, annotations: [ScreenshotAnnotation]) -> CGImage? {
        let ciContext = CIContext(options: nil)
        var current = CIImage(cgImage: image)
        let extent = current.extent
        for ann in annotations {
            let norm = ann.boundingRect
            guard !norm.isEmpty else { continue }
            let ciRect = CGRect(
                x: extent.minX + norm.x * extent.width,
                y: extent.minY + (1.0 - norm.y - norm.height) * extent.height,
                width: norm.width * extent.width,
                height: norm.height * extent.height
            ).intersection(extent)
            guard !ciRect.isNull, ciRect.width >= 2, ciRect.height >= 2 else { continue }
            let filtered: CIImage
            if ann.kind == .pixelateRedact {
                filtered = current
                    .clampedToExtent()
                    .applyingFilter("CIPixellate", parameters: [kCIInputScaleKey: max(12.0, extent.width * 0.015)])
                    .cropped(to: ciRect)
            } else {
                filtered = current
                    .clampedToExtent()
                    .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: 18.0])
                    .cropped(to: ciRect)
            }
            current = filtered.composited(over: current)
        }
        return ciContext.createCGImage(current, from: extent)
    }

    private nonisolated static func drawBackground(_ style: ScreenshotBackgroundStyle, in ctx: CGContext, rect: CGRect) {
        let colors: [CGColor]
        switch style {
        case .none: return
        case .slate:
            colors = [CGColor(srgbRed: 0.14, green: 0.17, blue: 0.23, alpha: 1), CGColor(srgbRed: 0.09, green: 0.11, blue: 0.16, alpha: 1)]
        case .midnight:
            colors = [CGColor(srgbRed: 0.07, green: 0.10, blue: 0.20, alpha: 1), CGColor(srgbRed: 0.16, green: 0.10, blue: 0.26, alpha: 1)]
        case .aurora:
            colors = [CGColor(srgbRed: 0.06, green: 0.24, blue: 0.28, alpha: 1), CGColor(srgbRed: 0.11, green: 0.15, blue: 0.34, alpha: 1)]
        case .ember:
            colors = [CGColor(srgbRed: 0.30, green: 0.14, blue: 0.09, alpha: 1), CGColor(srgbRed: 0.14, green: 0.09, blue: 0.14, alpha: 1)]
        }
        if let space = CGColorSpace(name: CGColorSpace.sRGB),
           let gradient = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: [0, 1]) {
            ctx.drawLinearGradient(
                gradient,
                start: CGPoint(x: rect.minX, y: rect.maxY),
                end: CGPoint(x: rect.maxX, y: rect.minY),
                options: []
            )
        }
    }

    private nonisolated static func drawAnnotation(_ ann: ScreenshotAnnotation, in ctx: CGContext, imageRect: CGRect) {
        let p0 = CGPoint(x: imageRect.minX + ann.start.x * imageRect.width, y: imageRect.minY + (1.0 - ann.start.y) * imageRect.height)
        let p1 = CGPoint(x: imageRect.minX + ann.end.x * imageRect.width, y: imageRect.minY + (1.0 - ann.end.y) * imageRect.height)
        let color = cgColor(hex: ann.colorHex)
        let scale = max(1.0, imageRect.width / 800.0)
        let lineW = CGFloat(ann.strokeWidth) * scale

        ctx.saveGState()
        ctx.setStrokeColor(color)
        ctx.setFillColor(color)
        ctx.setLineWidth(lineW)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)

        switch ann.kind {
        case .rect:
            let rect = CGRect(x: min(p0.x, p1.x), y: min(p0.y, p1.y), width: abs(p1.x - p0.x), height: abs(p1.y - p0.y))
            ctx.stroke(rect)
        case .ellipse:
            let rect = CGRect(x: min(p0.x, p1.x), y: min(p0.y, p1.y), width: abs(p1.x - p0.x), height: abs(p1.y - p0.y))
            ctx.strokeEllipse(in: rect)
        case .highlight:
            let rect = CGRect(x: min(p0.x, p1.x), y: min(p0.y, p1.y), width: abs(p1.x - p0.x), height: abs(p1.y - p0.y))
            ctx.setFillColor(color.copy(alpha: 0.30) ?? color)
            ctx.fill(rect)
        case .arrow:
            ctx.move(to: p0)
            ctx.addLine(to: p1)
            ctx.strokePath()
            let angle = atan2(p1.y - p0.y, p1.x - p0.x)
            let headLen = max(14 * scale, lineW * 4)
            let left = CGPoint(x: p1.x - headLen * cos(angle - 0.45), y: p1.y - headLen * sin(angle - 0.45))
            let right = CGPoint(x: p1.x - headLen * cos(angle + 0.45), y: p1.y - headLen * sin(angle + 0.45))
            ctx.move(to: left)
            ctx.addLine(to: p1)
            ctx.addLine(to: right)
            ctx.strokePath()
        case .freehand:
            if ann.points.count >= 2 {
                let first = ann.points[0]
                ctx.move(to: CGPoint(x: imageRect.minX + first.x * imageRect.width, y: imageRect.minY + (1.0 - first.y) * imageRect.height))
                for pt in ann.points.dropFirst() {
                    ctx.addLine(to: CGPoint(x: imageRect.minX + pt.x * imageRect.width, y: imageRect.minY + (1.0 - pt.y) * imageRect.height))
                }
                ctx.strokePath()
            }
        case .stepBadge:
            let radius = 14 * scale
            let circle = CGRect(x: p0.x - radius, y: p0.y - radius, width: radius * 2, height: radius * 2)
            ctx.fillEllipse(in: circle)
            let white = CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
            drawText("\(ann.stepNumber)", centeredIn: circle, fontSize: 15 * scale, color: white, in: ctx)
        case .text:
            let label = ann.text.isEmpty ? "Note" : ann.text
            drawText(label, at: p0, fontSize: 18 * scale, color: color, in: ctx)
        case .blurRedact, .pixelateRedact:
            break
        }
        ctx.restoreGState()
    }

    private nonisolated static func drawWatermark(_ wm: ScreenshotWatermark, in ctx: CGContext, rect: CGRect) {
        let fontSize = max(14, rect.width * 0.022)
        let color = CGColor(srgbRed: 1, green: 1, blue: 1, alpha: CGFloat(wm.opacity))
        let inset: CGFloat = max(18, rect.width * 0.025)
        let point: CGPoint
        switch wm.position {
        case .bottomRight:
            point = CGPoint(x: rect.maxX - inset - CGFloat(wm.text.count) * fontSize * 0.58, y: rect.minY + inset)
        case .bottomLeft:
            point = CGPoint(x: rect.minX + inset, y: rect.minY + inset)
        case .topRight:
            point = CGPoint(x: rect.maxX - inset - CGFloat(wm.text.count) * fontSize * 0.58, y: rect.maxY - inset - fontSize * 1.2)
        case .center:
            point = CGPoint(x: rect.midX - CGFloat(wm.text.count) * fontSize * 0.29, y: rect.midY - fontSize * 0.5)
        }
        drawText(wm.text, at: point, fontSize: fontSize, color: color, in: ctx)
    }

    private nonisolated static func drawText(_ text: String, at point: CGPoint, fontSize: CGFloat, color: CGColor, in ctx: CGContext) {
        let font = CTFontCreateUIFontForLanguage(.system, fontSize, nil)
            ?? CTFontCreateWithName("HelveticaNeue-Medium" as CFString, fontSize, nil)
        let attrs: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color,
        ]
        let attributed = NSAttributedString(string: text, attributes: attrs)
        let line = CTLineCreateWithAttributedString(attributed)
        ctx.saveGState()
        ctx.textPosition = point
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }

    private nonisolated static func drawText(_ text: String, centeredIn rect: CGRect, fontSize: CGFloat, color: CGColor, in ctx: CGContext) {
        let font = CTFontCreateUIFontForLanguage(.emphasizedSystem, fontSize, nil)
            ?? CTFontCreateWithName("HelveticaNeue-Bold" as CFString, fontSize, nil)
        let attrs: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color,
        ]
        let attributed = NSAttributedString(string: text, attributes: attrs)
        let line = CTLineCreateWithAttributedString(attributed)
        let bounds = CTLineGetBoundsWithOptions(line, [])
        let origin = CGPoint(x: rect.midX - bounds.width / 2 - bounds.minX, y: rect.midY - bounds.height / 2 - bounds.minY)
        ctx.saveGState()
        ctx.textPosition = origin
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }

    private nonisolated static func cgColor(hex: String) -> CGColor {
        let raw = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        var value: UInt64 = 0xF59E0B
        Scanner(string: raw).scanHexInt64(&value)
        let r = CGFloat((value >> 16) & 0xFF) / 255.0
        let g = CGFloat((value >> 8) & 0xFF) / 255.0
        let b = CGFloat(value & 0xFF) / 255.0
        return CGColor(srgbRed: r, green: g, blue: b, alpha: 1)
    }

    nonisolated static func writeImage(_ image: CGImage, to url: URL, format: MediaToolsPolicy.ImageOutputFormat, quality: Double) -> Bool {
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, format.utTypeIdentifier as CFString, 1, nil) else {
            return false
        }
        var props: [CFString: Any] = [:]
        if format.supportsLossyQuality {
            props[kCGImageDestinationLossyCompressionQuality] = min(max(quality, 0.1), 1.0)
        }
        CGImageDestinationAddImage(dest, image, props as CFDictionary)
        return CGImageDestinationFinalize(dest)
    }

    // MARK: Scrolling Capture Stitcher

    private func runScrollingCapture(in rect: NSRect, on screen: NSScreen, topBar: TopBarModel) {
        stopScrollingCapture()
        let gen = scrollGeneration
        isScrollingCapture = true
        scrollingFrameCount = 0
        topBar.show(.hint("Capturing scrolling area…"))
        let centerGlobal = CGPoint(x: rect.midX, y: rect.midY)
        let primaryHeight = NSScreen.screens.first?.frame.height ?? screen.frame.height
        let scrollCGPoint = CGPoint(x: centerGlobal.x, y: primaryHeight - centerGlobal.y)
        let axTrusted = AccessibilityGate.trusted

        scrollTask = Task { @MainActor [weak self] in
            var frames: [CGImage] = []
            for step in 0..<8 {
                guard let self, !Task.isCancelled, self.scrollGeneration == gen else { return }
                if let shot = await self.cropOrCapture(rect: rect, on: screen, backing: nil) {
                    guard !Task.isCancelled, self.scrollGeneration == gen else { return }
                    if let prev = frames.last, Self.imagesAreNearlyIdentical(prev, shot) {
                        break
                    }
                    frames.append(shot)
                    self.scrollingFrameCount = frames.count
                }
                if step < 7 && axTrusted {
                    Self.postScrollDown(at: scrollCGPoint)
                    try? await Task.sleep(for: .milliseconds(320))
                    guard !Task.isCancelled, self.scrollGeneration == gen else { return }
                } else {
                    break
                }
            }
            guard let self, !Task.isCancelled, self.scrollGeneration == gen else { return }
            self.isScrollingCapture = false
            self.scrollTask = nil
            guard !frames.isEmpty else {
                topBar.show(.hint("Could not capture scrolling frames."))
                return
            }
            let stitched = await Task.detached(priority: .userInitiated) {
                Self.stitchVertical(frames: frames)
            }.value
            guard !Task.isCancelled, self.scrollGeneration == gen else { return }
            if let stitched {
                self.openEditor(image: stitched, topBar: topBar)
            } else if let first = frames.first {
                self.openEditor(image: first, topBar: topBar)
            }
            if !axTrusted {
                let notice = "Grant Accessibility for auto-scrolling; captured visible frame."
                self.statusNote = notice
                topBar.show(.hint(notice))
            }
        }
    }

    private nonisolated static func postScrollDown(at point: CGPoint) {
        if let move = CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: point, mouseButton: .left) {
            move.post(tap: .cghidEventTap)
        }
        if let wheel = CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: -6, wheel2: 0, wheel3: 0) {
            wheel.post(tap: .cghidEventTap)
        }
    }

    private nonisolated static func sampleLumaRows(_ image: CGImage, targetWidth: Int = 64) -> [[UInt8]] {
        let w = min(targetWidth, max(1, image.width))
        let h = image.height
        guard h > 0,
              let space = CGColorSpace(name: CGColorSpace.linearGray),
              let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: space, bitmapInfo: 0),
              let data = ctx.data else { return [] }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        let ptr = data.bindMemory(to: UInt8.self, capacity: w * h)
        var rows: [[UInt8]] = []
        rows.reserveCapacity(h)
        for y in 0..<h {
            let start = y * w
            rows.append(Array(UnsafeBufferPointer(start: ptr + start, count: w)))
        }
        return rows
    }

    private nonisolated static func imagesAreNearlyIdentical(_ a: CGImage, _ b: CGImage) -> Bool {
        guard a.width == b.width, a.height == b.height else { return false }
        let rowsA = sampleLumaRows(a, targetWidth: 32)
        let rowsB = sampleLumaRows(b, targetWidth: 32)
        guard rowsA.count == rowsB.count, !rowsA.isEmpty else { return false }
        let step = max(1, rowsA.count / 32)
        var diff = 0
        var count = 0
        for r in stride(from: 0, to: rowsA.count, by: step) {
            for c in 0..<min(rowsA[r].count, rowsB[r].count) {
                diff += abs(Int(rowsA[r][c]) - Int(rowsB[r][c]))
                count += 1
            }
        }
        return count > 0 && Double(diff) / Double(count) < 1.5
    }

    nonisolated static func stitchVertical(frames: [CGImage]) -> CGImage? {
        guard let first = frames.first else { return nil }
        if frames.count == 1 { return first }
        let luma = frames.map { sampleLumaRows($0) }
        var overlaps: [Int] = []
        for idx in 1..<frames.count {
            let ov = ScrollingStitchPolicy.bestOverlapRows(topRows: luma[idx - 1], bottomRows: luma[idx])
            overlaps.append(ov)
        }
        let width = first.width
        let totalHeight = min(16_384, ScrollingStitchPolicy.stitchedHeight(heights: frames.map(\.height), overlaps: overlaps))
        guard totalHeight > 0,
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                  data: nil,
                  width: width,
                  height: totalHeight,
                  bitsPerComponent: 8,
                  bytesPerRow: 0,
                  space: space,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else { return first }
        // Draw from top down in CG coordinates (y=0 at bottom), clamping the last slice to remaining height.
        var cursorFromTop = 0
        for idx in 0..<frames.count {
            let remaining = totalHeight - cursorFromTop
            guard remaining > 0 else { break }
            let img = frames[idx]
            let skipTop = idx == 0 ? 0 : min(overlaps[idx - 1], img.height)
            let drawHeight = min(img.height - skipTop, remaining)
            guard drawHeight > 0 else { continue }
            let cropRect = CGRect(x: 0, y: skipTop, width: min(width, img.width), height: drawHeight)
            guard let slice = img.cropping(to: cropRect) else { continue }
            let yBottom = totalHeight - cursorFromTop - drawHeight
            ctx.draw(slice, in: CGRect(x: 0, y: yBottom, width: slice.width, height: slice.height))
            cursorFromTop += drawHeight
            if cursorFromTop >= totalHeight { break }
        }
        return ctx.makeImage()
    }

    // MARK: Screen Capture Helpers

    private func ensureScreenRecording(topBar: TopBarModel) -> Bool {
        guard CGPreflightScreenCaptureAccess() else {
            _ = CGRequestScreenCaptureAccess()
            topBar.show(.permission("Screen Recording is off for Zeus.", pane: "Privacy_ScreenCapture"))
            return false
        }
        return true
    }

    private func beginDragSelection(
        topBar: TopBarModel,
        modeLabel: String,
        onComplete: @escaping @MainActor (NSRect?, NSScreen?, CGImage?) -> Void
    ) {
        dragPrepareTask?.cancel()
        dragPrepareTask = nil
        dragOverlay?.cancel()
        dragOverlay = nil
        dragPrepareTask = Task { @MainActor [weak self] in
            var backings: [CGDirectDisplayID: CGImage] = [:]
            if !Motion.reduced {
                for screen in NSScreen.screens {
                    guard !Task.isCancelled else { return }
                    if let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID,
                       let img = await Self.captureDisplayImage(screen: screen) {
                        backings[id] = img
                    }
                }
            }
            guard let self, !Task.isCancelled else { return }
            self.dragPrepareTask = nil
            self.dragOverlay?.cancel()
            let overlay = CaptureDragOverlay()
            self.dragOverlay = overlay
            overlay.begin(
                modeLabel: modeLabel,
                backings: backings,
                onComplete: { [weak self] rect, screen, backing in
                    self?.dragOverlay = nil
                    onComplete(rect, screen, backing)
                },
                onCancel: { [weak self] in
                    self?.dragOverlay = nil
                }
            )
        }
    }

    private func cropOrCapture(rect: NSRect, on screen: NSScreen, backing: CGImage?) async -> CGImage? {
        guard rect.width >= 6, rect.height >= 6 else { return nil }
        let full: CGImage?
        if let backing {
            full = backing
        } else {
            full = await Self.captureDisplayImage(screen: screen)
        }
        guard let full else { return nil }
        let scale = screen.backingScaleFactor
        let localX = (rect.minX - screen.frame.minX) * scale
        let localYFromTop = (screen.frame.maxY - rect.maxY) * scale
        let cropRect = CGRect(
            x: max(0, localX),
            y: max(0, localYFromTop),
            width: min(CGFloat(full.width) - max(0, localX), rect.width * scale),
            height: min(CGFloat(full.height) - max(0, localYFromTop), rect.height * scale)
        ).integral
        guard cropRect.width >= 2, cropRect.height >= 2 else { return nil }
        return full.cropping(to: cropRect)
    }

    static func captureDisplayImage(screen: NSScreen) async -> CGImage? {
        guard let displayID = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else {
            return nil
        }
        let size = screen.frame.size
        let scale = screen.backingScaleFactor
        return await captureDisplayImage(displayID: displayID, size: size, scale: scale)
    }

    nonisolated static func captureDisplayImage(
        displayID: CGDirectDisplayID,
        size: CGSize,
        scale: CGFloat
    ) async -> CGImage? {
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            guard let display = content.displays.first(where: { $0.displayID == displayID }) else { return nil }
            let filter = SCContentFilter(display: display, excludingWindows: [])
            let config = SCStreamConfiguration()
            config.width = max(2, Int((size.width * scale).rounded()))
            config.height = max(2, Int((size.height * scale).rounded()))
            config.showsCursor = false
            return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        } catch {
            return nil
        }
    }

    private func makeEditorWindow(frame: NSRect) -> NSWindow {
        let win = NSWindow(
            contentRect: frame,
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        win.isReleasedWhenClosed = false
        win.minSize = NSSize(width: 680, height: 460)
        return win
    }

    private func installSelectorKeys(for panel: BorderlessKeyPanel) {
        if let selectorKeyMonitor { NSEvent.removeMonitor(selectorKeyMonitor) }
        let targetNumber = panel.windowNumber
        selectorKeyMonitor = Self.installLocalSelectorKeys(
            windowNumber: targetNumber,
            onEscape: { [weak self] in self?.closeSelector() },
            onDigit: { [weak self] index in
                guard let self, CaptureSelectorMode.allCases.indices.contains(index) else { return }
                self.runMode(CaptureSelectorMode.allCases[index])
            }
        )
    }

    /// Physical ANSI digit keyCodes 1...8 so non-US keyboards (e.g. AZERTY) activate the same capture mode.
    private nonisolated static let selectorDigitKeyCodes: [UInt16: Int] = [
        18: 0, 19: 1, 20: 2, 21: 3, 23: 4, 22: 5, 26: 6, 28: 7,
    ]

    private nonisolated static func installLocalSelectorKeys(
        windowNumber: Int,
        onEscape: @escaping @MainActor @Sendable () -> Void,
        onDigit: @escaping @MainActor @Sendable (Int) -> Void
    ) -> Any? {
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard event.windowNumber == windowNumber else { return event }
            if event.keyCode == 53 {
                MainActor.assumeIsolated { onEscape() }
                return nil
            }
            guard event.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return event }
            if let idx = Self.selectorDigitKeyCodes[event.keyCode] {
                MainActor.assumeIsolated { onDigit(idx) }
                return nil
            }
            if let ch = event.charactersIgnoringModifiers, let d = Int(ch), d >= 1, d <= 8 {
                MainActor.assumeIsolated { onDigit(d - 1) }
                return nil
            }
            return event
        }
    }
}

// MARK: Opt-In User-Configured Expiring Link Uploader

private final class ExpiringLinkRedirectGuard: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        guard let url = request.url,
              url.scheme?.lowercased() == "https",
              let host = url.host,
              !ExpiringLinkPolicy.isDisallowedMetadataHost(host) else {
            completionHandler(nil)
            return
        }
        completionHandler(request)
    }
}

enum ExpiringLinkUploader {
    struct UploadError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    @MainActor
    static var isConfiguredAndEnabled: Bool {
        let store = SettingsStore.shared
        if case .ready = ExpiringLinkPolicy.validate(
            enabled: store.bool(ExpiringLinkPolicy.enabledSettingID),
            endpointURL: store.string(ExpiringLinkPolicy.endpointURLSettingID),
            methodChoice: store.string(ExpiringLinkPolicy.methodSettingID),
            publicBaseURL: store.string(ExpiringLinkPolicy.publicBaseURLSettingID)
        ) {
            return true
        }
        return false
    }

    static func upload(fileURL: URL, contentType: String) async -> Result<String, UploadError> {
        let validation = await MainActor.run {
            let store = SettingsStore.shared
            return ExpiringLinkPolicy.validate(
                enabled: store.bool(ExpiringLinkPolicy.enabledSettingID),
                endpointURL: store.string(ExpiringLinkPolicy.endpointURLSettingID),
                methodChoice: store.string(ExpiringLinkPolicy.methodSettingID),
                publicBaseURL: store.string(ExpiringLinkPolicy.publicBaseURLSettingID)
            )
        }
        let target: ExpiringLinkPolicy.UploadTarget
        switch validation {
        case .disabled:
            return .failure(UploadError(message: "Expiring link upload is off in Settings."))
        case .invalid(let reason):
            return .failure(UploadError(message: reason))
        case .ready(let t):
            target = t
        }

        guard FileManager.default.isReadableFile(atPath: fileURL.path) else {
            return .failure(UploadError(message: "Could not read file for upload."))
        }
        var request = URLRequest(url: target.uploadURL, timeoutInterval: 60)
        request.httpMethod = target.httpMethod
        request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        request.setValue(fileURL.lastPathComponent, forHTTPHeaderField: "X-Zeus-Filename")

        let redirectGuard = ExpiringLinkRedirectGuard()
        let session = URLSession(configuration: .ephemeral, delegate: redirectGuard, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        do {
            let (data, response) = try await session.upload(for: request, fromFile: fileURL)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                return .failure(UploadError(message: "Upload failed (HTTP \(code))."))
            }
            if let shareURL = ExpiringLinkPolicy.resolveShareableURL(
                responseBody: data,
                filename: fileURL.lastPathComponent,
                target: target
            ) {
                return .success(shareURL)
            }
            return .failure(UploadError(message: "Upload succeeded, but no HTTPS share URL was returned."))
        } catch {
            return .failure(UploadError(message: "Upload failed: \(error.localizedDescription)"))
        }
    }
}

// MARK: Floating Pin-on-Screen Window

@MainActor
private final class PinnedCaptureWindow {
    private let panel: BorderlessKeyPanel
    private let onClose: @MainActor (PinnedCaptureWindow) -> Void
    private var alpha: CGFloat = 1.0

    init(image: CGImage, size: NSSize, topBar: TopBarModel?, onClose: @escaping @MainActor (PinnedCaptureWindow) -> Void) {
        self.onClose = onClose
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        let origin = screen.map {
            NSPoint(x: $0.visibleFrame.midX - size.width / 2, y: $0.visibleFrame.midY - size.height / 2)
        } ?? NSPoint(x: 240, y: 240)
        let rect = NSRect(origin: origin, size: NSSize(width: size.width, height: size.height + 28))
        self.panel = BorderlessKeyPanel(
            contentRect: rect,
            nonActivating: true,
            level: .floating
        )
        panel.isMovableByWindowBackground = true
        panel.onCancel = { [weak self] in self?.closePinned() }
        ZeusWindowSharing.apply(to: panel, visibleInShare: false, surface: .zeusStandard)
        panel.contentView = FirstMouseHostingView(rootView: PinnedCaptureView(
            image: image,
            onOpacityChange: { [weak self] value in
                self?.alpha = CGFloat(value)
                self?.panel.alphaValue = CGFloat(value)
            },
            onCopy: { [weak topBar] in
                let ns = NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
                topBar?.suppressClipboardReceipt = true
                NSPasteboard.general.clearContents()
                NSPasteboard.general.writeObjects([ns])
            },
            onClose: { [weak self] in self?.closePinned() }
        ))
    }

    func show() {
        panel.orderFrontRegardless()
    }

    func closePinned() {
        panel.orderOut(nil)
        onClose(self)
    }
}

private struct PinnedCaptureView: View {
    let image: CGImage
    let onOpacityChange: (Double) -> Void
    let onCopy: () -> Void
    let onClose: () -> Void
    @State private var opacity: Double = 1.0
    @State private var copied = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Text("Pinned")
                    .font(TopBarStyle.label(10, .semibold))
                    .foregroundStyle(Theme.cloudSecondary)
                Slider(value: $opacity, in: 0.35...1.0)
                    .frame(width: 72)
                    .onChange(of: opacity) { _, v in onOpacityChange(v) }
                    .accessibilityLabel("Pinned capture opacity")
                Spacer(minLength: 4)
                Button {
                    onCopy()
                    copied = true
                    Task { @MainActor in
                        try? await Task.sleep(for: .seconds(1.2))
                        copied = false
                    }
                } label: {
                    Image(systemName: copied ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(copied ? Theme.leaf : Theme.cloudPrimary)
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(copied ? "Copied pinned image" : "Copy pinned image")
                Button(action: onClose) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.cloudSecondary)
                        .frame(width: 24, height: 24)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close pinned image")
            }
            .padding(.horizontal, 8)
            .frame(height: 28)
            .background(Color.black.opacity(0.75))

            Image(decorative: image, scale: 1.0)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.white.opacity(0.2), lineWidth: 1))
    }
}

// MARK: Crosshair + Live Magnifier Loupe Drag Overlay

@MainActor
private final class CaptureDragOverlay {
    private var panels: [NSPanel] = []
    private var monitors: [Any] = []
    private var active = false

    func begin(
        modeLabel: String,
        backings: [CGDirectDisplayID: CGImage],
        onComplete: @escaping @MainActor (NSRect?, NSScreen?, CGImage?) -> Void,
        onCancel: @escaping @MainActor @Sendable () -> Void
    ) {
        teardown()
        active = true
        NSCursor.crosshair.push()
        monitors = Self.installEscapeMonitors { [weak self] in
            self?.teardown()
            onCancel()
        }
        for screen in NSScreen.screens {
            let panel = NSPanel(
                contentRect: screen.frame,
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            panel.animationBehavior = .none
            panel.isOpaque = false
            panel.backgroundColor = NSColor.black.withAlphaComponent(0.10)
            panel.hasShadow = false
            panel.hidesOnDeactivate = false
            panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.screenSaverWindow)))
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
            panel.isReleasedWhenClosed = false
            ZeusWindowSharing.apply(to: panel, visibleInShare: false, surface: .zeusStandard)

            let displayID = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
            let backing = displayID.flatMap { backings[$0] }
            let view = CaptureCrosshairView(
                frame: NSRect(origin: .zero, size: screen.frame.size),
                backing: backing,
                scale: screen.backingScaleFactor,
                modeLabel: modeLabel
            )
            view.onFinish = { [weak self] localRect in
                self?.teardown()
                guard let localRect else {
                    onCancel()
                    return
                }
                let global = NSRect(
                    x: screen.frame.minX + localRect.minX,
                    y: screen.frame.minY + localRect.minY,
                    width: localRect.width,
                    height: localRect.height
                )
                onComplete(global, screen, backing)
            }
            panel.contentView = view
            panel.orderFrontRegardless()
            panels.append(panel)
        }
    }

    func cancel() { teardown() }

    private func teardown() {
        guard active else { return }
        active = false
        NSCursor.pop()
        for m in monitors { NSEvent.removeMonitor(m) }
        monitors.removeAll()
        for p in panels {
            p.orderOut(nil)
            p.close()
        }
        panels.removeAll()
    }

    private nonisolated static func installEscapeMonitors(onEscape: @escaping @MainActor @Sendable () -> Void) -> [Any] {
        var out: [Any] = []
        if let local = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { event in
            if event.keyCode == 53 {
                Task { @MainActor in onEscape() }
                return nil
            }
            return event
        }) { out.append(local) }
        if let global = NSEvent.addGlobalMonitorForEvents(matching: .keyDown, handler: { event in
            if event.keyCode == 53 {
                Task { @MainActor in onEscape() }
            }
        }) { out.append(global) }
        return out
    }
}

private final class CaptureCrosshairView: NSView {
    var onFinish: ((NSRect?) -> Void)?
    private let backing: CGImage?
    private let scale: CGFloat
    private let modeLabel: String
    private var startPoint: NSPoint?
    private var currentRect: NSRect?
    private var cursorPoint: NSPoint?
    private var tracking: NSTrackingArea?

    init(frame: NSRect, backing: CGImage?, scale: CGFloat, modeLabel: String) {
        self.backing = backing
        self.scale = scale
        self.modeLabel = modeLabel
        super.init(frame: frame)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { nil }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseMoved, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func rightMouseDown(with event: NSEvent) {
        onFinish?(nil)
    }

    override func mouseMoved(with event: NSEvent) {
        cursorPoint = convert(event.locationInWindow, from: nil)
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        startPoint = p
        cursorPoint = p
        currentRect = nil
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = startPoint else { return }
        let p = convert(event.locationInWindow, from: nil)
        cursorPoint = p
        currentRect = NSRect(x: min(start.x, p.x), y: min(start.y, p.y), width: abs(p.x - start.x), height: abs(p.y - start.y))
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        let rect = currentRect
        startPoint = nil
        currentRect = nil
        onFinish?(rect)
    }

    override func draw(_ dirtyRect: NSRect) {
        if let rect = currentRect, rect.width > 1, rect.height > 1 {
            NSColor(Theme.accent).withAlphaComponent(0.14).setFill()
            let path = NSBezierPath(roundedRect: rect, xRadius: 5, yRadius: 5)
            path.fill()
            NSColor(Theme.accent).setStroke()
            path.lineWidth = 1.5
            path.stroke()
        }

        if let p = cursorPoint {
            // Subtle crosshair guides
            NSColor.white.withAlphaComponent(0.35).setStroke()
            let h = NSBezierPath()
            h.move(to: NSPoint(x: 0, y: p.y))
            h.line(to: NSPoint(x: bounds.width, y: p.y))
            h.lineWidth = 0.75
            h.stroke()
            let v = NSBezierPath()
            v.move(to: NSPoint(x: p.x, y: 0))
            v.line(to: NSPoint(x: p.x, y: bounds.height))
            v.lineWidth = 0.75
            v.stroke()

            // Live 4x magnifier loupe + coordinate pill
            let loupeSize: CGFloat = 88
            var lx = p.x + 18
            var ly = p.y - loupeSize - 18
            if lx + loupeSize + 8 > bounds.maxX { lx = p.x - loupeSize - 18 }
            if ly < bounds.minY + 34 { ly = p.y + 18 }
            let loupeRect = NSRect(x: lx, y: ly, width: loupeSize, height: loupeSize)
            if let backing {
                let sampleRadius: CGFloat = 11 * scale
                let imgX = p.x * scale
                let imgYTop = (bounds.height - p.y) * scale
                let sample = CGRect(x: imgX - sampleRadius, y: imgYTop - sampleRadius, width: sampleRadius * 2, height: sampleRadius * 2)
                    .intersection(CGRect(x: 0, y: 0, width: backing.width, height: backing.height))
                if !sample.isNull, let crop = backing.cropping(to: sample), let ctx = NSGraphicsContext.current?.cgContext {
                    ctx.saveGState()
                    let clip = CGPath(ellipseIn: loupeRect, transform: nil)
                    ctx.addPath(clip)
                    ctx.clip()
                    ctx.interpolationQuality = .none
                    ctx.draw(crop, in: loupeRect)
                    ctx.restoreGState()
                    NSColor.white.withAlphaComponent(0.85).setStroke()
                    let border = NSBezierPath(ovalIn: loupeRect)
                    border.lineWidth = 1.5
                    border.stroke()
                }
            }
            let coordText: String
            if let rect = currentRect {
                coordText = "\(Int(rect.width)) x \(Int(rect.height))  (\(Int(p.x)), \(Int(bounds.height - p.y)))"
            } else {
                coordText = "\(modeLabel)  (\(Int(p.x)), \(Int(bounds.height - p.y)))"
            }
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .semibold),
                .foregroundColor: NSColor.white,
            ]
            let attrStr = NSAttributedString(string: coordText, attributes: attrs)
            let textSize = attrStr.size()
            let pillW = textSize.width + 14
            let pillH: CGFloat = 20
            let pillX = min(max(bounds.minX + 8, lx), max(bounds.minX + 8, bounds.maxX - pillW - 8))
            var pillY = ly - pillH - 4
            if pillY < bounds.minY + 8 {
                pillY = min(loupeRect.maxY + 4, bounds.maxY - pillH - 8)
            }
            let pillRect = NSRect(x: pillX, y: pillY, width: pillW, height: pillH)
            NSColor.black.withAlphaComponent(0.78).setFill()
            NSBezierPath(roundedRect: pillRect, xRadius: 6, yRadius: 6).fill()
            attrStr.draw(at: NSPoint(x: pillRect.minX + 7, y: pillRect.minY + 3))
        }
    }
}

// MARK: SwiftUI Views (Selector HUD & Native Screenshot Editor)

private struct CaptureSelectorHUDView: View {
    let controller: CaptureEditorController

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "viewfinder")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                Text("Capture")
                    .font(TopBarStyle.label(12, .semibold))
                    .foregroundStyle(Theme.cloudPrimary)
                Spacer()
                Button { controller.closeSelector() } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.cloudQuiet)
                        .frame(width: 24, height: 24)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close capture selector")
            }

            HStack(spacing: 6) {
                ForEach(Array(CaptureSelectorMode.allCases.enumerated()), id: \.element.id) { idx, mode in
                    Button { controller.runMode(mode) } label: {
                        VStack(spacing: 4) {
                            Image(systemName: mode.symbol)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(Theme.cloudPrimary)
                            Text(mode.title)
                                .font(TopBarStyle.label(9.5, .medium))
                                .foregroundStyle(Theme.cloudSecondary)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.08)))
                        .overlay(alignment: .topTrailing) {
                            Text("\(idx + 1)")
                                .font(TopBarStyle.label(8, .semibold).monospacedDigit())
                                .foregroundStyle(Theme.cloudQuiet)
                                .padding(4)
                        }
                    }
                    .buttonStyle(PressableStyle())
                    .accessibilityLabel("\(mode.title), shortcut \(idx + 1)")
                }
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(hex: 0x14171F).opacity(0.96))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
        )
    }
}

private struct ScreenshotEditorWindowView: View {
    @Bindable var controller: CaptureEditorController
    let topBar: TopBarModel

    private enum EditorTextField: Hashable { case label, watermark }

    @State private var dragStart: NormalizedPoint?
    @State private var dragCurrent: NormalizedPoint?
    @State private var dragStartView: CGPoint?
    @State private var dragCurrentView: CGPoint?
    @State private var freehandPoints: [NormalizedPoint] = []
    @State private var freehandViewPoints: [CGPoint] = []
    @State private var watermarkDraft: String = ""
    @FocusState private var focusedField: EditorTextField?
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var paletteHeight: CGFloat = 0
    private var editingText: Bool { focusedField != nil }

    var body: some View {
        VStack(spacing: 0) {
            canvas
            Divider()
            footer
        }
        .background(Color(hex: 0x11131A))
        .preferredColorScheme(.dark)
        .onAppear { watermarkDraft = controller.state.watermark.text }
        .onChange(of: controller.state.watermark.text) { _, updated in
            if watermarkDraft != updated { watermarkDraft = updated }
        }
        .onExitCommand {
            if focusedField != nil {
                focusedField = nil
            } else if dragStart != nil {
                cancelActiveDrag()
            } else {
                controller.closeEditor()
            }
        }
    }

    /// Glass card on the picture. The screenshot shows through unless Reduce Transparency is on.
    private var whiteboardPalette: some View {
        let opacity = WhiteboardToolOverlay.fillOpacity(reduceTransparency: reduceTransparency)
        return VStack(alignment: .leading, spacing: 8) {
            ViewThatFits(in: .horizontal) {
                toolBands
                ScrollView(.horizontal, showsIndicators: false) { toolBands }
            }
            HStack(spacing: 10) {
                swatchRow
                strokeRow
                historyCluster
            }
            Text(WhiteboardToolOverlay.announces(controller.selectedTool))
                .font(TopBarStyle.label(11, .medium))
                .foregroundStyle(Theme.cloudSecondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel(WhiteboardToolOverlay.announces(controller.selectedTool))
        }
        .padding(10)
        .background {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(hex: 0x14171F).opacity(opacity))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.white.opacity(reduceTransparency ? 0.28 : 0.16), lineWidth: 1)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Whiteboard tools")
    }

    private var toolBands: some View {
        HStack(alignment: .top, spacing: 12) {
            toolBand(.mark, title: "Mark")
            toolBand(.cover, title: "Cover")
        }
    }

    private func toolBand(_ band: WhiteboardToolOverlay.Band, title: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(TopBarStyle.label(10, .semibold))
                .foregroundStyle(Theme.cloudQuiet)
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: 4) {
                ForEach(WhiteboardToolOverlay.chips(in: band)) { chip in
                    toolChip(chip)
                }
            }
        }
    }

    private func toolChip(_ chip: WhiteboardToolOverlay.Chip) -> some View {
        let selected = controller.selectedTool == chip.tool
        let key = chip.key.first.map { KeyEquivalent($0) } ?? KeyEquivalent("1")
        return Button { controller.selectedTool = chip.tool } label: {
            VStack(spacing: 2) {
                Image(systemName: chip.symbol)
                    .font(.system(size: 13, weight: .semibold))
                Text(chip.title)
                    .font(TopBarStyle.label(10, .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(selected ? Theme.accent : Theme.cloudSecondary)
            .frame(minWidth: WhiteboardToolOverlay.minimumHit, minHeight: 36)
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(selected ? Theme.accent.opacity(0.20) : Color.white.opacity(0.06))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(selected ? Theme.accent : Color.white.opacity(0.08), lineWidth: selected ? 1.5 : 1)
            )
        }
        .buttonStyle(PressableStyle())
        .modifier(EditorCanvasShortcutModifier(active: !editingText, key: key, modifiers: []))
        .accessibilityLabel("\(chip.title), shortcut \(chip.key)")
        .accessibilityHint(chip.gesture)
        .accessibilityValue(selected ? "Selected" : "Not selected")
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }

    private var swatchRow: some View {
        HStack(spacing: 2) {
            ForEach(WhiteboardToolOverlay.palette.swatches) { swatch in
                let selected = controller.selectedColorHex == swatch.hex
                Button { controller.selectedColorHex = swatch.hex } label: {
                    Circle()
                        .fill(color(for: swatch.hex))
                        .frame(width: 14, height: 14)
                        .overlay(
                            Circle().strokeBorder(
                                color(for: swatch.ring.hex),
                                lineWidth: selected ? 2.5 : 1
                            )
                        )
                        .frame(width: WhiteboardToolOverlay.minimumHit, height: WhiteboardToolOverlay.minimumHit)
                        .background(
                            Circle().fill(selected ? Theme.accent.opacity(0.22) : Color.clear)
                        )
                        .contentShape(Circle())
                }
                .buttonStyle(PressableStyle())
                .accessibilityLabel("Color \(swatch.name)")
                .accessibilityValue(selected ? "Selected" : "Not selected")
                .accessibilityAddTraits(selected ? [.isSelected] : [])
            }
        }
    }

    private var strokeRow: some View {
        HStack(spacing: 2) {
            ForEach(WhiteboardToolOverlay.palette.strokes) { stroke in
                let selected = controller.strokeWidth == stroke.points
                Button { controller.strokeWidth = stroke.points } label: {
                    VStack(spacing: 3) {
                        Capsule()
                            .fill(selected ? Theme.accent : Theme.cloudSecondary)
                            .frame(width: 16, height: max(2, CGFloat(stroke.points)))
                        Text(stroke.title)
                            .font(TopBarStyle.label(9, .medium))
                            .lineLimit(1)
                    }
                    .foregroundStyle(selected ? Theme.accent : Theme.cloudSecondary)
                    .frame(minWidth: WhiteboardToolOverlay.minimumHit, minHeight: 36)
                    .padding(.horizontal, 4)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(selected ? Theme.accent.opacity(0.20) : Color.white.opacity(0.06))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(selected ? Theme.accent : Color.white.opacity(0.08), lineWidth: selected ? 1.5 : 1)
                    )
                }
                .buttonStyle(PressableStyle())
                .accessibilityLabel("\(stroke.title) stroke, \(Int(stroke.points)) points")
                .accessibilityValue(selected ? "Selected" : "Not selected")
                .accessibilityAddTraits(selected ? [.isSelected] : [])
            }
        }
    }

    private var historyCluster: some View {
        HStack(spacing: 4) {
            Button { controller.state.undo() } label: { Image(systemName: "arrow.uturn.backward") }
                .buttonStyle(GSButtonStyle())
                .disabled(!controller.state.canUndo)
                .modifier(EditorCanvasShortcutModifier(active: !editingText, key: "z", modifiers: .command))
                .accessibilityLabel("Undo annotation")
            Button { controller.state.redo() } label: { Image(systemName: "arrow.uturn.forward") }
                .buttonStyle(GSButtonStyle())
                .disabled(!controller.state.canRedo)
                .modifier(EditorCanvasShortcutModifier(active: !editingText, key: "z", modifiers: [.command, .shift]))
                .accessibilityLabel("Redo annotation")
            Button("Clear") {
                controller.state.clearAnnotations()
                controller.state.setCrop(nil)
            }
            .buttonStyle(GSButtonStyle())
            .accessibilityLabel("Clear annotations")
        }
    }

    private var canvas: some View {
        GeometryReader { geo in
            let pictureHeight = max(80, geo.size.height - paletteHeight)
            VStack(spacing: 0) {
                Color.clear.frame(height: paletteHeight)
                picture(in: CGSize(width: geo.size.width, height: pictureHeight))
                    .frame(width: geo.size.width, height: pictureHeight)
            }
            .overlay(alignment: .top) {
                whiteboardPalette
                    .frame(maxWidth: max(0, geo.size.width - 24))
                    .padding(.top, 8)
                    .background {
                        GeometryReader { proxy in
                            Color.clear.preference(key: WhiteboardPaletteHeightKey.self, value: proxy.size.height)
                        }
                    }
            }
        }
        .onPreferenceChange(WhiteboardPaletteHeightKey.self) { paletteHeight = $0 }
    }

    private func picture(in size: CGSize) -> some View {
        ZStack {
                if let img = controller.renderedPreview {
                    let renderedSize = CGSize(width: img.width, height: img.height)
                    let displaySize = aspectFitSize(imageWidth: renderedSize.width, imageHeight: renderedSize.height, in: size)
                    Image(decorative: img, scale: 1.0)
                        .resizable()
                        .frame(width: displaySize.width, height: displaySize.height)
                        .overlay {
                            if let s = dragStartView, let e = dragCurrentView {
                                liveDragPreview(start: s, end: e)
                            }
                        }
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { value in
                                    if focusedField != nil { focusedField = nil }
                                    let clampedStart = CGPoint(
                                        x: min(max(value.startLocation.x, 0), displaySize.width),
                                        y: min(max(value.startLocation.y, 0), displaySize.height)
                                    )
                                    let clampedCurr = CGPoint(
                                        x: min(max(value.location.x, 0), displaySize.width),
                                        y: min(max(value.location.y, 0), displaySize.height)
                                    )
                                    let normStart = CaptureEditorController.mapDisplayPointToBaseNormalized(
                                        location: clampedStart,
                                        displaySize: displaySize,
                                        renderedSize: renderedSize,
                                        padding: controller.state.padding,
                                        cropRect: controller.state.cropRect
                                    )
                                    let normCurr = CaptureEditorController.mapDisplayPointToBaseNormalized(
                                        location: clampedCurr,
                                        displaySize: displaySize,
                                        renderedSize: renderedSize,
                                        padding: controller.state.padding,
                                        cropRect: controller.state.cropRect
                                    )
                                    if dragStart == nil {
                                        dragStart = normStart
                                        dragStartView = clampedStart
                                        freehandPoints = [normStart]
                                        freehandViewPoints = [clampedStart]
                                    }
                                    dragCurrent = normCurr
                                    dragCurrentView = clampedCurr
                                    if controller.selectedTool == .freehand {
                                        freehandPoints.append(normCurr)
                                        freehandViewPoints.append(clampedCurr)
                                    }
                                }
                                .onEnded { _ in
                                    commitDrag()
                                }
                        )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(16)
    }

    @ViewBuilder
    private func liveDragPreview(start s: CGPoint, end e: CGPoint) -> some View {
        let activeColor = color(for: controller.selectedColorHex)
        let lineW = CGFloat(controller.strokeWidth)
        let rect = CGRect(
            x: min(s.x, e.x),
            y: min(s.y, e.y),
            width: max(2, abs(e.x - s.x)),
            height: max(2, abs(e.y - s.y))
        )
        switch controller.selectedTool {
        case .arrow:
            Path { path in
                path.move(to: s)
                path.addLine(to: e)
                let angle = atan2(e.y - s.y, e.x - s.x)
                let headLen = max(12, lineW * 4)
                let left = CGPoint(x: e.x - headLen * cos(angle - 0.45), y: e.y - headLen * sin(angle - 0.45))
                let right = CGPoint(x: e.x - headLen * cos(angle + 0.45), y: e.y - headLen * sin(angle + 0.45))
                path.move(to: left)
                path.addLine(to: e)
                path.addLine(to: right)
            }
            .stroke(activeColor, style: StrokeStyle(lineWidth: lineW, lineCap: .round, lineJoin: .round))
        case .ellipse:
            Ellipse()
                .stroke(activeColor, lineWidth: lineW)
                .frame(width: rect.width, height: rect.height)
                .position(x: rect.midX, y: rect.midY)
        case .rect:
            Rectangle()
                .stroke(activeColor, lineWidth: lineW)
                .frame(width: rect.width, height: rect.height)
                .position(x: rect.midX, y: rect.midY)
        case .highlight:
            Rectangle()
                .fill(activeColor.opacity(0.30))
                .frame(width: rect.width, height: rect.height)
                .position(x: rect.midX, y: rect.midY)
        case .freehand:
            Path { path in
                if let first = freehandViewPoints.first {
                    path.move(to: first)
                    for pt in freehandViewPoints.dropFirst() {
                        path.addLine(to: pt)
                    }
                }
            }
            .stroke(activeColor, style: StrokeStyle(lineWidth: lineW, lineCap: .round, lineJoin: .round))
        case .stepBadge:
            ZStack {
                Circle()
                    .fill(activeColor)
                    .frame(width: 24, height: 24)
                Text("\(controller.state.nextStepNumber)")
                    .font(TopBarStyle.label(11, .bold).monospacedDigit())
                    .foregroundStyle(.white)
            }
            .position(s)
        case .text:
            Text(controller.pendingTextLabel.isEmpty ? "Note" : controller.pendingTextLabel)
                .font(TopBarStyle.label(14, .semibold))
                .foregroundStyle(activeColor)
                .position(s)
        case .blurRedact, .pixelateRedact, .crop:
            Rectangle()
                .fill(Theme.accent.opacity(0.12))
                .overlay(Rectangle().stroke(Theme.accent, style: StrokeStyle(lineWidth: 2, dash: [5, 4])))
                .frame(width: rect.width, height: rect.height)
                .position(x: rect.midX, y: rect.midY)
        }
    }

    private var footer: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                Picker("Background", selection: $controller.state.backgroundStyle) {
                    ForEach(ScreenshotBackgroundStyle.allCases) { style in
                        Text(style.rawValue).tag(style)
                    }
                }
                .frame(width: 170)
                .onChange(of: controller.state.backgroundStyle) { _, newValue in
                    if newValue != .none && controller.state.padding == 0 {
                        controller.state.padding = 40
                        controller.state.cornerRadius = 14
                    } else if newValue == .none {
                        controller.state.padding = 0
                        controller.state.cornerRadius = 0
                    }
                }

                if controller.selectedTool == .text {
                    TextField("Label text", text: $controller.pendingTextLabel)
                        .textFieldStyle(.roundedBorder)
                        .focused($focusedField, equals: .label)
                        .frame(width: 130)
                }

                TextField("Watermark", text: $watermarkDraft)
                    .textFieldStyle(.roundedBorder)
                    .focused($focusedField, equals: .watermark)
                    .frame(width: 150)
                    .onChange(of: watermarkDraft) { _, val in
                        controller.setWatermarkTextDebounced(val)
                    }

                Spacer(minLength: 8)

                if let note = controller.statusNote {
                    Text(note)
                        .font(TopBarStyle.label(10.5))
                        .foregroundStyle(Theme.cloudSecondary)
                        .lineLimit(1)
                }
            }

            HStack(spacing: 8) {
                Text("⌘Z Undo  ·  ⇧⌘Z Redo  ·  ⌘C Copy  ·  ⌘S Save  ·  Esc Close")
                    .font(TopBarStyle.label(10))
                    .foregroundStyle(Theme.cloudQuiet)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Button("Pin") { controller.pinRenderedOnScreen() }
                    .buttonStyle(GSButtonStyle())
                Button("Share") { controller.shareRendered() }
                    .buttonStyle(GSButtonStyle())
                if ExpiringLinkUploader.isConfiguredAndEnabled {
                    Button(controller.uploadingLink ? "Uploading…" : "Expiring Link") {
                        controller.uploadRenderedToExpiringLink()
                    }
                    .buttonStyle(GSButtonStyle())
                    .disabled(controller.uploadingLink)
                }
                Button("Save") { controller.saveRendered(format: .png) }
                    .buttonStyle(GSButtonStyle())
                    .keyboardShortcut("s", modifiers: .command)
                Button("Copy") { controller.copyRenderedToClipboard() }
                    .buttonStyle(GSButtonStyle(prominent: true))
                    .modifier(EditorCanvasShortcutModifier(active: !editingText, key: "c", modifiers: .command))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private func cancelActiveDrag() {
        dragStart = nil
        dragCurrent = nil
        dragStartView = nil
        dragCurrentView = nil
        freehandPoints = []
        freehandViewPoints = []
    }

    private func commitDrag() {
        defer { cancelActiveDrag() }
        guard let start = dragStart, let end = dragCurrent else { return }
        if controller.selectedTool == .crop {
            let rect = NormalizedRect(
                x: min(start.x, end.x),
                y: min(start.y, end.y),
                width: abs(end.x - start.x),
                height: abs(end.y - start.y)
            )
            controller.state.setCrop(rect)
            return
        }
        let kind: ScreenshotAnnotation.Kind
        switch controller.selectedTool {
        case .arrow: kind = .arrow
        case .rect: kind = .rect
        case .ellipse: kind = .ellipse
        case .highlight: kind = .highlight
        case .freehand: kind = .freehand
        case .text: kind = .text
        case .stepBadge: kind = .stepBadge
        case .blurRedact: kind = .blurRedact
        case .pixelateRedact: kind = .pixelateRedact
        case .crop: return
        }
        let ann = ScreenshotAnnotation(
            kind: kind,
            start: start,
            end: end,
            points: freehandPoints,
            colorHex: controller.selectedColorHex,
            strokeWidth: controller.strokeWidth,
            text: controller.pendingTextLabel,
            stepNumber: controller.state.nextStepNumber
        )
        controller.state.add(ann)
    }

    private func aspectFitSize(imageWidth: CGFloat, imageHeight: CGFloat, in container: CGSize) -> CGSize {
        let availW = max(60, container.width - 32)
        let availH = max(60, container.height - 32)
        let scale = min(availW / max(1, imageWidth), availH / max(1, imageHeight))
        return CGSize(width: imageWidth * scale, height: imageHeight * scale)
    }

    private func color(for hex: String) -> Color {
        let raw = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        var value: UInt64 = 0xF59E0B
        Scanner(string: raw).scanHexInt64(&value)
        return Color(hex: UInt32(value))
    }
}

private struct WhiteboardPaletteHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

private struct EditorCanvasShortcutModifier: ViewModifier {
    let active: Bool
    let key: KeyEquivalent
    let modifiers: EventModifiers

    func body(content: Content) -> some View {
        if active {
            content.keyboardShortcut(key, modifiers: modifiers)
        } else {
            content
        }
    }
}
