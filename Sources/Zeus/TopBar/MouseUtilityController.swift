import AppKit
import CoreGraphics
import Darwin
import Foundation
import os
import ZeusCore

/// Opt-in external mouse enhancements backed by the Rust `zeus-utils` DSP engine:
/// - Independent vertical & horizontal scroll direction inversion (trackpad untouched)
/// - 2D smooth scrolling with adjustable speed & response (120 Hz, Reduce Motion safe)
/// - Linear scrolling (constant lines per notch ignoring macOS wheel acceleration)
/// - Sideways scroll while holding a chosen modifier key (with modifier stripped to avoid double-swap)
/// - Linear pointer acceleration (IOKit `HIDMouseAcceleration`, persisted across crashes & restored on off)
/// - Side buttons (Back/Forward) + customizable extra button shortcuts + button-drag gestures
/// - Three-finger trackpad press -> middle click (`MultitouchSupport` via `dlopen`, swipe-filtered)
/// - Multi-button click debounce filter (Left, Right, Middle, Extra, configurable ms)
/// - Per-app exclusion list ("Apps to leave alone")
///
/// Every switch launches off. All `CGEventTap` work runs on a dedicated high-priority background thread.
@MainActor
final class MouseUtilityController {
    static let shared = MouseUtilityController()

    private static let accessibilityKey = "utilities.mouse"
    private static let savedAccelDefaultsKey = "zeus.mouse.savedHIDAcceleration"

    var onOpenCommandBar: (@MainActor @Sendable () -> Void)?

    private let state = MouseTapState()
    private var runner: MouseTapRunner?
    private var threeFingerBridge: ThreeFingerMiddleClickBridge?
    private var activationObserver: NSObjectProtocol?
    private var linearApplied = false

    func sync() {
        guard !TopBarStyle.isSnapshot, !StartupPolicy.current.isQA else {
            stop()
            return
        }
        let store = SettingsStore.shared
        let config = MouseUtilityTransform.Config(
            reverseWheel: store.bool(MouseUtilityTransform.reverseWheelSettingID),
            reverseHorizontal: store.bool(MouseUtilityTransform.reverseHorizontalSettingID),
            smoothScroll: store.bool(MouseUtilityTransform.smoothScrollSettingID),
            smoothSpeed: MouseUtilityTransform.parseSpeed(store.string(MouseUtilityTransform.smoothSpeedSettingID)),
            smoothResponse: MouseUtilityTransform.parseResponse(store.string(MouseUtilityTransform.smoothResponseSettingID)),
            linearScroll: store.bool(MouseUtilityTransform.linearScrollSettingID),
            linearLines: MouseUtilityTransform.parseLinearLines(store.string(MouseUtilityTransform.linearScrollLinesSettingID)),
            sidewaysModifierMask: MouseUtilityTransform.parseSidewaysModifierMask(store.string(MouseUtilityTransform.sidewaysModifierSettingID)),
            linearAcceleration: store.bool(MouseUtilityTransform.linearAccelSettingID),
            sideButtons: store.bool(MouseUtilityTransform.sideButtonsSettingID),
            buttonShortcuts: store.bool(MouseUtilityTransform.buttonShortcutsSettingID),
            button3: MouseUtilityTransform.ButtonBinding(rawValue: store.string(MouseUtilityTransform.button3ActionSettingID)) ?? .back,
            button4: MouseUtilityTransform.ButtonBinding(rawValue: store.string(MouseUtilityTransform.button4ActionSettingID)) ?? .forward,
            button5: MouseUtilityTransform.ButtonBinding(rawValue: store.string(MouseUtilityTransform.button5ActionSettingID)) ?? .missionControl,
            buttonDragGestures: store.bool(MouseUtilityTransform.buttonDragGesturesSettingID),
            threeFingerMiddleClick: store.bool(MouseUtilityTransform.threeFingerMiddleClickSettingID),
            debounceMilliseconds: store.bool(MouseUtilityTransform.debounceSettingID)
                ? MouseUtilityTransform.parseDebounceMs(store.string(MouseUtilityTransform.debounceWindowSettingID))
                : 0,
            excludedApps: MouseUtilityTransform.parseExcludedApps(store.string(MouseUtilityTransform.excludedAppsSettingID))
        )
        state.update(config, reduceMotion: Motion.reduced)
        let front = NSWorkspace.shared.frontmostApplication
        state.setFrontApp(bundleID: front?.bundleIdentifier, name: front?.localizedName)
        syncLinearAcceleration(enabled: config.linearAcceleration)

        if config.needsEventTap || config.threeFingerMiddleClick {
            installActivationObserver()
        } else {
            removeActivationObserver()
        }
        syncThreeFingerMiddleClick(enabled: config.threeFingerMiddleClick)

        guard config.needsEventTap else {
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
            let created = MouseTapRunner(state: state) { [weak self] in
                Task { @MainActor in self?.onOpenCommandBar?() }
            }
            runner = created
            created.start()
        }
    }

    func stop() {
        stopTap()
        removeActivationObserver()
        syncThreeFingerMiddleClick(enabled: false)
        AccessibilityGate.cancelWaiting(key: Self.accessibilityKey)
        syncLinearAcceleration(enabled: false)
    }

    private func stopTap() {
        runner?.stop()
        runner = nil
    }

    private func installActivationObserver() {
        guard activationObserver == nil else { return }
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let bundleID = app?.bundleIdentifier
            let name = app?.localizedName
            MainActor.assumeIsolated {
                self?.state.setFrontApp(bundleID: bundleID, name: name)
            }
        }
    }

    private func removeActivationObserver() {
        if let activationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(activationObserver)
            self.activationObserver = nil
        }
    }

    private func syncLinearAcceleration(enabled: Bool) {
        let defaults = UserDefaults.standard
        if enabled {
            guard !linearApplied else { return }
            if defaults.object(forKey: Self.savedAccelDefaultsKey) == nil,
               let previous = MouseAccelerationBridge.readMouseAcceleration(),
               previous >= 0 {
                defaults.set(previous, forKey: Self.savedAccelDefaultsKey)
            }
            if MouseAccelerationBridge.writeMouseAcceleration(-1.0) {
                linearApplied = true
            }
        } else if linearApplied || defaults.object(forKey: Self.savedAccelDefaultsKey) != nil {
            linearApplied = false
            let restore = defaults.object(forKey: Self.savedAccelDefaultsKey) as? Double ?? 0.6875
            defaults.removeObject(forKey: Self.savedAccelDefaultsKey)
            _ = MouseAccelerationBridge.writeMouseAcceleration(restore)
        }
    }

    private func syncThreeFingerMiddleClick(enabled: Bool) {
        if enabled {
            guard threeFingerBridge == nil else { return }
            let tapState = self.state
            let bridge = ThreeFingerMiddleClickBridge {
                guard !tapState.isFrontAppExcluded() else { return }
                Self.postSyntheticMiddleClick()
            }
            if bridge.start() {
                threeFingerBridge = bridge
            }
        } else if let existing = threeFingerBridge {
            existing.stop()
            threeFingerBridge = nil
        }
    }

    private nonisolated static func postSyntheticMiddleClick() {
        let loc = CGEvent(source: nil)?.location ?? .zero
        let src = CGEventSource(stateID: .hidSystemState)
        guard let down = CGEvent(mouseEventSource: src, mouseType: .otherMouseDown, mouseCursorPosition: loc, mouseButton: .center),
              let up = CGEvent(mouseEventSource: src, mouseType: .otherMouseUp, mouseCursorPosition: loc, mouseButton: .center) else { return }
        down.setIntegerValueField(.eventSourceUserData, value: MouseTapRunner.syntheticEventMarker)
        up.setIntegerValueField(.eventSourceUserData, value: MouseTapRunner.syntheticEventMarker)
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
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

/// Opt-in three-finger trackpad press -> middle click via `dlopen` of `MultitouchSupport.framework`.
/// Retains the `CFArray` of `MTDeviceRef`s until after unregister/stop completes, filters out
/// 3-finger swipes via normalized contact centroid travel, and gracefully no-ops if unavailable.
private final class ThreeFingerMiddleClickBridge: @unchecked Sendable {
    /// Apple MultitouchSupport C `Finger` struct stride and normalized position offsets (arm64 / x86_64).
    private static let fingerStrideBytes = 96
    private static let fingerNormalizedXOffset = 32
    private static let fingerNormalizedYOffset = 36

    private typealias CreateListFn = @convention(c) () -> Unmanaged<CFArray>?
    private typealias StartFn = @convention(c) (UnsafeMutableRawPointer, Int32) -> Void
    private typealias StopFn = @convention(c) (UnsafeMutableRawPointer) -> Void
    private typealias CallbackFn = @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, Int32, Double, Int32) -> Int32
    private typealias RegisterFn = @convention(c) (UnsafeMutableRawPointer, CallbackFn) -> Void
    private typealias UnregisterFn = @convention(c) (UnsafeMutableRawPointer, CallbackFn) -> Void

    private struct Symbols: Sendable {
        let createList: CreateListFn
        let start: StartFn
        let stop: StopFn
        let register: RegisterFn
        let unregister: UnregisterFn
    }

    private static let symbols: Symbols? = {
        guard let handle = dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_LAZY),
              let createList = dlsym(handle, "MTDeviceCreateList"),
              let start = dlsym(handle, "MTDeviceStart"),
              let stop = dlsym(handle, "MTDeviceStop"),
              let register = dlsym(handle, "MTRegisterContactFrameCallback"),
              let unregister = dlsym(handle, "MTUnregisterContactFrameCallback") else { return nil }
        return Symbols(
            createList: unsafeBitCast(createList, to: CreateListFn.self),
            start: unsafeBitCast(start, to: StartFn.self),
            stop: unsafeBitCast(stop, to: StopFn.self),
            register: unsafeBitCast(register, to: RegisterFn.self),
            unregister: unsafeBitCast(unregister, to: UnregisterFn.self)
        )
    }()

    private static let sharedState = OSAllocatedUnfairLock(initialState: State())

    private struct State {
        var onTrigger: (@Sendable () -> Void)?
        var threeFingerDownAt: Double?
        var startCentroidX: Float = 0
        var startCentroidY: Float = 0
        var maxTravel: Float = 0
        var peakFingers: Int32 = 0
        var lastFiredAt: Double = 0
    }

    /// Retains the owning `CFArray` so every `MTDeviceRef` pointer stays valid until `stop()` finishes.
    private var retainedDeviceList: CFArray?
    private var devices: [UnsafeMutableRawPointer] = []
    private let onTrigger: @Sendable () -> Void

    init(onTrigger: @escaping @Sendable () -> Void) {
        self.onTrigger = onTrigger
    }

    deinit {
        stop()
    }

    func start() -> Bool {
        guard let symbols = Self.symbols, let rawList = symbols.createList()?.takeRetainedValue() else { return false }
        let count = CFArrayGetCount(rawList)
        guard count > 0 else { return false }
        retainedDeviceList = rawList
        Self.sharedState.withLock {
            $0.onTrigger = onTrigger
            $0.threeFingerDownAt = nil
            $0.peakFingers = 0
            $0.maxTravel = 0
        }
        for i in 0..<count {
            if let ptr = CFArrayGetValueAtIndex(rawList, i) {
                let device = UnsafeMutableRawPointer(mutating: ptr)
                symbols.register(device, Self.frameCallback)
                symbols.start(device, 0)
                devices.append(device)
            }
        }
        if devices.isEmpty {
            retainedDeviceList = nil
            return false
        }
        return true
    }

    func stop() {
        if let symbols = Self.symbols {
            for device in devices {
                symbols.unregister(device, Self.frameCallback)
                symbols.stop(device)
            }
        }
        devices.removeAll()
        retainedDeviceList = nil
        Self.sharedState.withLock {
            $0.onTrigger = nil
            $0.threeFingerDownAt = nil
            $0.peakFingers = 0
            $0.maxTravel = 0
        }
    }

    private static let frameCallback: CallbackFn = { _, rawTouches, fingerCount, timestamp, _ in
        let centroid: (x: Float, y: Float)? = {
            guard fingerCount == 3, let rawTouches else { return nil }
            var sx: Float = 0
            var sy: Float = 0
            for idx in 0..<3 {
                let base = idx * fingerStrideBytes
                sx += rawTouches.loadUnaligned(fromByteOffset: base + fingerNormalizedXOffset, as: Float.self)
                sy += rawTouches.loadUnaligned(fromByteOffset: base + fingerNormalizedYOffset, as: Float.self)
            }
            let cx = sx / 3.0
            let cy = sy / 3.0
            return (cx.isFinite && cy.isFinite) ? (cx, cy) : nil
        }()
        let shouldFire: (@Sendable () -> Void)? = sharedState.withLock { state in
            if fingerCount > state.peakFingers {
                state.peakFingers = fingerCount
            }
            if fingerCount == 3 {
                if state.threeFingerDownAt == nil {
                    state.threeFingerDownAt = timestamp
                    state.maxTravel = 0
                    if let centroid {
                        state.startCentroidX = centroid.x
                        state.startCentroidY = centroid.y
                    }
                } else if let centroid {
                    let dx = centroid.x - state.startCentroidX
                    let dy = centroid.y - state.startCentroidY
                    let dist = hypot(dx, dy)
                    if dist > state.maxTravel { state.maxTravel = dist }
                }
            } else if fingerCount == 0 {
                defer {
                    state.threeFingerDownAt = nil
                    state.peakFingers = 0
                    state.maxTravel = 0
                }
                // Reject 3-finger swipes (Mission Control / Spaces) where centroid traveled > 5% of trackpad.
                if state.peakFingers == 3,
                   state.maxTravel < 0.055,
                   let started = state.threeFingerDownAt,
                   (timestamp - started) >= 0.015,
                   (timestamp - started) <= 0.30,
                   (timestamp - state.lastFiredAt) >= 0.25 {
                    state.lastFiredAt = timestamp
                    return state.onTrigger
                }
            }
            return nil
        }
        shouldFire?()
        return 0
    }
}

/// Lock-protected configuration, Rust DSP handles, and front-app state shared with the background tap thread.
private final class MouseTapState: @unchecked Sendable {
    private let lock = OSAllocatedUnfairLock(initialState: Storage())

    struct Storage {
        var config = MouseUtilityTransform.Config()
        var reduceMotion = false
        var frontBundleID: String?
        var frontAppName: String?
        var suppressedExtraButtons: Set<Int> = []
        var smoothActive = false
        let smoothScroller = RustSmoothScroll2D()
        let debounce = RustMouseDebounce()
        let gesture = RustButtonGesture()
    }

    func update(_ config: MouseUtilityTransform.Config, reduceMotion: Bool) {
        lock.withLock {
            $0.config = config
            $0.reduceMotion = reduceMotion
            $0.smoothScroller.configure(speed: config.smoothSpeed, response: config.smoothResponse)
            if !config.smoothScroll || reduceMotion {
                $0.smoothScroller.reset()
                $0.smoothActive = false
            }
            if config.debounceMilliseconds <= 0 { $0.debounce.reset() }
        }
    }

    func setFrontApp(bundleID: String?, name: String?) {
        lock.withLock {
            $0.frontBundleID = bundleID
            $0.frontAppName = name
        }
    }

    func isFrontAppExcluded() -> Bool {
        lock.withLock {
            MouseUtilityTransform.isAppExcluded(bundleID: $0.frontBundleID, appName: $0.frontAppName, excluded: $0.config.excludedApps)
        }
    }

    func snapshot() -> (config: MouseUtilityTransform.Config, reduceMotion: Bool, excluded: Bool) {
        lock.withLock {
            let excluded = MouseUtilityTransform.isAppExcluded(
                bundleID: $0.frontBundleID,
                appName: $0.frontAppName,
                excluded: $0.config.excludedApps
            )
            return ($0.config, $0.reduceMotion, excluded)
        }
    }

    var isSmoothActive: Bool {
        lock.withLock { $0.smoothActive }
    }

    func enqueueSmooth(ticksY: Double, ticksX: Double) -> (immediate: (Double, Double)?, needsTimer: Bool) {
        lock.withLock { storage in
            let res = storage.smoothScroller.addImpulse(ticksY: ticksY, ticksX: ticksX, reduceMotion: storage.reduceMotion)
            storage.smoothActive = res.needsTimer
            return res
        }
    }

    func stepSmooth(dt: Double) -> (deltaY: Double, deltaX: Double, stillActive: Bool) {
        lock.withLock { storage in
            let res = storage.smoothScroller.step(dt: dt)
            storage.smoothActive = res.stillActive
            return res
        }
    }

    func debounceDown(button: UInt8, now: TimeInterval, windowMs: Double) -> Bool {
        lock.withLock { $0.debounce.shouldDropDown(button: button, now: now, windowMs: windowMs) }
    }

    func debounceUp(button: UInt8) -> Bool {
        lock.withLock { $0.debounce.shouldDropUp(button: button) }
    }

    func gestureDown(button: UInt8, x: Double, y: Double) {
        lock.withLock { $0.gesture.onDown(button: button, x: x, y: y) }
    }

    func gestureDrag(button: UInt8, x: Double, y: Double) -> RustButtonGesture.Direction {
        lock.withLock { $0.gesture.onDrag(button: button, x: x, y: y) }
    }

    func gestureUp(button: UInt8) -> RustButtonGesture.Direction {
        lock.withLock { $0.gesture.onUp(button: button) }
    }

    func markSuppressedExtraButton(_ button: Int) {
        lock.withLock { _ = $0.suppressedExtraButtons.insert(button) }
    }

    func consumeSuppressedExtraButton(_ button: Int) -> Bool {
        lock.withLock { $0.suppressedExtraButtons.remove(button) != nil }
    }
}

/// Dedicated background run-loop thread owning the mouse `CGEventTap` and 120 Hz 2D smooth-scroll emitter.
private final class MouseTapRunner: @unchecked Sendable {
    static let syntheticEventMarker: Int64 = 0x5A45_5553 // "ZEUS"

    let state: MouseTapState
    let onCommandBar: @Sendable () -> Void
    private let lock = NSLock()
    private let smoothQueue = DispatchQueue(label: "app.zeus.mouseSmoothScroll", qos: .userInteractive)
    private var smoothTimer: DispatchSourceTimer?
    private var thread: Thread?
    private var runLoop: CFRunLoop?
    private var tap: CFMachPort?
    private var stopped = false

    init(state: MouseTapState, onCommandBar: @escaping @Sendable () -> Void) {
        self.state = state
        self.onCommandBar = onCommandBar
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
        let step = state.stepSmooth(dt: 1.0 / 120.0)
        if abs(step.deltaY) >= 0.1 || abs(step.deltaX) >= 0.1 {
            Self.postSmoothPixelScroll(pixelsY: step.deltaY, pixelsX: step.deltaX)
        }
        if !step.stillActive {
            let timerToCancel: DispatchSourceTimer? = lock.withLock {
                guard !state.isSmoothActive else { return nil }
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
            (1 << CGEventType.otherMouseDragged.rawValue) |
            (1 << CGEventType.otherMouseUp.rawValue) |
            (1 << CGEventType.leftMouseDown.rawValue) |
            (1 << CGEventType.leftMouseUp.rawValue) |
            (1 << CGEventType.rightMouseDown.rawValue) |
            (1 << CGEventType.rightMouseUp.rawValue)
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

    private static func cgFlagsMask(_ flags: CGEventFlags) -> UInt32 {
        var mask: UInt32 = 0
        if flags.contains(.maskShift) { mask |= UtilityShortcutRegistry.modShift }
        if flags.contains(.maskControl) { mask |= UtilityShortcutRegistry.modControl }
        if flags.contains(.maskAlternate) { mask |= UtilityShortcutRegistry.modOption }
        if flags.contains(.maskCommand) { mask |= UtilityShortcutRegistry.modCommand }
        return mask
    }

    private static func cgFlagForSidewaysMask(_ mask: UInt32) -> CGEventFlags {
        var flags: CGEventFlags = []
        if (mask & UtilityShortcutRegistry.modShift) != 0 { flags.insert(.maskShift) }
        if (mask & UtilityShortcutRegistry.modControl) != 0 { flags.insert(.maskControl) }
        if (mask & UtilityShortcutRegistry.modOption) != 0 { flags.insert(.maskAlternate) }
        return flags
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
        let (config, reduceMotion, excluded) = state.snapshot()
        guard config.needsEventTap, !excluded else { return Unmanaged.passUnretained(event) }

        switch type {
        case .scrollWheel:
            let continuous = event.getIntegerValueField(.scrollWheelEventIsContinuous) != 0
            guard !continuous else { return Unmanaged.passUnretained(event) }
            let rawLinesY = Double(event.getIntegerValueField(.scrollWheelEventDeltaAxis1))
            let rawLinesX = Double(event.getIntegerValueField(.scrollWheelEventDeltaAxis2))
            let mods = cgFlagsMask(event.flags)
            let sidewaysActive = config.sidewaysModifierMask != 0
                && (mods & config.sidewaysModifierMask) == config.sidewaysModifierMask
            let transformed = ZeusRustScroll.transform(
                rawY: rawLinesY,
                rawX: rawLinesX,
                isContinuous: false,
                modifiers: mods,
                config: config,
                reduceMotion: reduceMotion,
                excludedApp: false
            )
            if config.smoothScroll && !reduceMotion {
                let ticksY = transformed.deltaY
                let ticksX = transformed.deltaX
                if abs(ticksY) > 0 || abs(ticksX) > 0 {
                    let (immediate, needsTimer) = state.enqueueSmooth(ticksY: ticksY, ticksX: ticksX)
                    if let (py, px) = immediate {
                        MouseTapRunner.postSmoothPixelScroll(pixelsY: py, pixelsX: px)
                    } else if needsTimer {
                        runner.ensureSmoothScrollTimerRunning()
                    }
                    return nil
                }
            } else if transformed.changed {
                let yInt = Int64(transformed.deltaY.rounded())
                let xInt = Int64(transformed.deltaX.rounded())
                event.setIntegerValueField(.scrollWheelEventDeltaAxis1, value: yInt)
                event.setIntegerValueField(.scrollWheelEventDeltaAxis2, value: xInt)
                event.setDoubleValueField(.scrollWheelEventPointDeltaAxis1, value: transformed.deltaY * 10.0)
                event.setDoubleValueField(.scrollWheelEventPointDeltaAxis2, value: transformed.deltaX * 10.0)
                event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: transformed.deltaY)
                event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2, value: transformed.deltaX)
                if sidewaysActive {
                    // Strip the sideways modifier so AppKit/Chromium does not double-swap axes.
                    event.flags.subtract(cgFlagForSidewaysMask(config.sidewaysModifierMask))
                }
            }
            return Unmanaged.passUnretained(event)

        case .leftMouseDown, .rightMouseDown:
            if config.debounceMilliseconds > 0 {
                let btn: UInt8 = type == .leftMouseDown ? 0 : 1
                if state.debounceDown(button: btn, now: ProcessInfo.processInfo.systemUptime, windowMs: config.debounceMilliseconds) {
                    return nil
                }
            }
            return Unmanaged.passUnretained(event)

        case .leftMouseUp, .rightMouseUp:
            let btn: UInt8 = type == .leftMouseUp ? 0 : 1
            if state.debounceUp(button: btn) {
                return nil
            }
            return Unmanaged.passUnretained(event)

        case .otherMouseDown:
            let button = Int(event.getIntegerValueField(.mouseEventButtonNumber))
            if config.debounceMilliseconds > 0, button >= 2, button < 8 {
                if state.debounceDown(button: UInt8(button), now: ProcessInfo.processInfo.systemUptime, windowMs: config.debounceMilliseconds) {
                    return nil
                }
            }
            let binding = config.binding(forButton: button)
            let handlesButton = binding != .none || (config.buttonDragGestures && button >= 3 && button <= 5)
            guard handlesButton else { return Unmanaged.passUnretained(event) }
            state.markSuppressedExtraButton(button)
            if config.buttonDragGestures && button >= 3 && button <= 5 {
                let loc = event.location
                state.gestureDown(button: UInt8(button), x: Double(loc.x), y: Double(-loc.y))
            } else {
                runner.executeButtonBinding(binding)
            }
            return nil

        case .otherMouseDragged:
            let button = Int(event.getIntegerValueField(.mouseEventButtonNumber))
            guard config.buttonDragGestures, button >= 3, button <= 5 else {
                return Unmanaged.passUnretained(event)
            }
            let loc = event.location
            let dir = state.gestureDrag(button: UInt8(button), x: Double(loc.x), y: Double(-loc.y))
            switch dir {
            case .left: runner.executeButtonBinding(.nextSpace)
            case .right: runner.executeButtonBinding(.previousSpace)
            case .up: runner.executeButtonBinding(.missionControl)
            case .down: runner.executeButtonBinding(.appExpose)
            case .none, .click: break
            }
            return nil

        case .otherMouseUp:
            let button = Int(event.getIntegerValueField(.mouseEventButtonNumber))
            if button >= 2, button < 8, state.debounceUp(button: UInt8(button)) {
                return nil
            }
            if state.consumeSuppressedExtraButton(button) {
                if config.buttonDragGestures && button >= 3 && button <= 5 {
                    let result = state.gestureUp(button: UInt8(button))
                    if result == .click {
                        let binding = config.binding(forButton: button)
                        runner.executeButtonBinding(binding)
                    }
                }
                return nil
            }
            return Unmanaged.passUnretained(event)

        default:
            return Unmanaged.passUnretained(event)
        }
    }

    private func executeButtonBinding(_ binding: MouseUtilityTransform.ButtonBinding) {
        switch binding {
        case .back: Self.postKey(keyCode: 33, flags: .maskCommand) // Cmd+[
        case .forward: Self.postKey(keyCode: 30, flags: .maskCommand) // Cmd+]
        case .missionControl: Self.postKey(keyCode: 126, flags: .maskControl) // Ctrl+Up
        case .appExpose: Self.postKey(keyCode: 125, flags: .maskControl) // Ctrl+Down
        case .previousSpace: Self.postKey(keyCode: 123, flags: .maskControl) // Ctrl+Left
        case .nextSpace: Self.postKey(keyCode: 124, flags: .maskControl) // Ctrl+Right
        case .commandBar: onCommandBar()
        case .none: break
        }
    }

    private static func postSmoothPixelScroll(pixelsY: Double, pixelsX: Double) {
        let source = CGEventSource(stateID: .hidSystemState)
        guard let event = CGEvent(
            scrollWheelEvent2Source: source,
            units: .pixel,
            wheelCount: 2,
            wheel1: Int32(pixelsY.rounded()),
            wheel2: Int32(pixelsX.rounded()),
            wheel3: 0
        ) else { return }
        // Clear sideways modifier flags on synthetic horizontal events so apps never double-swap.
        if abs(pixelsX) > 0 && abs(pixelsY) == 0 {
            event.flags.subtract([.maskShift, .maskAlternate, .maskControl])
        }
        event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        event.setDoubleValueField(.scrollWheelEventPointDeltaAxis1, value: pixelsY)
        event.setDoubleValueField(.scrollWheelEventPointDeltaAxis2, value: pixelsX)
        event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: pixelsY)
        event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2, value: pixelsX)
        event.setIntegerValueField(.eventSourceUserData, value: syntheticEventMarker)
        event.post(tap: .cghidEventTap)
    }

    private static func postKey(keyCode: CGKeyCode, flags: CGEventFlags) {
        let source = CGEventSource(stateID: .hidSystemState)
        guard let down = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false) else { return }
        down.flags = flags
        up.flags = flags
        down.setIntegerValueField(.eventSourceUserData, value: syntheticEventMarker)
        up.setIntegerValueField(.eventSourceUserData, value: syntheticEventMarker)
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    }
}
