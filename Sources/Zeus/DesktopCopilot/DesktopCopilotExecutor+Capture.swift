import AppKit
import ApplicationServices
import AVFoundation
import CoreGraphics
import CoreMedia
import CoreVideo
import ImageIO
import UniformTypeIdentifiers
import Vision
import ZeusCore

@MainActor
extension DesktopCopilotExecutor {
    /// One observed frame. Stream frames stay `CGImage`s; the JPEG a model upload needs is made on first use.
    struct FrameSnapshot: @unchecked Sendable {
        let cgImage: CGImage
        let width: Int
        let height: Int
        let capturedAtMs: Double
        let displayBounds: DesktopRect
        /// Where this frame sits in the stream. `.none` for a one-shot capture or a test frame.
        let mark: DesktopFrameMark
        let jpeg: DesktopFrameJPEG

        var jpegData: Data { jpeg.data }

        init(
            jpegData: Data,
            cgImage: CGImage,
            width: Int,
            height: Int,
            capturedAtMs: Double,
            displayBounds: DesktopRect,
            mark: DesktopFrameMark = .none
        ) {
            self.cgImage = cgImage
            self.width = width
            self.height = height
            self.capturedAtMs = capturedAtMs
            self.displayBounds = displayBounds
            self.mark = mark
            self.jpeg = DesktopFrameJPEG(image: cgImage, encoded: jpegData, tally: nil)
        }

        init(streamFrame: DesktopStreamFrame, encodeTally: DesktopEncodeTally) {
            self.cgImage = streamFrame.image
            self.width = streamFrame.image.width
            self.height = streamFrame.image.height
            self.capturedAtMs = streamFrame.capturedAtMs
            self.displayBounds = streamFrame.displayBounds
            self.mark = streamFrame.mark
            self.jpeg = DesktopFrameJPEG(image: streamFrame.image, encoded: nil, tally: encodeTally)
        }
    }

    // MARK: - Frame Observation & Local AX Pointing

    /// The newest frame. `actionPath` marks a read made inside a step (the post-review recheck, verification)
    /// as opposed to the observation a round starts from, so the bench can count the two apart.
    ///
    /// The stream is the first choice. When it is not running, was not asked for, or its newest frame went stale,
    /// ONE capture through the host takes its place: a missing stream never leaves the agent blind and never
    /// lets a stale frame be acted on. `useStream: false` goes straight to that capture (the caller already knows
    /// the stream could not come back).
    func capturePrimaryFrame(allowCached: Bool = false, actionPath: Bool = false, useStream: Bool = true) async -> FrameSnapshot? {
        if allowCached, let cached = takeFreshFrame() {
            VoiceLatency.shared.mark(.frameReady)
            return cached
        }
        if let frameCaptureOverride {
            countFrameRead(actionPath: actionPath)
            let overridden = await frameCaptureOverride()
            if overridden != nil { VoiceLatency.shared.mark(.frameReady) }
            return overridden
        }
        guard hasScreenPermission else { return nil }
        let reviewBefore = DesktopActionReviewController.shared.reviewCount
        let token = epoch
        guard !DesktopActionReviewController.shared.isReviewing else { return nil }
        // The previous action's screen is still moving: it settles before the next frame is read.
        await finishPendingSettle(token: token)
        guard token == epoch, !Task.isCancelled else { return nil }
        countFrameRead(actionPath: actionPath)
        var frame: FrameSnapshot?
        if useStream {
            // An observation makes sure the stream runs on the display under the pointer. A read inside a step
            // trusts a stream that is delivering, and only asks for it again if it is not (after a review).
            let streamReady = actionPath && host.frameStreamDeliversEvents ? true : await host.ensureFrameStream()
            if streamReady, let streamFrame = await host.latestFrame(maxAgeMs: DesktopFrameFreshness.defaultMaxAgeMs) {
                frame = FrameSnapshot(streamFrame: streamFrame, encodeTally: jpegEncodeTally)
            }
        }
        if frame == nil { frame = await captureOneShotFrame() }
        guard let frame,
              token == epoch,
              reviewBefore == DesktopActionReviewController.shared.reviewCount,
              !DesktopActionReviewController.shared.isReviewing else {
            return nil
        }
        VoiceLatency.shared.mark(.frameReady)
        return frame
    }

    private func countFrameRead(actionPath: Bool) {
        counters.screenshots += 1
        if actionPath { counters.actionPathFrameReads += 1 }
    }

    /// Who owns the target right now: the app under the point the step aims at (Zeus's own windows do not count,
    /// they are not in a frame) and the focused element. A step with no point aims at the pointer.
    func targetIdentity(for step: DesktopActionStep, bounds: DesktopRect) -> DesktopTargetIdentity {
        let point: DesktopPoint
        if step.action.isClick || step.action == .move || step.action == .scroll, let nx = step.x, let ny = step.y {
            point = DesktopCoordinateSpace.screenPoint(normalizedX: nx, normalizedY: ny, in: bounds)
        } else {
            point = host.pointerLocation()
        }
        return DesktopTargetIdentity(
            targetOwnerProcessID: host.targetOwnerProcessID(at: point),
            focusedElementIdentity: host.focusedElementIdentity()
        )
    }

    /// The fallback when the stream cannot serve a frame: one display capture as JPEG, decoded back to an image.
    private func captureOneShotFrame() async -> FrameSnapshot? {
        let capture = await host.captureDisplayFrame(containing: DesktopPoint(x: 0, y: 0))
        counters.jpegEncodes += capture?.jpegEncodes ?? 0
        guard let capture,
              let source = CGImageSourceCreateWithData(capture.jpegData as CFData, nil),
              let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            return nil
        }
        counters.jpegDecodes += 1
        return FrameSnapshot(
            jpegData: capture.jpegData,
            cgImage: cgImage,
            width: cgImage.width,
            height: cgImage.height,
            capturedAtMs: host.nowMs(),
            displayBounds: capture.displayBounds
        )
    }

    func takeFreshFrame() -> FrameSnapshot? {
        guard let cached = freshFrameCache else { return nil }
        freshFrameCache = nil
        return (host.nowMs() - cached.capturedAtMs) < 180.0 ? cached : nil
    }

    /// Captures the foreground AX control map and optionally returns sanitized hints for the model.
    /// `prepareJPEG` is set when the frame is about to be uploaded: its JPEG is then encoded on another thread
    /// while the Accessibility walk runs, so the upload does not wait for it.
    func observe(frame: FrameSnapshot?, shareHints: Bool, prepareJPEG: Bool = false) async -> String {
        guard let frame else {
            cachedObservation = nil
            DesktopAXScanner.shared.clear()
            return ""
        }
        beginGuardObservation()
        let jpegTask: Task<Void, Never>? = prepareJPEG ? Task { await frame.jpeg.prepare() } : nil
        guard isAccessibilityTrusted else {
            cachedObservation = (frame, nil)
            observationIsStale = false
            await jpegTask?.value
            return ""
        }
        let snapshot = await host.accessibilitySnapshot()
        VoiceLatency.shared.mark(.axSnapshot)
        let mapped = DesktopControlMap.build(snapshot: snapshot, bounds: frame.displayBounds)
        cachedObservation = (frame, mapped)
        observationIsStale = false
        await jpegTask?.value
        guard shareHints, !mapped.isEmpty else { return "" }
        return DesktopControlMap.hints(mapped)
    }

    /// Attempts local foreground Accessibility pointing for `"point to the <control>"` with zero screenshots/LLM calls.
    func pointLocally(_ text: String, language: String = "auto") async -> Bool {
        guard isAccessibilityTrusted,
              let query = DesktopControlMap.pointTarget(text, language: language) else {
            return false
        }
        let token = epoch
        let snapshot = await host.accessibilitySnapshot()
        VoiceLatency.shared.mark(.axSnapshot)
        guard token == epoch else { return false }
        let mapped = DesktopControlMap.build(snapshot: snapshot, bounds: Self.primaryDisplayBounds())
        guard let item = DesktopControlMap.findLabel(mapped, query: query) else { return false }
        let stillValid = await host.accessibilityStillMatches(item.target)
        guard stillValid, token == epoch else { return false }
        DesktopOverlayMarksController.shared.show(
            mark: DesktopActionStep(action: .label, x: Double(item.x), y: Double(item.y), text: query.label)
        )
        return true
    }

    /// Runs local Vision OCR exact-line matching for visual pointing refinement ONLY (never clicks).
    func findPointByOCR(frame: FrameSnapshot, target: String) async -> DesktopPoint? {
        let image = frame.cgImage
        let width = Double(frame.width)
        let height = Double(frame.height)
        return await Task.detached(priority: .userInitiated) {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = false
            let handler = VNImageRequestHandler(cgImage: image, options: [:])
            guard (try? handler.perform([request])) != nil else { return nil }
            var wordBoxes: [DesktopPointingOCRMatcher.WordBox] = []
            for observation in request.results ?? [] {
                guard let candidate = observation.topCandidates(1).first else { continue }
                let text = candidate.string
                let words = text.split(whereSeparator: \.isWhitespace)
                guard !words.isEmpty else { continue }
                // Vision boundingBox uses bottom-left origin; flip Y to top-left pixels.
                let lineBox = observation.boundingBox
                let lineTop = (1.0 - Double(lineBox.maxY)) * height
                let lineBottom = (1.0 - Double(lineBox.minY)) * height
                let lineLeft = Double(lineBox.minX) * width
                let lineRight = Double(lineBox.maxX) * width
                let conf = Double(candidate.confidence)
                for (idx, word) in words.enumerated() {
                    let fracStart = Double(idx) / Double(words.count)
                    let fracEnd = Double(idx + 1) / Double(words.count)
                    let wl = lineLeft + (lineRight - lineLeft) * fracStart
                    let wr = lineLeft + (lineRight - lineLeft) * fracEnd
                    wordBoxes.append(DesktopPointingOCRMatcher.WordBox(
                        text: String(word),
                        confidence: conf,
                        endsLine: idx == words.count - 1,
                        left: wl,
                        top: lineTop,
                        right: wr,
                        bottom: lineBottom
                    ))
                }
            }
            return DesktopPointingOCRMatcher.matchLabel(words: wordBoxes, target: target, width: width, height: height)
        }.value
    }

    // MARK: - Silent Screen Recording (1-15 s)

    func recordSilentClip(seconds: Int, token: UInt64) async throws -> URL {
        let clampedSeconds = min(15, max(1, seconds))
        let moviesDir = FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Movies")
        try? FileManager.default.createDirectory(at: moviesDir, withIntermediateDirectories: true)
        let timestamp = Int(Date().timeIntervalSince1970)
        let outputURL = moviesDir.appendingPathComponent("Zeus-Desktop-\(timestamp).mp4")
        try? FileManager.default.removeItem(at: outputURL)

        let first = await capturePrimaryFrame()
        guard let first else { throw DesktopExecutorError.screenPermissionMissing }
        let width = max(16, (first.width / 2) * 2)
        let height = max(16, (first.height / 2) * 2)

        let writer = try AVAssetWriter(outputURL: outputURL, fileType: .mp4)
        let settings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
        ]
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        input.expectsMediaDataInRealTime = true
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: width,
                kCVPixelBufferHeightKey as String: height,
            ]
        )
        guard writer.canAdd(input) else {
            throw DesktopExecutorError.unsupported("Could not configure video recording.")
        }
        writer.add(input)
        guard writer.startWriting() else {
            throw DesktopExecutorError.unsupported("Could not start video recording.")
        }
        writer.startSession(atSourceTime: .zero)

        let fps = 10
        let totalFrames = clampedSeconds * fps
        let recordingStartMs = host.nowMs()
        var lastImage = first.cgImage
        for frameIdx in 0..<totalFrames {
            if token != epoch || Task.isCancelled {
                writer.cancelWriting()
                try? FileManager.default.removeItem(at: outputURL)
                throw DesktopExecutorError.cancelled
            }
            if frameIdx > 0, let next = await capturePrimaryFrame() {
                lastImage = next.cgImage
            }
            if input.isReadyForMoreMediaData, let buffer = Self.pixelBuffer(from: lastImage, width: width, height: height) {
                let pts = CMTime(value: CMTimeValue(frameIdx), timescale: CMTimeScale(fps))
                adaptor.append(buffer, withPresentationTime: pts)
            }
            // Pace on the stream's frame events up to the next frame's due time, not a fixed 100 ms sleep.
            let nextFrameDueMs = recordingStartMs + Double(frameIdx + 1) * 1_000.0 / Double(fps)
            while host.nowMs() < nextFrameDueMs {
                guard token == epoch, !Task.isCancelled else { break }
                _ = await host.nextFrameEvent(after: host.frameStreamMark(), deadlineMs: nextFrameDueMs)
            }
        }
        input.markAsFinished()
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            writer.finishWriting {
                continuation.resume()
            }
        }
        guard writer.status == .completed else {
            try? FileManager.default.removeItem(at: outputURL)
            throw DesktopExecutorError.unsupported("Screen recording failed to finalize.")
        }
        return outputURL
    }

    static func pixelBuffer(from image: CGImage, width: Int, height: Int) -> CVPixelBuffer? {
        var buffer: CVPixelBuffer?
        let status = CVPixelBufferCreate(
            kCFAllocatorDefault, width, height, kCVPixelFormatType_32BGRA, nil, &buffer
        )
        guard status == kCVReturnSuccess, let buffer else { return nil }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return nil }
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: base,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
            space: colorSpace,
            bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        ) else { return nil }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return buffer
    }

    // MARK: - Review Preview & Visual Patch Comparison

    static func makeReviewRequest(
        step: DesktopActionStep,
        controlName: String?,
        frame: FrameSnapshot
    ) -> DesktopActionReviewRequest {
        // Where the action lands on screen, so the card opens on that display rather than wherever the pointer is.
        let targetScreenPoint: CGPoint? = {
            guard let nx = step.x, let ny = step.y else { return nil }
            return DesktopReviewPlacement.appKitPoint(
                normalizedX: nx, normalizedY: ny, displayBounds: frame.displayBounds,
                primaryScreenHeight: Double(NSScreen.screens.first?.frame.height ?? 0)
            )
        }()
        if step.action.isClick, let nx = step.x, let ny = step.y {
            let patch = DesktopPatchCompare.clickPatchRect(
                normalizedX: nx, normalizedY: ny, imageWidth: frame.width, imageHeight: frame.height
            )
            let cropRect = CGRect(x: patch.x, y: patch.y, width: patch.width, height: patch.height)
            if let cropped = frame.cgImage.cropping(to: cropRect) {
                let size = CGSize(width: cropped.width, height: cropped.height)
                return DesktopActionReviewRequest(
                    step: step,
                    controlName: controlName,
                    previewImage: NSImage(cgImage: cropped, size: size),
                    markerPoint: CGPoint(x: patch.markerX, y: patch.markerY),
                    previewSize: size,
                    targetScreenPoint: targetScreenPoint
                )
            }
        } else if step.action == .copyRegion {
            let crop = DesktopCoordinateSpace.pixelCropRect(
                x: step.x ?? 0, y: step.y ?? 0, w: step.w ?? 1000, h: step.h ?? 1000,
                imageWidth: frame.width, imageHeight: frame.height
            )
            if let cropped = frame.cgImage.cropping(to: CGRect(x: crop.x, y: crop.y, width: crop.width, height: crop.height)) {
                let size = CGSize(width: cropped.width, height: cropped.height)
                return DesktopActionReviewRequest(
                    step: step,
                    controlName: controlName,
                    previewImage: NSImage(cgImage: cropped, size: size),
                    markerPoint: nil,
                    previewSize: size,
                    targetScreenPoint: targetScreenPoint
                )
            }
        }
        return DesktopActionReviewRequest(
            step: step,
            controlName: controlName,
            previewImage: nil,
            markerPoint: nil,
            previewSize: nil,
            targetScreenPoint: targetScreenPoint
        )
    }

    static func encodePNG(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return data as Data
    }
}

/// A frame's JPEG, made when first asked for. A stream frame has none until a model upload needs it, and
/// `observe` can ask ahead of time on another thread. Counts each encode it makes in the run counters.
final class DesktopFrameJPEG: @unchecked Sendable {
    private let lock = NSLock()
    private let image: CGImage
    private let tally: DesktopEncodeTally?
    private var encoded: Data?

    init(image: CGImage, encoded: Data?, tally: DesktopEncodeTally?) {
        self.image = image
        self.encoded = encoded
        self.tally = tally
    }

    var data: Data {
        lock.withLock {
            if let encoded { return encoded }
            let made = Self.encode(image) ?? Data()
            tally?.add()
            encoded = made
            return made
        }
    }

    /// Encodes off the calling actor. Returns when the JPEG is ready.
    func prepare() async {
        await Task.detached(priority: .userInitiated) { [self] in _ = data }.value
    }

    private static func encode(_ image: CGImage) -> Data? {
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.82] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }
}

/// JPEG encodes made by frames, readable from any thread. The executor folds it into `counters.jpegEncodes`.
final class DesktopEncodeTally: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0

    func add() { lock.withLock { count += 1 } }
    var value: Int { lock.withLock { count } }
}
