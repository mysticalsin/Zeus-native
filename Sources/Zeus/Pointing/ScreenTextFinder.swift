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
        /// Granted because `frontRead` already checked Screen Recording. Callers that did not
        /// capture must not copy this flag onto a guessed box.
        var word: OCRWordBox
        var display: CGRect
        /// The Vision line this box came from. A secret line drops every box that shares it.
        var lineID: String
    }

    struct FrontRead: Sendable {
        var display: CGRect?
        /// Word boxes, plus a multi-word line so a point at the whole phrase can still match.
        var boxes: [Box]
        /// One box per recognized line. Explain sharing uses these, not the split words.
        var lines: [Box]
    }

    static func frontDisplay() async -> [Box] {
        await frontRead().boxes
    }

    /// The display under the pointer and the words read from it. Empty unless Screen Recording
    /// is already granted. This does not prompt. Zeus's own windows are excluded from the capture.
    static func frontRead() async -> FrontRead {
        guard CGPreflightScreenCaptureAccess() else { return FrontRead(display: nil, boxes: [], lines: []) }
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        guard let screen, let displayID = screen.displayID else { return FrontRead(display: nil, boxes: [], lines: []) }
        let frame = screen.frame
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            guard let display = content.displays.first(where: { $0.displayID == displayID }),
                  let pixels = ScreenCapturePlan.pixels(width: Double(frame.width), height: Double(frame.height)) else {
                return FrontRead(display: frame, boxes: [], lines: [])
            }
            let ownPID = ProcessInfo.processInfo.processIdentifier
            let ownApps = content.applications.filter { $0.processID == ownPID }
            let configuration = SCStreamConfiguration()
            configuration.width = pixels.width
            configuration.height = pixels.height
            configuration.showsCursor = false
            let filter = SCContentFilter(display: display, excludingApplications: ownApps, exceptingWindows: [])
            let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
            let found = await Task.detached(priority: .userInitiated) {
                Self.read(image, in: frame)
            }.value
            return FrontRead(display: frame, boxes: found.boxes, lines: found.lines)
        } catch {
            return FrontRead(display: frame, boxes: [], lines: [])
        }
    }

    /// Vision boxes are normalized with a bottom-left origin, the same as the AppKit screen frame.
    /// Each recognized word is its own box. A line of two or more words is also kept, so a point
    /// at the whole phrase can still match. The line is the only box when a word rect is unavailable.
    nonisolated static func read(_ image: CGImage, in frame: CGRect) -> (boxes: [Box], lines: [Box]) {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        guard (try? handler.perform([request])) != nil else { return ([], []) }
        var boxes: [Box] = []
        var lines: [Box] = []
        for observation in request.results ?? [] {
            guard lines.count < 80 else { break }
            guard let candidate = observation.topCandidates(1).first else { continue }
            let raw = candidate.string
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, let lineRect = globalFrame(observation.boundingBox, in: frame) else { continue }
            let lineID = "l\(lines.count + 1)"
            let lineWord = wordBox(text: trimmed, normalized: observation.boundingBox)
            lines.append(Box(id: lineID, text: trimmed, frame: lineRect, word: lineWord, display: frame, lineID: lineID))
            let spans = VoiceVisualExplainRouter.wordSpans(in: raw)
            var wordCount = 0
            for span in spans {
                guard boxes.count < 80 else { break }
                let start = String.Index(utf16Offset: span.utf16Start, in: raw)
                let end = String.Index(utf16Offset: span.utf16End, in: raw)
                guard start < end, let rectangle = try? candidate.boundingBox(for: start..<end),
                      let global = globalFrame(rectangle.boundingBox, in: frame) else { continue }
                let id = "\(lineID)w\(wordCount + 1)"
                boxes.append(Box(id: id, text: span.text, frame: global,
                                  word: wordBox(text: span.text, normalized: rectangle.boundingBox),
                                  display: frame, lineID: lineID))
                wordCount += 1
            }
            if wordCount == 0 || spans.count >= 2, boxes.count < 80 {
                boxes.append(Box(id: lineID, text: trimmed, frame: lineRect, word: lineWord, display: frame, lineID: lineID))
            }
        }
        return (boxes, lines)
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

    /// The unpadded normalized box. `granted` is true because this function runs only after a capture.
    private nonisolated static func wordBox(text: String, normalized box: CGRect) -> OCRWordBox {
        OCRWordBox(text: text, normalizedX: box.minX, normalizedY: box.minY,
                   normalizedWidth: box.width, normalizedHeight: box.height, granted: true)
    }
}
