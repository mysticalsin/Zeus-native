import AppKit
import ApplicationServices
import Carbon.HIToolbox
import CoreGraphics
import Foundation
import ZeusCore

/// The operating system's view of the person's input, as values. The real one is a listen-only event tap; the
/// synthetic desktop swaps in a scripted one, so no test installs a tap or asks for a permission.
@MainActor
protocol DesktopInputObserver: AnyObject {
    /// Starts reporting. Returns false when the system would not give a tap: no permission already granted
    /// (the observer never asks), or the system refused. The caller then falls back to the pointer poll.
    /// `handler` gets each input with the event's own time on the uptime clock in ms, when the source knows it
    /// (the tap does; a poll does not and passes `nil`).
    func start(_ handler: @escaping @MainActor (DesktopObservedInput, Double?) -> Void) -> Bool
    func stop()
}

/// The active Escape tap: it can consume the key, so it exists only while a run is active. It decides
/// consume-or-pass on its own thread from thread-safe state (`DesktopEscapeState`, `DesktopKillFlag`), so a
/// stalled main actor never delays anyone's typing, and reports what it saw to the main actor for the UI.
@MainActor
protocol DesktopEscapeInterceptor: AnyObject {
    /// Returns false when the system would not give the tap (no Accessibility).
    func start(state: DesktopEscapeState, killFlag: DesktopKillFlag, onEscape: @escaping @MainActor (DesktopEscapeReport) -> Void) -> Bool
    func stop()
}

/// The event-based takeover monitor (G6). The person's first real mouse move, click or key is reported the
/// moment it happens, and Zeus's own events (they carry the Zeus tag) never are.
@MainActor
final class DesktopTakeoverMonitor {
    private var classifier: DesktopTakeoverClassifier
    private let observer: any DesktopInputObserver
    /// Told the reason and, when the source knew it, when the triggering event happened.
    private let onTakeover: @MainActor (DesktopTakeoverReason, Double?) -> Void
    private let clock: @MainActor () -> Double
    private(set) var isRunning = false
    /// Events that happened before this are dropped: a listen-only tap can deliver the person's click on a
    /// review card after the monitor is armed again.
    var ignoreEventsBeforeMs: Double?
    /// Where input comes from while running. `.pointerPoll` means the tap did not start and the caller feeds
    /// `ingest` from a poll.
    private(set) var source: DesktopTakeoverSource?

    init(
        mode: DesktopPointerTolerance,
        initialPointer: DesktopPoint,
        observer: any DesktopInputObserver,
        clock: @escaping @MainActor () -> Double = { ProcessInfo.processInfo.systemUptime * 1000.0 },
        onTakeover: @escaping @MainActor (DesktopTakeoverReason, Double?) -> Void
    ) {
        classifier = DesktopTakeoverClassifier(mode: mode, initialPointer: initialPointer, atMs: clock())
        self.observer = observer
        self.clock = clock
        self.onTakeover = onTakeover
    }

    /// Starts listening and says where input comes from. Every action also checks the pointer and the keyboard
    /// before it posts, whatever this returns.
    @discardableResult
    func start() -> DesktopTakeoverSource {
        let started = observer.start { [weak self] input, atMs in self?.ingest(input, atMs: atMs) }
        let chosen = DesktopTakeoverSource.select(tapStarted: started)
        source = chosen
        isRunning = true
        return chosen
    }

    func stop() {
        observer.stop()
        isRunning = false
        source = nil
    }

    func ingest(_ input: DesktopObservedInput, atMs: Double? = nil) {
        if let atMs, let floor = ignoreEventsBeforeMs, atMs < floor { return }
        guard isRunning, let reason = classifier.observe(input, atMs: atMs ?? clock()) else { return }
        // One report per arming: the executor re-arms for the next run.
        stop()
        onTakeover(reason, atMs)
    }
}

/// No tap at all: what the real host hands out under tests. Both `start`s say so, and the callers fall back.
@MainActor
final class InertInputTap: DesktopInputObserver, DesktopEscapeInterceptor {
    func start(_ handler: @escaping @MainActor (DesktopObservedInput, Double?) -> Void) -> Bool { false }
    func start(state: DesktopEscapeState, killFlag: DesktopKillFlag, onEscape: @escaping @MainActor (DesktopEscapeReport) -> Void) -> Bool { false }
    func stop() {}
}

// MARK: - Real taps

/// Listen-only tap for mouse moves, button presses and key-downs. Runs on the main run loop, so the callback is
/// already on the main thread. It never asks for a permission: the tap is only tried when Input Monitoring or
/// Accessibility is already granted (`DesktopTakeoverSource.canTryTap`).
@MainActor
final class SystemInputObserver: DesktopInputObserver {
    private var tap: CFMachPort?
    private var lifecycle: DesktopTapLifecycle?
    private var handler: (@MainActor (DesktopObservedInput, Double?) -> Void)?
    private let listenEventAccess: () -> Bool
    private let accessibilityTrusted: () -> Bool

    init(
        listenEventAccess: @escaping () -> Bool = { CGPreflightListenEventAccess() },
        accessibilityTrusted: @escaping () -> Bool = { AXIsProcessTrusted() }
    ) {
        self.listenEventAccess = listenEventAccess
        self.accessibilityTrusted = accessibilityTrusted
    }

    nonisolated static let observedTypes: [CGEventType] = [
        .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged,
        .leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown, .scrollWheel,
    ]

    /// `handler` gets each input with the event's own time on the uptime clock in ms, when the source knows it
    /// (the tap does; a poll does not and passes `nil`).
    func start(_ handler: @escaping @MainActor (DesktopObservedInput, Double?) -> Void) -> Bool {
        stop()
        guard DesktopTakeoverSource.canTryTap(listenEventAccess: listenEventAccess(), accessibilityTrusted: accessibilityTrusted()) else {
            return false
        }
        let mask = Self.observedTypes.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << $1.rawValue) }
        let callback: CGEventTapCallBack = { _, type, event, refcon in
            guard let refcon else { return Unmanaged.passUnretained(event) }
            let observer = Unmanaged<SystemInputObserver>.fromOpaque(refcon).takeUnretainedValue()
            MainActor.assumeIsolated { observer.receive(type: type, event: event) }
            return Unmanaged.passUnretained(event)
        }
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly,
            eventsOfInterest: mask, callback: callback, userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return false }
        guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0),
              let runLoop = CFRunLoopGetMain() else {
            CFMachPortInvalidate(tap)
            return false
        }
        CFRunLoopAddSource(runLoop, source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        let parts = DesktopTapParts(tap: tap, source: source, runLoop: runLoop)
        lifecycle = DesktopTapLifecycle(
            teardown: { parts.tearDown() },
            schedule: { block in
                CFRunLoopPerformBlock(parts.runLoop, CFRunLoopMode.commonModes.rawValue, block)
                CFRunLoopWakeUp(parts.runLoop)
            }
        )
        self.tap = tap
        self.handler = handler
        return true
    }

    /// Stops reporting at once and invalidates the port one run-loop turn later: `stop` runs inside this very
    /// tap's callback when the first takeover is reported, and a port must not be torn down from its own callback.
    func stop() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        lifecycle?.invalidateDeferred()
        lifecycle = nil
        tap = nil
        handler = nil
    }

    private func receive(type: CGEventType, event: CGEvent) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return
        }
        let aimedAtZeus = type == .keyDown ? Self.keyIsAimedAtAZeusPanel() : false
        guard let input = Self.observedInput(type: type, event: event, keyAimedAtZeusPanel: aimedAtZeus) else { return }
        let atMs = DesktopEventClock.resolve(
            timestamp: event.timestamp, timebase: .current, nowMs: ProcessInfo.processInfo.systemUptime * 1000.0
        )
        handler?(input, atMs)
    }

    /// The pure part of the tap callback: a CGEvent in, the value the classifier reads out. Nothing here posts
    /// or touches the system, so a test builds a CGEvent and checks the result.
    nonisolated static func observedInput(type: CGEventType, event: CGEvent, keyAimedAtZeusPanel: Bool) -> DesktopObservedInput? {
        let userData = event.getIntegerValueField(.eventSourceUserData)
        let location = DesktopPoint(x: Double(event.location.x), y: Double(event.location.y))
        switch type {
        case .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged:
            return .mouseMoved(to: location, userData: userData)
        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            return .mouseButton(at: location, userData: userData)
        case .keyDown:
            return .key(
                code: Int(event.getIntegerValueField(.keyboardEventKeycode)),
                aimedAtZeusPanel: keyAimedAtZeusPanel,
                userData: userData
            )
        case .scrollWheel:
            // A finger resting on the trackpad, or a gesture ending, sends a scroll that moves nothing.
            let moved = [CGEventField.scrollWheelEventDeltaAxis1, .scrollWheelEventDeltaAxis2,
                         .scrollWheelEventPointDeltaAxis1, .scrollWheelEventPointDeltaAxis2]
                .contains { event.getIntegerValueField($0) != 0 }
            guard moved else { return nil }
            return .scroll(userData: userData, isMomentum: event.getIntegerValueField(.scrollWheelEventMomentumPhase) != 0)
        default:
            return nil
        }
    }

    /// A key goes to a Zeus panel when Zeus is the active app and one of its windows is key (the Copilot bar,
    /// a review card, Settings). Typing there is the person using Zeus, not taking the Mac back from it.
    static func keyIsAimedAtAZeusPanel() -> Bool {
        NSApp?.isActive == true && NSApp.keyWindow != nil
    }
}
