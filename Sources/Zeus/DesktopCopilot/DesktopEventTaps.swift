import ApplicationServices
import Carbon.HIToolbox
import CoreGraphics
import Foundation
import os
import ZeusCore

/// The pieces of one event tap that teardown needs. CoreFoundation objects are not `Sendable`, but a port,
/// a source and a run loop may be used from any thread, so the box says so once.
final class DesktopTapParts: @unchecked Sendable {
    let tap: CFMachPort
    let source: CFRunLoopSource
    let runLoop: CFRunLoop
    let stopsRunLoop: Bool
    private let setEnabled: @Sendable (CFMachPort, Bool) -> Void

    init(
        tap: CFMachPort, source: CFRunLoopSource, runLoop: CFRunLoop, stopsRunLoop: Bool = false,
        setEnabled: @escaping @Sendable (CFMachPort, Bool) -> Void = { CGEvent.tapEnable(tap: $0, enable: $1) }
    ) {
        self.tap = tap
        self.source = source
        self.runLoop = runLoop
        self.stopsRunLoop = stopsRunLoop
        self.setEnabled = setEnabled
    }

    /// Disables the tap, invalidates the port (the step the old code never took) and removes the source.
    func tearDown() {
        setEnabled(tap, false)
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

/// Event timestamps on the uptime clock. A CGEvent's timestamp is mach absolute time (nanoseconds only where
/// the timebase is 1/1), and `ProcessInfo.systemUptime` runs on that same clock, so one conversion puts an
/// event and "now" side by side. Pure: the timebase and "now" come in as arguments.
enum DesktopEventClock {
    /// `mach_timebase_info`: ticks times `numer / denom` is nanoseconds.
    struct Timebase: Equatable, Sendable {
        let numer: UInt32
        let denom: UInt32

        static let current: Timebase = {
            var info = mach_timebase_info_data_t()
            mach_timebase_info(&info)
            return Timebase(numer: info.numer, denom: info.denom)
        }()
    }

    /// An event older than this, or one in the future, is not trusted.
    static let maxAgeMs = 2_000.0

    /// The event's time in uptime ms, or `nil` when it is not believable. The timestamp is read as mach ticks
    /// first and, failing that, as plain nanoseconds, so either unit gives the right answer and a value from
    /// some other clock gives none. A stop must never be timed as if it came before the key was pressed.
    static func convert(timestamp: UInt64, timebase: Timebase, nowMs: Double) -> Double? {
        guard timestamp > 0 else { return nil }
        var candidatesNs = [Double(timestamp)]
        if timebase.denom > 0 { candidatesNs.insert(Double(timestamp) * Double(timebase.numer) / Double(timebase.denom), at: 0) }
        for ns in candidatesNs {
            let ms = ns / 1_000_000.0
            if ms <= nowMs, nowMs - ms < maxAgeMs { return ms }
        }
        return nil
    }

    private static let fallbacks = OSAllocatedUnfairLock(initialState: 0)

    /// How many times `resolve` had to use "now" because the event time was not believable.
    static var fallbackCount: Int { fallbacks.withLock { $0 } }

    /// The event's uptime ms, or `nowMs` (counted in `fallbackCount`) when `convert` rejects it.
    static func resolve(timestamp: UInt64, timebase: Timebase, nowMs: Double) -> Double {
        if let ms = convert(timestamp: timestamp, timebase: timebase, nowMs: nowMs) { return ms }
        fallbacks.withLock { $0 += 1 }
        return nowMs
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
        let atMs = DesktopEventClock.resolve(timestamp: event.timestamp, timebase: .current, nowMs: uptimeMs())
        let decision = DesktopEscapeTapLogic.decide(
            type: type, event: event, state: state, killFlag: killFlag,
            lastPressWasConsumed: &lastPressWasConsumed, atMs: atMs, ackClock: uptimeMs
        )
        if let report = decision.report { self.report(report) }
        return decision.consume ? nil : Unmanaged.passUnretained(event)
    }
}

/// What the worker thread hands back to `start`, and what `start` tells the thread when it gave up waiting.
/// `publish` and `cancel` are one atomic choice: a tap is either handed to its owner or told to go away, never
/// both and never neither.
private final class EscapeTapStartResult: @unchecked Sendable {
    private let lock = NSLock()
    private var storedParts: DesktopTapParts?
    private var cancelled = false
    var parts: DesktopTapParts? { lock.withLock { storedParts } }
    var isCancelled: Bool { lock.withLock { cancelled } }

    /// The thread's tap is ready. False when `start` already gave up, so the thread must tear it down itself.
    func publish(_ parts: DesktopTapParts) -> Bool {
        lock.withLock {
            guard !cancelled else { return false }
            storedParts = parts
            return true
        }
    }

    /// `start` gives up. Returns the tap if the thread had just published it, for the caller to tear down.
    func cancel() -> DesktopTapParts? {
        lock.withLock {
            cancelled = true
            defer { storedParts = nil }
            return storedParts
        }
    }
}

/// The system calls the Escape tap makes, so a test can slow or fake them. The real one is `.system`.
struct DesktopEscapeTapEnvironment: Sendable {
    var isTrusted: @Sendable () -> Bool
    var createTap: @Sendable (CGEventMask, CGEventTapCallBack, UnsafeMutableRawPointer) -> CFMachPort?
    var setEnabled: @Sendable (CFMachPort, Bool) -> Void

    static let system = DesktopEscapeTapEnvironment(
        isTrusted: { AXIsProcessTrusted() },
        createTap: { mask, callback, userInfo in
            CGEvent.tapCreate(
                tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                eventsOfInterest: mask, callback: callback, userInfo: userInfo
            )
        },
        setEnabled: { CGEvent.tapEnable(tap: $0, enable: $1) }
    )
}

/// Active tap on Escape. It runs on its own thread with its own run loop, so a main actor that is busy or
/// stalled cannot delay a single key press on the Mac. Consume-or-pass comes from `DesktopEscapeState` and the
/// kill flag, which are thread-safe; the main actor is only told afterwards, for the UI. Without Accessibility
/// the tap cannot be created and the bar's local monitor stays the fallback. Ignores Escape that Zeus posted.
@MainActor
final class SystemEscapeInterceptor: DesktopEscapeInterceptor {
    private var lifecycle: DesktopTapLifecycle?
    private var parts: DesktopTapParts?
    private let environment: DesktopEscapeTapEnvironment
    private let startTimeout: TimeInterval

    init(environment: DesktopEscapeTapEnvironment = .system, startTimeout: TimeInterval = 2) {
        self.environment = environment
        self.startTimeout = startTimeout
    }

    func start(state: DesktopEscapeState, killFlag: DesktopKillFlag, onEscape: @escaping @MainActor (DesktopEscapeReport) -> Void) -> Bool {
        stop()
        guard environment.isTrusted() else { return false }
        let hop: @Sendable (DesktopEscapeReport) -> Void = { report in
            DispatchQueue.main.async { MainActor.assumeIsolated { onEscape(report) } }
        }
        let context = EscapeTapContext(state: state, killFlag: killFlag, report: hop)
        let result = EscapeTapStartResult()
        let ready = DispatchSemaphore(value: 0)
        let environment = environment
        let thread = Thread {
            let mask = CGEventMask(1) << CGEventType.keyDown.rawValue
            let callback: CGEventTapCallBack = { _, type, event, refcon in
                guard let refcon else { return Unmanaged.passUnretained(event) }
                return Unmanaged<EscapeTapContext>.fromOpaque(refcon).takeUnretainedValue().handle(type: type, event: event)
            }
            // `context` is held by this closure until the run loop returns, so the unretained pointer in the
            // callback is valid for as long as the tap can fire.
            guard let tap = environment.createTap(mask, callback, Unmanaged.passUnretained(context).toOpaque()) else {
                ready.signal()
                return
            }
            // `start` may have given up while the system was making the tap. Nobody owns it then.
            if result.isCancelled {
                environment.setEnabled(tap, false)
                CFMachPortInvalidate(tap)
                return
            }
            context.tap = tap
            let runLoop = CFRunLoopGetCurrent()!
            let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)!
            CFRunLoopAddSource(runLoop, source, .commonModes)
            environment.setEnabled(tap, true)
            let tapParts = DesktopTapParts(tap: tap, source: source, runLoop: runLoop, stopsRunLoop: true, setEnabled: environment.setEnabled)
            guard result.publish(tapParts) else {
                // Gave up between the check above and now.
                tapParts.tearDown()
                return
            }
            ready.signal()
            CFRunLoopRun()
            withExtendedLifetime(context) {}
        }
        thread.name = "ai.zeus.desktop-escape-tap"
        thread.qualityOfService = .userInteractive
        thread.start()
        guard ready.wait(timeout: .now() + startTimeout) == .success, let parts = result.parts else {
            // Timed out (or the tap could not be made). A tap the thread publishes after this point is told to
            // tear itself down; one it published a moment ago is torn down here.
            result.cancel()?.tearDown()
            return false
        }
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
        if let parts { environment.setEnabled(parts.tap, false) }
        lifecycle?.invalidateDeferred()
        lifecycle = nil
        parts = nil
    }
}
