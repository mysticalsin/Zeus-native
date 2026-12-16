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
    // MARK: - Frame Observation & Local AX Pointing

    func capturePrimaryFrame(allowCached: Bool = false) async -> FrameSnapshot? {
        if allowCached, let cached = takeFreshFrame() {
            return cached
        }
        if let frameCaptureOverride {
            return await frameCaptureOverride()
        }
        guard hasScreenPermission else { return nil }
        let reviewBefore = DesktopActionReviewController.shared.reviewCount
        let token = epoch
        guard !DesktopActionReviewController.shared.isReviewing else { return nil }
        let shots = await ScreenCapture.captureAll()
        let primaryFrame = NSScreen.screens.first?.frame
        let shot = shots.first(where: { s in
            guard let primaryFrame else { return true }
            return abs(s.displayFrame.minX - primaryFrame.minX) < 2
                && abs(s.displayFrame.minY - primaryFrame.minY) < 2
                && abs(s.displayFrame.width - primaryFrame.width) < 2
                && abs(s.displayFrame.height - primaryFrame.height) < 2
        }) ?? shots.first
        guard let shot,
              !shot.jpegData.isEmpty,
              token == epoch,
              reviewBefore == DesktopActionReviewController.shared.reviewCount,
              !DesktopActionReviewController.shared.isReviewing,
              let source = CGImageSourceCreateWithData(shot.jpegData as CFData, nil),
              let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            return nil
        }
        let bounds = shot.displayFrame.width > 0 && shot.displayFrame.height > 0
            ? Self.quartzBounds(for: shot.displayFrame)
            : Self.primaryDisplayBounds()
        return FrameSnapshot(
            jpegData: shot.jpegData,
            cgImage: cgImage,
            width: cgImage.width,
            height: cgImage.height,
            capturedAtMs: Self.nowMs(),
            displayBounds: bounds
        )
    }

    func takeFreshFrame() -> FrameSnapshot? {
        guard let cached = freshFrameCache else { return nil }
        freshFrameCache = nil
        return (Self.nowMs() - cached.capturedAtMs) < 180.0 ? cached : nil
    }

    /// Captures the foreground AX control map and optionally returns sanitized hints for the model.
    func observe(frame: FrameSnapshot?, shareHints: Bool) async -> String {
        guard let frame else {
            cachedObservation = nil
            DesktopAXScanner.shared.clear()
            return ""
        }
        guardState.beginObservation()
        guard isAccessibilityTrusted else {
            cachedObservation = (frame, nil)
            return ""
        }
        let snapshot = await DesktopAXScanner.shared.snapshot()
        let mapped = DesktopControlMap.build(snapshot: snapshot, bounds: frame.displayBounds)
        cachedObservation = (frame, mapped)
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
        let snapshot = await DesktopAXScanner.shared.snapshot()
        guard token == epoch else { return false }
        let mapped = DesktopControlMap.build(snapshot: snapshot, bounds: Self.primaryDisplayBounds())
        guard let item = DesktopControlMap.findLabel(mapped, query: query) else { return false }
        let stillValid = await DesktopAXScanner.shared.matches(item.target)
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
            try? await Task.sleep(for: .milliseconds(100))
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
