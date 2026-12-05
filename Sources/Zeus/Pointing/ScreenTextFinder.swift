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

    static func frontDisplay() async -> [Box] {
        guard CGPreflightScreenCaptureAccess() else { return [] }
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        guard let screen, let displayID = screen.displayID else { return [] }
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            guard let display = content.displays.first(where: { $0.displayID == displayID }) else { return [] }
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
            return found.enumerated().map { index, item in
                Box(id: "o\(index + 1)", text: item.text, frame: item.frame)
            }
        } catch {
            return []
        }
    }

    /// Vision boxes are normalized with a bottom-left origin, the same as the AppKit screen frame.
    nonisolated static func read(_ image: CGImage, in frame: CGRect) -> [(text: String, frame: CGRect)] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        guard (try? handler.perform([request])) != nil else { return [] }
        var boxes: [(text: String, frame: CGRect)] = []
        for observation in (request.results ?? []).prefix(80) {
            guard let text = observation.topCandidates(1).first?.string
                .trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { continue }
            let box = observation.boundingBox
            guard box.width > 0, box.height > 0 else { continue }
            let global = CGRect(
                x: frame.minX + box.minX * frame.width,
                y: frame.minY + box.minY * frame.height,
                width: box.width * frame.width,
                height: box.height * frame.height
            ).insetBy(dx: -4, dy: -4)
            guard global.width > 1, global.height > 1 else { continue }
            boxes.append((text, global))
        }
        return boxes
    }
}
