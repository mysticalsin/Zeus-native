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
    /// One capture of the display under `point` (Quartz space, where the stream would be), encoded as JPEG.
    /// `nil` when nothing could be captured. Only the fallback when no frame stream can be started or its frame
    /// is stale; the action path reads the stream below.
    func captureDisplayFrame(containing point: DesktopPoint) async -> DesktopRawCapture?

    // MARK: Frame stream (L1)

    /// True while a stream is running and delivering frames (a stalled one is not), so a caller can wait on
    /// change events and trust their silence.
    var frameStreamDeliversEvents: Bool { get }
    /// Brings the stream up if something asked for it (a routed desktop run) and the lifecycle allows it (never
    /// while a review card is open), on the display under the pointer, and waits for its first frame. `false`
    /// when no stream can be had: the caller reads one frame through `captureDisplayFrame` instead. It never
    /// starts a stream nothing asked for.
    func ensureFrameStream() async -> Bool
    /// Starts, keeps or stops the stream: a routed run, a run starting or ending, a review.
    func frameStreamNote(_ event: DesktopFrameStreamLifecycle.Event)
    /// Runs when the idle timeout stops the stream, so anything observed through it can be forgotten.
    func setFrameStreamIdleStopHandler(_ handler: (@MainActor () -> Void)?)
    /// Where the stream is now. Frame changes after a mark are the ones that happened after it.
    func frameStreamMark() -> DesktopFrameMark
    /// The newest frame, or `nil` when there is none or it went unconfirmed longer than `maxAgeMs` (a stale
    /// frame is never acted on). The pixel copy runs off the main actor.
    func latestFrame(maxAgeMs: Double) async -> DesktopStreamFrame?
    /// The next frame change after `mark`, or `nil` at `deadlineMs` on the host clock. Metadata only.
    func nextFrameEvent(after mark: DesktopFrameMark, deadlineMs: Double) async -> DesktopFrameEvent?
    /// Where the screen was already changing in the `withinMs` before `beforeMs` (frame pixels): a video, a
    /// spinner, a clock. A change there says nothing about an action.
    func recentChangeRegions(beforeMs: Double, withinMs: Double) -> [DesktopRect]
    /// How long the stream has really watched the screen at `atMs` on the host clock, the time it was stopped
    /// (a review card open) not counted, or `nil` with no stream.
    func frameObservedMs(atMs: Double) -> DesktopStreamObserved?
    /// The process that owns the topmost window under `point` (Quartz space), Zeus's own windows excluded, as
    /// they are not in a stream frame. `nil` when nothing else is there.
    func targetOwnerProcessID(at point: DesktopPoint) -> Int32?
    /// A stable identity for the focused element, or `nil` when there is none or it belongs to Zeus.
    func focusedElementIdentity() -> Int?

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

    /// How many times this host went to the real screen. A hermetic test host must stay at zero.
    private(set) var realCaptureCount = 0

    func captureDisplayFrame(containing point: DesktopPoint) async -> DesktopRawCapture? {
        // A test never looks at the developer's real screen, whatever permission the Mac has granted.
        guard !Self.isRunningUnderTests else { return nil }
        realCaptureCount += 1
        let shots = await ScreenCapture.captureAll()
        let displays = shots.map { DesktopCopilotExecutor.quartzBounds(for: $0.displayFrame) }
        let chosen = DesktopDisplayChoice.index(containing: point, in: displays)
        // A point on no display (it just moved off one) takes the primary, as before.
        let shot = chosen.map { shots[$0] } ?? shots.first(where: { $0.displayFrame == NSScreen.screens.first?.frame }) ?? shots.first
        guard let shot, !shot.jpegData.isEmpty else { return nil }
        let bounds = shot.displayFrame.width > 0 && shot.displayFrame.height > 0
            ? DesktopCopilotExecutor.quartzBounds(for: shot.displayFrame)
            : DesktopCopilotExecutor.primaryDisplayBounds()
        return DesktopRawCapture(jpegData: shot.jpegData, displayBounds: bounds, jpegEncodes: shots.count)
    }

    private static var isRunningUnderTests: Bool { DesktopFrameStream.isRunningUnderTests }

    var frameStreamDeliversEvents: Bool { !Self.isRunningUnderTests && DesktopFrameStream.shared.deliversEvents }

    func ensureFrameStream() async -> Bool {
        guard !Self.isRunningUnderTests else { return false }
        return await DesktopFrameStream.shared.ensureRunning()
    }

    func frameStreamNote(_ event: DesktopFrameStreamLifecycle.Event) {
        guard !Self.isRunningUnderTests else { return }
        DesktopFrameStream.shared.note(event)
    }

    func setFrameStreamIdleStopHandler(_ handler: (@MainActor () -> Void)?) {
        DesktopFrameStream.shared.onIdleStop = handler
    }

    func frameStreamMark() -> DesktopFrameMark { DesktopFrameStream.shared.currentMark }

    func latestFrame(maxAgeMs: Double) async -> DesktopStreamFrame? {
        await DesktopFrameStream.shared.latestFrame(maxAgeMs: maxAgeMs)
    }

    func nextFrameEvent(after mark: DesktopFrameMark, deadlineMs: Double) async -> DesktopFrameEvent? {
        await DesktopFrameStream.shared.nextEvent(after: mark, deadlineMs: deadlineMs)
    }

    func frameObservedMs(atMs: Double) -> DesktopStreamObserved? {
        Self.isRunningUnderTests ? nil : DesktopFrameStream.shared.observedMs(atMs: atMs)
    }

    func recentChangeRegions(beforeMs: Double, withinMs: Double) -> [DesktopRect] {
        guard !Self.isRunningUnderTests else { return [] }
        return DesktopFrameStream.shared.recentChangeRegions(beforeMs: beforeMs, withinMs: withinMs)
    }

    func targetOwnerProcessID(at point: DesktopPoint) -> Int32? {
        // Front to back, as the window server lists them. Needs no Screen Recording permission: only owners and bounds.
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return nil
        }
        let windows = list.compactMap { entry -> DesktopWindowInfo? in
            guard let pid = entry[kCGWindowOwnerPID as String] as? Int32,
                  let boundsDictionary = entry[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsDictionary as CFDictionary) else { return nil }
            return DesktopWindowInfo(
                ownerProcessID: pid,
                bounds: DesktopRect(x: bounds.origin.x, y: bounds.origin.y, width: bounds.width, height: bounds.height),
                layer: entry[kCGWindowLayer as String] as? Int ?? 0,
                alpha: entry[kCGWindowAlpha as String] as? Double ?? 1
            )
        }
        let displays = NSScreen.screens.map { DesktopCopilotExecutor.quartzBounds(for: $0.frame) }
        return DesktopWindowHitTest.topmostOwner(at: point, windows: windows, excludingProcessID: ProcessInfo.processInfo.processIdentifier, displayBounds: displays)
    }

    func focusedElementIdentity() -> Int? {
        guard let focused = AXFinder.focusedElement() else { return nil }
        var pid: pid_t = 0
        guard AXUIElementGetPid(focused, &pid) == .success, pid != ProcessInfo.processInfo.processIdentifier else { return nil }
        return Int(bitPattern: UInt(CFHash(focused)))
    }

    func accessibilitySnapshot() async -> DesktopControlSnapshot? {
        await DesktopAXScanner.shared.snapshot()
    }

    func accessibilityStillMatches(_ target: DesktopControlTarget) async -> Bool {
        await DesktopAXScanner.shared.matches(target)
    }

    func accessibilityPress(_ target: DesktopControlTarget) async -> Bool {
        let killFlag = inputPoster.gate.killFlag
        return await DesktopAXScanner.shared.press(target, mayPress: { !killFlag.isTripped })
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

    /// A test never installs a tap on the developer's Mac: `execute` arms one on every run.
    func makeInputObserver() -> any DesktopInputObserver {
        Self.isRunningUnderTests ? InertInputTap() : SystemInputObserver()
    }

    func makeEscapeInterceptor() -> any DesktopEscapeInterceptor {
        Self.isRunningUnderTests ? InertInputTap() : SystemEscapeInterceptor()
    }

    #if DEBUG
    /// Test seam, compiled out of release builds: where the pointer is, so a test never reads the real one.
    var testingPointerLocation: DesktopPoint?
    /// Test seam: seconds since the last key-down, so a test never reads the developer's real typing.
    var testingSecondsSinceLastKeyDown: TimeInterval?
    #endif

    func pointerLocation() -> DesktopPoint {
        #if DEBUG
        if let testingPointerLocation { return testingPointerLocation }
        #endif
        return DesktopCopilotExecutor.currentQuartzPointer()
    }

    func secondsSinceLastKeyDown() -> TimeInterval {
        #if DEBUG
        if let testingSecondsSinceLastKeyDown { return testingSecondsSinceLastKeyDown }
        #endif
        return CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: .keyDown)
    }

    func nowMs() -> Double {
        ProcessInfo.processInfo.systemUptime * 1000.0
    }

    func sleep(milliseconds: Int) async {
        try? await Task.sleep(for: .milliseconds(milliseconds))
    }

    func modelProviderOverride() -> BrainProvider? { nil }
}
