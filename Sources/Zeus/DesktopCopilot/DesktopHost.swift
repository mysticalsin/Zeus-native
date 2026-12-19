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

/// Everything the Desktop Copilot executor and agent need from the machine: frames, Accessibility, input,
/// time and the model. `SystemDesktopHost` delegates to today's code and changes nothing. `SyntheticDesktop`
/// (test support) answers from scripts, so the real executor and agent run in a test with no display, no
/// Accessibility, no events posted and no waiting.
///
/// The 35 ms AXPress poll deliberately stays on a real sleep: it is not on the action path, and a fake sleep
/// would turn it into a busy loop on the main actor. The takeover monitor is event-based and has no poll.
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

    /// The one door for synthetic input. It tags every event, honours the kill flag, refuses typing under
    /// secure input and while Drive runs, and counts what it posts. See `DesktopInputPoster`.
    var inputPoster: any DesktopInputPoster { get }
    /// The takeover monitor's view of the person's input (a listen-only tap on the real machine).
    func makeInputObserver() -> any DesktopInputObserver
    /// The Escape tap that consumes the key while a run is active.
    func makeEscapeInterceptor() -> any DesktopEscapeInterceptor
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
    let inputPoster: any DesktopInputPoster = SystemInputPoster()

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

    func makeInputObserver() -> any DesktopInputObserver { SystemInputObserver() }

    func makeEscapeInterceptor() -> any DesktopEscapeInterceptor { SystemEscapeInterceptor() }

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
