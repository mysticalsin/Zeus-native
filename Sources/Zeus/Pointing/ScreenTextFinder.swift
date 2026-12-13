import AppKit
import ScreenCaptureKit
import Vision
import ZeusCore

/// Reads on-screen words when the accessibility tree has no control with that name.
/// Returns nothing unless Screen Recording is already granted. It does not prompt.
@MainActor
enum ScreenTextFinder {
    struct Box: Sendable {
        var id: String
        var text: String
        var frame: CGRect
    }

    /// Words plus the display they were measured on.
    /// `display` is nil when Screen Recording is not already granted, or the read failed.
    /// This does not prompt.
    struct Read: Sendable {
        var boxes: [Box]
        var display: CGRect?
    }

    static func frontDisplay() async -> [Box] {
        await frontRead().boxes
    }

    static func frontRead() async -> Read {
        guard CGPreflightScreenCaptureAccess() else { return Read(boxes: [], display: nil) }
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        guard let screen, let displayID = screen.displayID else { return Read(boxes: [], display: nil) }
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            guard let display = content.displays.first(where: { $0.displayID == displayID }) else { return Read(boxes: [], display: nil) }
            let ownPID = ProcessInfo.processInfo.processIdentifier
            let ownApps = content.applications.filter { $0.processID == ownPID }
            let frame = screen.frame
            guard frame.width.isFinite, frame.height.isFinite, frame.width > 0, frame.height > 0 else {
                return Read(boxes: [], display: nil)
            }
            let maxSide = max(frame.width, frame.height)
            let scale = 1280 / maxSide
            let configuration = SCStreamConfiguration()
            configuration.width = max(1, Int((frame.width * scale).rounded()))
            configuration.height = max(1, Int((frame.height * scale).rounded()))
            configuration.showsCursor = false
            let filter = SCContentFilter(display: display, excludingApplications: ownApps, exceptingWindows: [])
            let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
            let found = await Task.detached(priority: .userInitiated) {
                Self.read(image, in: frame)
            }.value
            let boxes = found.enumerated().map { index, item in
                Box(id: "o\(index + 1)", text: item.text, frame: item.frame)
            }
            return Read(boxes: boxes, display: frame)
        } catch {
            return Read(boxes: [], display: nil)
        }
    }

    /// Vision boxes are normalized with a bottom-left origin, the same as the AppKit screen frame.
    /// Each recognized word is its own box. A line of two or more words is also kept, so a point
    /// at the whole phrase can still match. The line is the only box when a word rect is unavailable.
    nonisolated static func read(_ image: CGImage, in frame: CGRect) -> [(text: String, frame: CGRect)] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        guard (try? handler.perform([request])) != nil else { return [] }
        var boxes: [(text: String, frame: CGRect)] = []
        for observation in request.results ?? [] {
            guard boxes.count < 80 else { break }
            guard let candidate = observation.topCandidates(1).first else { continue }
            let raw = candidate.string
            let spans = VoiceVisualExplainRouter.wordSpans(in: raw)
            var wordCount = 0
            for span in spans {
                guard boxes.count < 80 else { break }
                let wordFrame = wordFrame(candidate, span: span, in: raw, line: observation.boundingBox, display: frame)
                guard let wordFrame else { continue }
                boxes.append((span.text, wordFrame))
                wordCount += 1
            }
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, boxes.count < 80, let line = globalFrame(observation.boundingBox, in: frame) else { continue }
            if wordCount == 0 || spans.count >= 2 {
                boxes.append((trimmed, line))
            }
        }
        return boxes
    }

    /// The recognizer's range box when it has one, otherwise a horizontal slice of the line.
    private nonisolated static func wordFrame(_ candidate: VNRecognizedText, span: VoiceVisualOCRSpan, in raw: String, line: CGRect, display: CGRect) -> CGRect? {
        if let recognized = recognizedWord(candidate, span: span, in: raw), let global = globalFrame(recognized, in: display) {
            return global
        }
        guard let global = globalFrame(line, in: display) else { return nil }
        guard let slice = VoiceVisualExplainRouter.wordSlice(
            span, in: raw, minX: Double(global.minX), minY: Double(global.minY),
            width: Double(global.width), height: Double(global.height)
        ) else { return nil }
        return CGRect(x: slice.minX, y: slice.minY, width: slice.width, height: slice.height)
    }

    private nonisolated static func recognizedWord(_ candidate: VNRecognizedText, span: VoiceVisualOCRSpan, in raw: String) -> CGRect? {
        guard span.utf16End > span.utf16Start, span.utf16Start >= 0, span.utf16End <= raw.utf16.count else { return nil }
        let start = String.Index(utf16Offset: span.utf16Start, in: raw)
        let end = String.Index(utf16Offset: span.utf16End, in: raw)
        guard start < end else { return nil }
        do {
            guard let rectangle = try candidate.boundingBox(for: start..<end) else { return nil }
            return rectangle.boundingBox
        } catch {
            return nil
        }
    }

    /// A normalized Vision box, bottom-left origin, expanded by 4 points. Nil when it is not a box.
    private nonisolated static func globalFrame(_ box: CGRect, in frame: CGRect) -> CGRect? {
        guard box.minX.isFinite, box.minY.isFinite, box.width.isFinite, box.height.isFinite,
              frame.minX.isFinite, frame.minY.isFinite, frame.width.isFinite, frame.height.isFinite,
              box.width > 0, box.height > 0, frame.width > 0, frame.height > 0 else { return nil }
        let global = CGRect(
            x: frame.minX + box.minX * frame.width,
            y: frame.minY + box.minY * frame.height,
            width: box.width * frame.width,
            height: box.height * frame.height
        ).insetBy(dx: -4, dy: -4)
        guard global.width > 1, global.height > 1 else { return nil }
        return global
    }
}
