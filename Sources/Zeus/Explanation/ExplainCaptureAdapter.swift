import AppKit
import ZeusCore

/// One already-granted read of the display under the pointer, for an explain overlay.
///
/// `ScreenTextFinder` returns nothing and does not prompt when Screen Recording is off.
/// This adapter does not call `CGRequestScreenCaptureAccess`, does not save pixels,
/// and does not send the image to a model.
@MainActor
enum ExplainCaptureAdapter {
    private static var nextRevision = 1

    static func reading() async -> ExplainDisplayReading? {
        let boxes = await ScreenTextFinder.frontDisplay()
        guard !boxes.isEmpty else { return nil }
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        guard let screen, let displayID = screen.displayID else { return nil }
        let frame = screen.frame
        guard frame.width > 1, frame.height > 1 else { return nil }
        let revision = nextRevision
        nextRevision += 1
        let lines = boxes.map { box in
            ExplainOCRLine(
                id: box.id, text: box.text,
                minX: Double(box.frame.minX), minY: Double(box.frame.minY),
                width: Double(box.frame.width), height: Double(box.frame.height))
        }
        return ExplainDisplayReading(
            displayID: Int(displayID), revision: revision,
            displayMinX: Double(frame.minX), displayMinY: Double(frame.minY),
            displayWidth: Double(frame.width), displayHeight: Double(frame.height),
            lines: lines, screenRecordingGranted: true)
    }
}
