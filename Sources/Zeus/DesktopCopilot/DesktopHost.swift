import AppKit
import ApplicationServices
import CoreGraphics
import Foundation
import ZeusCore

/// One display frame as the host hands it over: the JPEG the capture produced, where that display sits in
/// Quartz space, and how many JPEG encodes the capture cost (one per display for today's all-display capture).
/// The executor decodes the JPEG itself, so a decode is counted where it happens.
struct DesktopRawCapture: @unchecked Sendable {
    let jpegData: Data
    let displayBounds: DesktopRect
    let jpegEncodes: Int
}

/// A host that wraps another and forwards to it (the Zeus Live cursor tap). The chain is walkable so a decorator
/// can be unlinked by identity even when a later one has been put on top of it.
@MainActor
protocol DesktopHostDecorating: DesktopHost {
    var wrappedHost: any DesktopHost { get set }
}

/// One input the executor asks the system to post. Values only, so a recording poster can compare them.
enum DesktopInputEvent: Equatable, Sendable {
    case mouseMove(to: DesktopPoint)
    case click(at: DesktopPoint, rightButton: Bool, clickCount: Int)
    case scroll(dy: Int)
    case chord(String)
    case unicodeText(String)
}

/// Everything the Desktop Copilot executor and agent need from the machine: frames, Accessibility, input,
/// time and the model. `SystemDesktopHost` delegates to today's code and changes nothing. `SyntheticDesktop`
/// (test support) answers from scripts, so the real executor and agent run in a test with no display, no
/// Accessibility, no events posted and no waiting.
///
/// Background monitors (the 45 ms takeover poll, the 35 ms AXPress poll) deliberately stay on real sleeps:
/// they are not on the action path, and a fake sleep would turn them into a busy loop on the main actor.
@MainActor
protocol DesktopHost: AnyObject {
    /// One capture of the primary display, encoded as JPEG. `nil` when nothing could be captured.
    func captureDisplayFrame() async -> DesktopRawCapture?

    /// The front window's control map, one Accessibility walk.
    func accessibilitySnapshot() async -> DesktopControlSnapshot?
    /// Whether `target` is still live, focused, unoccluded and unchanged.
    func accessibilityStillMatches(_ target: DesktopControlTarget) async -> Bool
    /// `AXPress` on `target`, once, without moving the pointer.
    func accessibilityPress(_ target: DesktopControlTarget) async -> Bool
    /// Whether the focused element is a password or secure field.
    func focusedElementIsSecure() -> Bool
    /// Zeus just posted input (or pressed): the app changed and may have said nothing, so the world model must not
    /// serve the map from before it. Ordered with every notification. Hosts without a world model ignore it.
    func noteSyntheticInput()
    /// The cached map missed where the model means to act: forget it, so the next snapshot is a real walk.
    func accessibilityInvalidate()
    /// A run starts or ends: Accessibility work in flight for the earlier run is cancelled. The world model is kept
    /// and reused only if it is still fresh.
    func accessibilityCancelInFlight()

    /// Posts one input event. Throws only for a chord the system cannot map.
    func post(_ event: DesktopInputEvent) throws
    /// Where the system pointer is, in Quartz coordinates.
    func pointerLocation() -> DesktopPoint
    /// Seconds since the last key-down from any source.
    func secondsSinceLastKeyDown() -> TimeInterval

    /// Milliseconds on a monotonic clock.
    func nowMs() -> Double
    /// A fixed wait on the action path. Returns early, without throwing, when the task is cancelled.
    func sleep(milliseconds: Int) async

    /// A model to use instead of the configured brain. The real host returns `nil`.
    func modelProviderOverride() -> BrainProvider?
}

extension DesktopHost {
    func noteSyntheticInput() {}
    func accessibilityInvalidate() {}
    func accessibilityCancelInFlight() {}
}

/// The real machine. Each method is the code the executor ran inline before the seam existed.
@MainActor
final class SystemDesktopHost: DesktopHost {
    func captureDisplayFrame() async -> DesktopRawCapture? {
        let shots = await ScreenCapture.captureAll()
        let primaryFrame = NSScreen.screens.first?.frame
        let shot = shots.first(where: { s in
            guard let primaryFrame else { return true }
            return abs(s.displayFrame.minX - primaryFrame.minX) < 2
                && abs(s.displayFrame.minY - primaryFrame.minY) < 2
                && abs(s.displayFrame.width - primaryFrame.width) < 2
                && abs(s.displayFrame.height - primaryFrame.height) < 2
        }) ?? shots.first
        guard let shot, !shot.jpegData.isEmpty else { return nil }
        let bounds = shot.displayFrame.width > 0 && shot.displayFrame.height > 0
            ? DesktopCopilotExecutor.quartzBounds(for: shot.displayFrame)
            : DesktopCopilotExecutor.primaryDisplayBounds()
        return DesktopRawCapture(jpegData: shot.jpegData, displayBounds: bounds, jpegEncodes: shots.count)
    }

    func accessibilitySnapshot() async -> DesktopControlSnapshot? {
        await DesktopAXScanner.shared.snapshot()
    }

    func accessibilityStillMatches(_ target: DesktopControlTarget) async -> Bool {
        await DesktopAXScanner.shared.matches(target)
    }

    func accessibilityPress(_ target: DesktopControlTarget) async -> Bool {
        await DesktopAXScanner.shared.press(target)
    }

    func accessibilityInvalidate() {
        DesktopAXScanner.shared.invalidateWorld()
    }

    func noteSyntheticInput() {
        DesktopAXScanner.shared.noteSyntheticInput()
    }

    func accessibilityCancelInFlight() {
        DesktopAXScanner.shared.cancelInFlight()
    }

    func focusedElementIsSecure() -> Bool {
        guard let focused = AXFinder.focusedElement() else { return false }
        return AXFinder.isSecure(focused)
    }

    func post(_ event: DesktopInputEvent) throws {
        switch event {
        case .mouseMove(let point):
            DesktopCopilotExecutor.postMouseMove(to: point)
        case .click(let point, let rightButton, let clickCount):
            DesktopCopilotExecutor.postMouseClick(at: point, rightButton: rightButton, clickCount: clickCount)
        case .scroll(let dy):
            DesktopCopilotExecutor.postScroll(dy: dy)
        case .chord(let raw):
            try DesktopCopilotExecutor.postChord(raw)
        case .unicodeText(let text):
            DesktopCopilotExecutor.postUnicodeText(text)
        }
    }

    func pointerLocation() -> DesktopPoint {
        DesktopCopilotExecutor.currentQuartzPointer()
    }

    func secondsSinceLastKeyDown() -> TimeInterval {
        CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: .keyDown)
    }

    func nowMs() -> Double {
        ProcessInfo.processInfo.systemUptime * 1000.0
    }

    func sleep(milliseconds: Int) async {
        try? await Task.sleep(for: .milliseconds(milliseconds))
    }

    func modelProviderOverride() -> BrainProvider? { nil }
}
