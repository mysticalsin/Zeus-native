import ApplicationServices
import Carbon.HIToolbox
import CoreGraphics
import Foundation
import ZeusCore

/// The pieces of one event tap that teardown needs. CoreFoundation objects are not `Sendable`, but a port,
/// a source and a run loop may be used from any thread, so the box says so once.
final class DesktopTapParts: @unchecked Sendable {
    let tap: CFMachPort
    let source: CFRunLoopSource
    let runLoop: CFRunLoop
    let stopsRunLoop: Bool

    init(tap: CFMachPort, source: CFRunLoopSource, runLoop: CFRunLoop, stopsRunLoop: Bool = false) {
        self.tap = tap
        self.source = source
        self.runLoop = runLoop
        self.stopsRunLoop = stopsRunLoop
    }

    /// Disables the tap, invalidates the port (the step the old code never took) and removes the source.
    func tearDown() {
        CGEvent.tapEnable(tap: tap, enable: false)
        CFMachPortInvalidate(tap)
        CFRunLoopRemoveSource(runLoop, source, .commonModes)
        if stopsRunLoop { CFRunLoopStop(runLoop) }
    }
}

/// Owns the teardown of one tap, once. `stop()` can run inside the tap's own callback, so the real teardown is
/// deferred to the next turn of the tap's run loop (`invalidateDeferred`), and a tap that is dropped without
/// being stopped is invalidated here in `deinit`: the callback holds an unretained pointer to its owner, and a
/// live port after the owner is gone would call into freed memory.
final class DesktopTapLifecycle: @unchecked Sendable {
    private let lock = NSLock()
    private var teardown: (@Sendable () -> Void)?
    private var deferredScheduled = false
    private let schedule: @Sendable (@escaping @Sendable () -> Void) -> Void

    init(
        teardown: @escaping @Sendable () -> Void,
        schedule: @escaping @Sendable (@escaping @Sendable () -> Void) -> Void
    ) {
        self.teardown = teardown
        self.schedule = schedule
    }

    deinit { invalidateNow() }

    var isInvalidated: Bool { lock.withLock { teardown == nil } }

    /// Runs the teardown now, once. Later calls do nothing.
    func invalidateNow() {
        let pending = lock.withLock { () -> (@Sendable () -> Void)? in
            defer { teardown = nil }
            return teardown
        }
        pending?()
    }

    /// Runs the teardown on the next turn of the tap's run loop, once however often this is called.
    func invalidateDeferred() {
        let shouldSchedule = lock.withLock { () -> Bool in
            guard teardown != nil, !deferredScheduled else { return false }
            deferredScheduled = true
            return true
        }
        guard shouldSchedule else { return }
        schedule { [self] in invalidateNow() }
    }
}

/// What the Escape tap decided for one key press: consume it or pass it on, and what to tell the main actor.
struct DesktopEscapeTapDecision: Equatable, Sendable {
    let consume: Bool
    let report: DesktopEscapeReport?

    static let pass = DesktopEscapeTapDecision(consume: false, report: nil)
}

/// The Escape tap's decisions as pure functions of an event and thread-safe state. They run on the tap's own
/// thread, so they take no main-actor state and no lock that the main actor can hold for long.
enum DesktopEscapeTapLogic {
    /// One press against the state. A stop sets the kill flag right here, so it bites with no thread hop, and
    /// the acknowledgement time is read after it. Anything not Zeus's (`.passThrough`) is not consumed.
    static func resolve(
        state: DesktopEscapeState,
        killFlag: DesktopKillFlag,
        atMs eventMs: Double,
        ackClock: () -> Double
    ) -> DesktopEscapeTapDecision {
        let outcome = state.press(atMs: eventMs)
        guard outcome.consumed else { return .pass }
        var acknowledgedAtMs: Double?
        if outcome == .stop {
            killFlag.trip()
            acknowledgedAtMs = ackClock()
        }
        return DesktopEscapeTapDecision(
            consume: true,
            report: DesktopEscapeReport(outcome: outcome, eventMs: eventMs, acknowledgedAtMs: acknowledgedAtMs)
        )
    }

    /// The whole tap callback for one CGEvent. Only a plain Escape key-down that Zeus did not post is looked
    /// at, and only `resolve` can consume it (a run is active, or a review card is open). A key repeat of a
    /// consumed Escape is consumed too, so it does not leak to the app, and is not another press.
    static func decide(
        type: CGEventType,
        event: CGEvent,
        state: DesktopEscapeState,
        killFlag: DesktopKillFlag,
        lastPressWasConsumed: inout Bool,
        atMs: Double,
        ackClock: () -> Double
    ) -> DesktopEscapeTapDecision {
        guard type == .keyDown,
              event.getIntegerValueField(.keyboardEventKeycode) == Int64(kVK_Escape),
              event.flags.intersection([.maskCommand, .maskShift, .maskControl, .maskAlternate]).isEmpty,
              !DriveInputAttribution.isOwnEvent(userData: event.getIntegerValueField(.eventSourceUserData)) else { return .pass }
        if event.getIntegerValueField(.keyboardEventAutorepeat) != 0 {
            return DesktopEscapeTapDecision(consume: lastPressWasConsumed, report: nil)
        }
        let decision = resolve(state: state, killFlag: killFlag, atMs: atMs, ackClock: ackClock)
        lastPressWasConsumed = decision.consume
        return decision
    }

    /// The event's own time on the uptime clock, in ms, when it is believable; otherwise `nowMs`. The event
    /// timestamp is nanoseconds since boot. A value that is in the future or far in the past (a different unit
    /// or clock) is not trusted, so a stop is never timed as if it had come before the key was pressed.
    static func eventTimeMs(timestampNs: UInt64, nowMs: Double) -> Double {
        let candidate = Double(timestampNs) / 1_000_000.0
        guard timestampNs > 0, candidate <= nowMs, nowMs - candidate < 2_000 else { return nowMs }
        return candidate
    }
}

/// What the tap callback reads. Its fields are touched only from the tap's own thread (`lastPressWasConsumed`,
/// `tap`) or are themselves thread-safe, which is why it can be `@unchecked Sendable`.
private final class EscapeTapContext: @unchecked Sendable {
    let state: DesktopEscapeState
    let killFlag: DesktopKillFlag
    let report: @Sendable (DesktopEscapeReport) -> Void
    var tap: CFMachPort?
    var lastPressWasConsumed = false

    init(state: DesktopEscapeState, killFlag: DesktopKillFlag, report: @escaping @Sendable (DesktopEscapeReport) -> Void) {
        self.state = state
        self.killFlag = killFlag
        self.report = report
    }

    func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return Unmanaged.passUnretained(event)
        }
        let uptimeMs = { ProcessInfo.processInfo.systemUptime * 1000.0 }
        let atMs = DesktopEscapeTapLogic.eventTimeMs(timestampNs: event.timestamp, nowMs: uptimeMs())
        let decision = DesktopEscapeTapLogic.decide(
            type: type, event: event, state: state, killFlag: killFlag,
            lastPressWasConsumed: &lastPressWasConsumed, atMs: atMs, ackClock: uptimeMs
        )
        if let report = decision.report { self.report(report) }
        return decision.consume ? nil : Unmanaged.passUnretained(event)
    }
}

/// What the worker thread hands back to `start`: the parts of the tap, or nothing when it could not be made.
private final class EscapeTapStartResult: @unchecked Sendable {
    private let lock = NSLock()
    private var storedParts: DesktopTapParts?
    var parts: DesktopTapParts? { lock.withLock { storedParts } }
    func set(_ parts: DesktopTapParts?) { lock.withLock { storedParts = parts } }
}

/// Active tap on Escape. It runs on its own thread with its own run loop, so a main actor that is busy or
/// stalled cannot delay a single key press on the Mac. Consume-or-pass comes from `DesktopEscapeState` and the
/// kill flag, which are thread-safe; the main actor is only told afterwards, for the UI. Without Accessibility
/// the tap cannot be created and the bar's local monitor stays the fallback. Ignores Escape that Zeus posted.
@MainActor
final class SystemEscapeInterceptor: DesktopEscapeInterceptor {
    private var lifecycle: DesktopTapLifecycle?
    private var parts: DesktopTapParts?

    func start(state: DesktopEscapeState, killFlag: DesktopKillFlag, onEscape: @escaping @MainActor (DesktopEscapeReport) -> Void) -> Bool {
        stop()
        guard AXIsProcessTrusted() else { return false }
        let hop: @Sendable (DesktopEscapeReport) -> Void = { report in
            DispatchQueue.main.async { MainActor.assumeIsolated { onEscape(report) } }
        }
        let context = EscapeTapContext(state: state, killFlag: killFlag, report: hop)
        let result = EscapeTapStartResult()
        let ready = DispatchSemaphore(value: 0)
        let thread = Thread {
            let mask = CGEventMask(1) << CGEventType.keyDown.rawValue
            let callback: CGEventTapCallBack = { _, type, event, refcon in
                guard let refcon else { return Unmanaged.passUnretained(event) }
                return Unmanaged<EscapeTapContext>.fromOpaque(refcon).takeUnretainedValue().handle(type: type, event: event)
            }
            // `context` is held by this closure until the run loop returns, so the unretained pointer in the
            // callback is valid for as long as the tap can fire.
            guard let tap = CGEvent.tapCreate(
                tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                eventsOfInterest: mask, callback: callback, userInfo: Unmanaged.passUnretained(context).toOpaque()
            ) else {
                ready.signal()
                return
            }
            context.tap = tap
            let runLoop = CFRunLoopGetCurrent()!
            let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)!
            CFRunLoopAddSource(runLoop, source, .commonModes)
            CGEvent.tapEnable(tap: tap, enable: true)
            result.set(DesktopTapParts(tap: tap, source: source, runLoop: runLoop, stopsRunLoop: true))
            ready.signal()
            CFRunLoopRun()
            withExtendedLifetime(context) {}
        }
        thread.name = "ai.zeus.desktop-escape-tap"
        thread.qualityOfService = .userInteractive
        thread.start()
        guard ready.wait(timeout: .now() + 2) == .success, let parts = result.parts else { return false }
        self.parts = parts
        lifecycle = DesktopTapLifecycle(
            teardown: { parts.tearDown() },
            schedule: { block in
                CFRunLoopPerformBlock(parts.runLoop, CFRunLoopMode.commonModes.rawValue, block)
                CFRunLoopWakeUp(parts.runLoop)
            }
        )
        return true
    }

    /// Stops consuming at once and tears the port down one turn of the tap's run loop later.
    func stop() {
        if let parts { CGEvent.tapEnable(tap: parts.tap, enable: false) }
        lifecycle?.invalidateDeferred()
        lifecycle = nil
        parts = nil
    }
}
