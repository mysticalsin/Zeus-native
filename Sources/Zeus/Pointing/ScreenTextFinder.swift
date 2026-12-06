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
        /// Granted because `frontDisplay` already checked Screen Recording. Callers that did not
        /// capture must not copy this flag onto a guessed box.
        var word: OCRWordBox
        var display: CGRect
    }

    struct FrontRead: Sendable {
        var display: CGRect?
        var boxes: [Box]
    }

    static func frontDisplay() async -> [Box] {
        await frontRead().boxes
    }

    /// The display under the pointer and the words read from it. Empty unless Screen Recording
    /// is already granted. This does not prompt.
    static func frontRead() async -> FrontRead {
        guard CGPreflightScreenCaptureAccess() else { return FrontRead(display: nil, boxes: []) }
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        guard let screen, let displayID = screen.displayID else { return FrontRead(display: nil, boxes: []) }
        let frame = screen.frame
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            guard let display = content.displays.first(where: { $0.displayID == displayID }),
                  let pixels = ScreenCapturePlan.pixels(width: Double(frame.width), height: Double(frame.height)) else {
                return FrontRead(display: frame, boxes: [])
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
            let boxes = found.enumerated().map { index, item in
                Box(id: "o\(index + 1)", text: item.text, frame: item.frame, word: item.word, display: frame)
            }
            return FrontRead(display: frame, boxes: boxes)
        } catch {
            return FrontRead(display: frame, boxes: [])
        }
    }

    /// Vision boxes are normalized with a bottom-left origin, the same as the AppKit screen frame.
    nonisolated static func read(_ image: CGImage, in frame: CGRect) -> [(text: String, frame: CGRect, word: OCRWordBox)] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        guard (try? handler.perform([request])) != nil else { return [] }
        var boxes: [(text: String, frame: CGRect, word: OCRWordBox)] = []
        let display = OCRRect(x: frame.minX, y: frame.minY, width: frame.width, height: frame.height)
        for observation in (request.results ?? []).prefix(80) {
            guard let text = observation.topCandidates(1).first?.string
                .trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { continue }
            let box = observation.boundingBox
            let word = OCRWordBox(text: text, normalizedX: box.minX, normalizedY: box.minY,
                                  normalizedWidth: box.width, normalizedHeight: box.height, granted: true)
            guard let placed = OCRWordPlacement.appKit(word, display: display) else { continue }
            let global = CGRect(x: placed.x, y: placed.y, width: placed.width, height: placed.height)
                .insetBy(dx: -4, dy: -4)
            guard global.width > 1, global.height > 1 else { continue }
            boxes.append((text, global, word))
        }
        return boxes
    }
}
