import AppKit
import ScreenCaptureKit
import Vision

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
            let scale = 1280 / max(frame.width, frame.height)
            let configuration = SCStreamConfiguration()
            configuration.width = Int(frame.width * scale)
            configuration.height = Int(frame.height * scale)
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
                let start = String.Index(utf16Offset: span.utf16Start, in: raw)
                let end = String.Index(utf16Offset: span.utf16End, in: raw)
                guard start < end, let rectangle = try? candidate.boundingBox(for: start..<end),
                      let global = globalFrame(rectangle.boundingBox, in: frame) else { continue }
                boxes.append((span.text, global))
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

    /// A normalized Vision box, bottom-left origin, expanded by 4 points. Nil when it is not a box.
    private nonisolated static func globalFrame(_ box: CGRect, in frame: CGRect) -> CGRect? {
        guard box.width > 0, box.height > 0 else { return nil }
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
