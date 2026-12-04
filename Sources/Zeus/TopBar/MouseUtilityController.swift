import AppKit
import CoreGraphics
import Darwin
import Foundation
import os
import ZeusCore

/// Opt-in external mouse wheel reverse, smooth scroll, linear acceleration, side buttons (Back/Forward),
/// and double-click debounce.
///
/// Runs its `CGEventTap` on a dedicated high-priority thread (never the main run loop) so UI frames never
/// stall. Linear pointer acceleration uses the native macOS IOHID mouse acceleration curve (leaving trackpad
/// acceleration untouched) and restores the previous value when turned off. Every switch launches off.
@MainActor
final class MouseUtilityController {
    static let shared = MouseUtilityController()

    private static let accessibilityKey = "utilities.mouse"

    private let state = MouseTapState()
    private var runner: MouseTapRunner?
    private var linearApplied = false
    private var savedMouseAcceleration: Double?

    func sync() {
        guard !TopBarStyle.isSnapshot, !StartupPolicy.current.isQA else {
            stop()
            return
        }
        let store = SettingsStore.shared
        let config = MouseUtilityTransform.Config(
            reverseWheel: store.bool(MouseUtilityTransform.reverseWheelSettingID),
            smoothScroll: store.bool(MouseUtilityTransform.smoothScrollSettingID),
            linearAcceleration: store.bool(MouseUtilityTransform.linearAccelSettingID),
            sideButtons: store.bool(MouseUtilityTransform.sideButtonsSettingID),
            debounceMilliseconds: store.bool(MouseUtilityTransform.debounceSettingID) ? 45 : 0
        )
        state.update(config, reduceMotion: Motion.reduced)
        syncLinearAcceleration(enabled: config.linearAcceleration)

        let needsTap = config.reverseWheel || config.smoothScroll || config.sideButtons || config.debounceMilliseconds > 0
        guard needsTap else {
            stopTap()
            AccessibilityGate.cancelWaiting(key: Self.accessibilityKey)
            return
        }
        guard AccessibilityGate.trusted else {
            stopTap()
            AccessibilityGate.whenTrusted(key: Self.accessibilityKey) { [weak self] in
                self?.sync()
            }
            return
        }
        if runner == nil {
            let created = MouseTapRunner(state: state)
            runner = created
            created.start()
        }
    }

    func stop() {
        stopTap()
        AccessibilityGate.cancelWaiting(key: Self.accessibilityKey)
        syncLinearAcceleration(enabled: false)
    }

    private func stopTap() {
        runner?.stop()
        runner = nil
    }

    private func syncLinearAcceleration(enabled: Bool) {
        if enabled {
            guard !linearApplied else { return }
            if let previous = MouseAccelerationBridge.readMouseAcceleration() {
                savedMouseAcceleration = previous
            }
            if MouseAccelerationBridge.writeMouseAcceleration(-1.0) {
                linearApplied = true
            }
        } else if linearApplied {
            linearApplied = false
            let restore = savedMouseAcceleration ?? 0.6875
            savedMouseAcceleration = nil
            _ = MouseAccelerationBridge.writeMouseAcceleration(restore)
        }
    }
}

/// Dynamic IOKit HID bridge for external-mouse-only acceleration (`HIDMouseAcceleration`),
/// keeping trackpad acceleration (`HIDTrackpadAcceleration`) completely untouched.
private enum MouseAccelerationBridge {
    private typealias OpenFn = @convention(c) () -> UInt32
    private typealias CloseFn = @convention(c) (UInt32) -> Void
    private typealias GetAccelFn = @convention(c) (UInt32, CFString, UnsafeMutablePointer<Double>) -> Int32
    private typealias SetAccelFn = @convention(c) (UInt32, CFString, Double) -> Int32

    private static let key = "HIDMouseAcceleration"

    private struct Symbols: Sendable {
        let open: OpenFn
        let close: CloseFn
        let get: GetAccelFn
        let set: SetAccelFn
    }

    private static let symbols: Symbols? = {
        guard let handle = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY),
              let openSym = dlsym(handle, "NXOpenEventStatus"),
              let closeSym = dlsym(handle, "NXCloseEventStatus"),
              let getSym = dlsym(handle, "IOHIDGetAccelerationWithKey"),
              let setSym = dlsym(handle, "IOHIDSetAccelerationWithKey") else { return nil }
        return Symbols(
            open: unsafeBitCast(openSym, to: OpenFn.self),
            close: unsafeBitCast(closeSym, to: CloseFn.self),
            get: unsafeBitCast(getSym, to: GetAccelFn.self),
            set: unsafeBitCast(setSym, to: SetAccelFn.self)
        )
    }()

    nonisolated static func readMouseAcceleration() -> Double? {
        guard let symbols else { return nil }
        let service = symbols.open()
        guard service != 0 else { return nil }
        defer { symbols.close(service) }
        var current: Double = 0
        guard symbols.get(service, key as CFString, &current) == 0 else { return nil }
        return current
    }

    nonisolated static func writeMouseAcceleration(_ value: Double) -> Bool {
        guard let symbols else { return false }
        let service = symbols.open()
        guard service != 0 else { return false }
        defer { symbols.close(service) }
        return symbols.set(service, key as CFString, value) == 0
    }
}

/// Lock-protected configuration, smooth-scroll animator, and bounce state shared with the dedicated tap thread.
private final class MouseTapState: @unchecked Sendable {
    private let lock = OSAllocatedUnfairLock(initialState: Storage())

    struct Storage {
        var config = MouseUtilityTransform.Config()
        var reduceMotion = false
        var lastClickTime: TimeInterval?
        var suppressNextLeftMouseUp = false
        var suppressedSideButtons: Set<Int> = []
        var smoothScroll = MouseUtilityTransform.SmoothScrollAnimator()
    }

    func update(_ config: MouseUtilityTransform.Config, reduceMotion: Bool) {
        lock.withLock {
            $0.config = config
            $0.reduceMotion = reduceMotion
            if !config.smoothScroll || reduceMotion { $0.smoothScroll.reset() }
        }
    }

    func snapshot() -> (config: MouseUtilityTransform.Config, reduceMotion: Bool) {
        lock.withLock { ($0.config, $0.reduceMotion) }
    }

    func enqueueSmoothImpulse(pixels: Double) -> (immediate: Double?, needsTimer: Bool) {
        lock.withLock { storage in
            if let immediate = storage.smoothScroll.addImpulse(pixels: pixels, reduceMotion: storage.reduceMotion) {
                return (immediate, false)
            }
            return (nil, storage.smoothScroll.isActive)
        }
    }

    var isSmoothScrollActive: Bool {
        lock.withLock { $0.smoothScroll.isActive }
    }

    func stepSmoothScroll(dt: Double) -> (delta: Double, stillActive: Bool) {
        lock.withLock { storage in
            let delta = storage.smoothScroll.step(dt: dt)
            return (delta, storage.smoothScroll.isActive)
        }
    }

    func markSuppressedSideButton(_ button: Int) {
        lock.withLock { _ = $0.suppressedSideButtons.insert(button) }
    }

    func consumeSuppressedSideButton(_ button: Int) -> Bool {
        lock.withLock { $0.suppressedSideButtons.remove(button) != nil }
    }

    func shouldDebounce(now: TimeInterval, windowMs: Double) -> Bool {
        lock.withLock { storage in
            let bounce = MouseUtilityTransform.shouldDebounceClick(
                previousTimestamp: storage.lastClickTime,
                nowTimestamp: now,
                debounceMilliseconds: windowMs
            )
            if bounce {
                storage.suppressNextLeftMouseUp = true
            } else {
                storage.lastClickTime = now
                storage.suppressNextLeftMouseUp = false
            }
            return bounce
        }
    }

    func consumeSuppressedMouseUp() -> Bool {
        lock.withLock { storage in
            guard storage.suppressNextLeftMouseUp else { return false }
            storage.suppressNextLeftMouseUp = false
            return true
        }
    }
}

/// Dedicated background run-loop thread owning the mouse `CGEventTap` and 120 Hz smooth-scroll emitter.
private final class MouseTapRunner: @unchecked Sendable {
    private static let syntheticEventMarker: Int64 = 0x5A45_5553 // "ZEUS"

    let state: MouseTapState
    private let lock = NSLock()
    private let smoothQueue = DispatchQueue(label: "app.zeus.mouseSmoothScroll", qos: .userInteractive)
    private var smoothTimer: DispatchSourceTimer?
    private var thread: Thread?
    private var runLoop: CFRunLoop?
    private var tap: CFMachPort?
    private var stopped = false

    init(state: MouseTapState) {
        self.state = state
    }

    func start() {
        let worker = Thread {
            self.run()
        }
        worker.name = "app.zeus.mouseTap"
        worker.qualityOfService = .userInteractive
        lock.withLock { thread = worker }
        worker.start()
    }

    func stop() {
        let (existingTap, existingLoop, existingThread, existingTimer): (CFMachPort?, CFRunLoop?, Thread?, DispatchSourceTimer?) = lock.withLock {
            stopped = true
            let t = tap; tap = nil
            let l = runLoop; runLoop = nil
            let th = thread; thread = nil
            let sm = smoothTimer; smoothTimer = nil
            return (t, l, th, sm)
        }
        existingTimer?.cancel()
        if let existingTap {
            CGEvent.tapEnable(tap: existingTap, enable: false)
        }
        if let existingLoop {
            CFRunLoopPerformBlock(existingLoop, CFRunLoopMode.commonModes.rawValue) {
                CFRunLoopStop(CFRunLoopGetCurrent())
            }
            CFRunLoopWakeUp(existingLoop)
        }
        existingThread?.cancel()
    }

    fileprivate func reenableTapIfActive() {
        let currentTap: CFMachPort? = lock.withLock { stopped ? nil : tap }
        if let currentTap {
            CGEvent.tapEnable(tap: currentTap, enable: true)
        }
    }

    fileprivate func ensureSmoothScrollTimerRunning() {
        lock.lock()
        guard !stopped, smoothTimer == nil else {
            lock.unlock()
            return
        }
        let timer = DispatchSource.makeTimerSource(queue: smoothQueue)
        timer.schedule(deadline: .now(), repeating: .microseconds(8_333)) // ~120 Hz
        timer.setEventHandler { [weak self] in
            self?.emitSmoothScrollTick()
        }
        smoothTimer = timer
        lock.unlock()
        timer.resume()
    }

    private func emitSmoothScrollTick() {
        let (delta, stillActive) = state.stepSmoothScroll(dt: 1.0 / 120.0)
        if abs(delta) >= 0.1 {
            Self.postSmoothPixelScroll(pixels: delta)
        }
        if !stillActive {
            let timerToCancel: DispatchSourceTimer? = lock.withLock {
                // Re-check under lock so a wheel impulse enqueued concurrently is never stranded.
                guard !state.isSmoothScrollActive else { return nil }
                let t = smoothTimer
                smoothTimer = nil
                return t
            }
            timerToCancel?.cancel()
        }
    }

    private func run() {
        let mask: CGEventMask =
            (1 << CGEventType.scrollWheel.rawValue) |
            (1 << CGEventType.otherMouseDown.rawValue) |
            (1 << CGEventType.otherMouseUp.rawValue) |
            (1 << CGEventType.leftMouseDown.rawValue) |
            (1 << CGEventType.leftMouseUp.rawValue)
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        guard let createdTap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: Self.callback,
            userInfo: refcon
        ) else { return }

        let loop = CFRunLoopGetCurrent()
        let alreadyStopped: Bool = lock.withLock {
            if stopped { return true }
            tap = createdTap
            runLoop = loop
            return false
        }
        guard !alreadyStopped else { return }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, createdTap, 0)
        CFRunLoopAddSource(loop, source, .commonModes)
        CGEvent.tapEnable(tap: createdTap, enable: true)
        CFRunLoopRun()
        CGEvent.tapEnable(tap: createdTap, enable: false)
        if let source { CFRunLoopRemoveSource(loop, source, .commonModes) }
        lock.withLock {
            tap = nil
            runLoop = nil
        }
    }

    private static let callback: CGEventTapCallBack = { _, type, event, refcon in
        guard let refcon else { return Unmanaged.passUnretained(event) }
        if event.getIntegerValueField(.eventSourceUserData) == MouseTapRunner.syntheticEventMarker {
            return Unmanaged.passUnretained(event)
        }
        let runner = Unmanaged<MouseTapRunner>.fromOpaque(refcon).takeUnretainedValue()
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            runner.reenableTapIfActive()
            return Unmanaged.passUnretained(event)
        }
        let state = runner.state
        let (config, reduceMotion) = state.snapshot()
        guard config.anyActive else { return Unmanaged.passUnretained(event) }

        switch type {
        case .scrollWheel:
            let continuous = event.getIntegerValueField(.scrollWheelEventIsContinuous) != 0
            if !continuous && (config.reverseWheel || config.smoothScroll) {
                let rawPoint = event.getDoubleValueField(.scrollWheelEventPointDeltaAxis1)
                let rawFixed = event.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1)
                let rawLines = event.getIntegerValueField(.scrollWheelEventDeltaAxis1)
                if config.smoothScroll && !reduceMotion {
                    let basePixels = abs(rawPoint) > 0.01 ? rawPoint : Double(rawLines) * MouseUtilityTransform.SmoothScrollAnimator.pixelsPerNotch
                    let directed = MouseUtilityTransform.scrollDelta(rawDeltaY: basePixels, isContinuous: false, config: config)
                    let (immediate, needsTimer) = state.enqueueSmoothImpulse(pixels: directed)
                    if let immediate {
                        MouseTapRunner.postSmoothPixelScroll(pixels: immediate)
                    } else if needsTimer {
                        runner.ensureSmoothScrollTimerRunning()
                    }
                    return nil
                }
                let adjustedPoint = MouseUtilityTransform.scrollDelta(rawDeltaY: rawPoint, isContinuous: false, config: config)
                let adjustedFixed = MouseUtilityTransform.scrollDelta(rawDeltaY: rawFixed, isContinuous: false, config: config)
                // Write integer line delta FIRST: CoreGraphics recalculates point/fixed deltas when DeltaAxis1 changes.
                if config.reverseWheel {
                    event.setIntegerValueField(.scrollWheelEventDeltaAxis1, value: -rawLines)
                }
                event.setDoubleValueField(.scrollWheelEventPointDeltaAxis1, value: adjustedPoint)
                event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: adjustedFixed)
            }
            return Unmanaged.passUnretained(event)

        case .otherMouseDown:
            let button = Int(event.getIntegerValueField(.mouseEventButtonNumber))
            switch MouseUtilityTransform.sideButtonAction(buttonNumber: button, enabled: config.sideButtons) {
            case .back:
                state.markSuppressedSideButton(button)
                MouseTapRunner.postBracketShortcut(keyCode: 33) // Cmd+[
                return nil
            case .forward:
                state.markSuppressedSideButton(button)
                MouseTapRunner.postBracketShortcut(keyCode: 30) // Cmd+]
                return nil
            case .passThrough:
                return Unmanaged.passUnretained(event)
            }

        case .otherMouseUp:
            let button = Int(event.getIntegerValueField(.mouseEventButtonNumber))
            if state.consumeSuppressedSideButton(button) {
                return nil
            }
            return Unmanaged.passUnretained(event)

        case .leftMouseDown:
            if config.debounceMilliseconds > 0 {
                let now = ProcessInfo.processInfo.systemUptime
                if state.shouldDebounce(now: now, windowMs: config.debounceMilliseconds) {
                    return nil
                }
            }
            return Unmanaged.passUnretained(event)

        case .leftMouseUp:
            if state.consumeSuppressedMouseUp() {
                return nil
            }
            return Unmanaged.passUnretained(event)

        default:
            return Unmanaged.passUnretained(event)
        }
    }

    private static func postSmoothPixelScroll(pixels: Double) {
        let source = CGEventSource(stateID: .hidSystemState)
        guard let event = CGEvent(
            scrollWheelEvent2Source: source,
            units: .pixel,
            wheelCount: 1,
            wheel1: Int32(pixels.rounded()),
            wheel2: 0,
            wheel3: 0
        ) else { return }
        event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        event.setDoubleValueField(.scrollWheelEventPointDeltaAxis1, value: pixels)
        event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: pixels)
        event.setIntegerValueField(.eventSourceUserData, value: syntheticEventMarker)
        event.post(tap: .cghidEventTap)
    }

    private static func postBracketShortcut(keyCode: CGKeyCode) {
        let source = CGEventSource(stateID: .hidSystemState)
        guard let down = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false) else { return }
        down.flags = .maskCommand
        up.flags = .maskCommand
        down.setIntegerValueField(.eventSourceUserData, value: syntheticEventMarker)
        up.setIntegerValueField(.eventSourceUserData, value: syntheticEventMarker)
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    }
}
