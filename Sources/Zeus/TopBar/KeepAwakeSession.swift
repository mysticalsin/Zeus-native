import AppKit
import Foundation
import IOKit.pwr_mgt
import Observation
import ZeusCore

/// Timed keep-awake session (Stage B): countdown, add time, end early.
/// Uses PreventUserIdleSystemSleep with a timeout so a hung Zeus never holds the Mac forever.
/// Display-sleep option is separate (Home cup). Restores by releasing the assertion — no sudoers.
/// `KeepAwakeRules` can end it early on low battery or heat; the reason stays in `lastEnd`.
@MainActor @Observable
final class KeepAwakeSession {
    static let shared = KeepAwakeSession()
    /// The Keep awake card speaks the length, the battery floor, and heat. It does not start a session.
    static var speakSetup: () -> Void = {}

    /// Preset minutes offered in Settings / Home.
    static let presets = KeepAwakeLength.short
    /// Longer presets; Settings and Home also offer Indefinitely (nil minutes).
    static let longPresets = KeepAwakeLength.long
    /// Assertion lease for an open-ended session, renewed every minute.
    private static let openEndedLease: TimeInterval = 5 * 60

    private(set) var endsAt: Date?
    private(set) var isActive = false
    /// True for an Indefinitely session: no countdown, ends only by hand or by a rule.
    private(set) var isOpenEnded = false
    private(set) var remaining: TimeInterval = 0
    /// Why the last session stopped by itself. Cleared when a new one starts or you end one.
    private(set) var lastEnd: KeepAwakeRules.EndReason?
    /// Speaks and draws a session the person started or ended. Battery and heat notices stay on the notch.
    var speak: (Speech) -> Void = { _ in }

    enum Speech: Equatable {
        case length(Int)
        case openEnded
        case stopped
        case done
        case notOn
    }
    /// When true, also keep the display awake for the session.
    var keepDisplay = UserDefaults.standard.bool(forKey: "keepAwake.display") {
        didSet { if !TopBarStyle.isSnapshot { UserDefaults.standard.set(keepDisplay, forKey: "keepAwake.display") }; reassert() }
    }
    /// End below this battery percent on battery power. 0 is Off.
    var batteryFloor = UserDefaults.standard.object(forKey: "keepAwake.batteryFloor") as? Int ?? 10 {
        didSet { save(batteryFloor, "keepAwake.batteryFloor"); evaluate(); if currentAutoTriggerConfig().anyEnabled { evaluateAutoTriggers() }; onRulesChange() }
    }
    /// End when the Mac reaches a critical thermal state.
    var endWhenHot = UserDefaults.standard.object(forKey: "keepAwake.endWhenHot") as? Bool ?? true {
        didSet { save(endWhenHot, "keepAwake.endWhenHot"); evaluate(); if currentAutoTriggerConfig().anyEnabled { evaluateAutoTriggers() }; onRulesChange() }
    }
    /// Length the Home cup starts. Nil is Indefinitely (saved as 0).
    var homeMinutes: Int? = KeepAwakeSession.storedHomeMinutes() {
        didSet { save(homeMinutes ?? 0, "keepAwake.homeMinutes") }
    }

    /// One-line notices for the notch (low-battery warning, rule end).
    @ObservationIgnored var onNotice: (String) -> Void = { _ in }
    /// Called whenever a session ends, by hand or by a rule.
    @ObservationIgnored var onEnd: () -> Void = {}
    /// Called when the battery floor or the heat setting changes, session or not. The music hold reads
    /// the same limits and re-runs its own rule on it; the session never calls the hold directly.
    @ObservationIgnored var onRulesChange: () -> Void = {}
    /// More listeners for the end (the Insomnia lid-closed guard restores on it).
    @ObservationIgnored private var endObservers: [() -> Void] = []

    func observeEnd(_ observer: @escaping () -> Void) { endObservers.append(observer) }

    @ObservationIgnored private var systemID: IOPMAssertionID = 0
    @ObservationIgnored private var displayID: IOPMAssertionID = 0
    @ObservationIgnored private var hasSystem = false
    @ObservationIgnored private var hasDisplay = false
    @ObservationIgnored private var ticker: Timer?
    @ObservationIgnored private var startedAt = Date()
    @ObservationIgnored private var lastCheck = Date.distantPast
    @ObservationIgnored private var warned = false

    var rules: KeepAwakeRules { KeepAwakeRules(batteryFloor: batteryFloor, endWhenHot: endWhenHot) }

    var label: String {
        guard isActive else { return "Off" }
        return KeepAwakeLength.countdown(isOpenEnded ? nil : remaining)
    }

    /// Nil minutes keeps the Mac awake until you end it or a rule does.
    func start(minutes: Int?) {
        isOpenEnded = minutes == nil
        endsAt = minutes.map { Date().addingTimeInterval(TimeInterval(max(1, $0) * 60)) }
        remaining = endsAt?.timeIntervalSinceNow ?? 0
        isActive = true
        startedAt = Date()
        lastEnd = nil
        warned = false
        reassert()
        ticker?.invalidate()
        // The countdown needs a second hand; an open-ended session only renews its lease.
        ticker = Timer.scheduledTimer(withTimeInterval: isOpenEnded ? 60 : 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        PowerMonitor.shared.onChange = { [weak self] in self?.evaluate() }
        PowerMonitor.shared.start()
        evaluate()
    }

    /// Starts a session and says how long it will hold.
    func beginSpoken(minutes: Int?) {
        start(minutes: minutes)
        if let minutes { speak(.length(max(1, minutes))) }
        else { speak(.openEnded) }
    }

    /// Ends a session by hand and says so. An idle session says it is not on.
    func endSpoken() {
        guard isActive else {
            speak(.notOn)
            return
        }
        end()
        speak(.stopped)
    }

    func add(minutes: Int) {
        guard isActive else { start(minutes: minutes); return }
        guard !isOpenEnded else { return }
        endsAt = (endsAt ?? Date()).addingTimeInterval(TimeInterval(minutes * 60))
        tick()
        reassert()
    }

    /// Ends by hand: no reason is kept.
    func end() {
        stop()
        lastEnd = nil
    }

    private func stop() {
        ticker?.invalidate()
        ticker = nil
        endsAt = nil
        remaining = 0
        isActive = false
        isOpenEnded = false
        releaseAll()
        PowerMonitor.shared.stop()
        onEnd()
        endObservers.forEach { $0() }
    }

    private func tick() {
        guard isActive else { return }
        if isOpenEnded {
            reassert()
        } else if let endsAt {
            remaining = max(0, endsAt.timeIntervalSinceNow)
        }
        if (!isOpenEnded && remaining <= 0) || Date().timeIntervalSince(lastCheck) >= 60 { evaluate() }
    }

    /// Runs the rules on power and thermal changes, on settings changes and once a minute.
    private func evaluate() {
        guard isActive else { return }
        lastCheck = Date()
        let verdict = rules.evaluate(PowerMonitor.shared.power,
                                     elapsed: Date().timeIntervalSince(startedAt),
                                     remaining: isOpenEnded ? nil : remaining,
                                     warned: warned)
        switch verdict {
        case .keepGoing:
            break
        case .warnLowBattery(let percent):
            warned = true
            onNotice(batteryFloor > 0 ? "Battery \(percent)%. Ends below \(batteryFloor)%." : "Battery \(percent)%. Still awake.")
        case .end(let reason):
            stop()
            lastEnd = reason
            if reason == .timeUp { speak(.done) }
            else { onNotice(reason.text) }
        }
    }

    private func reassert() {
        releaseAll()
        guard isActive else { return }
        let timeout = endsAt.map { max(30, $0.timeIntervalSinceNow + 5) } ?? Self.openEndedLease
        if create("PreventUserIdleSystemSleep", reason: "Zeus keep-awake session", timeout: timeout, into: &systemID) {
            hasSystem = true
        }
        if keepDisplay,
           create("PreventUserIdleDisplaySleep", reason: "Zeus keep-awake display", timeout: timeout, into: &displayID) {
            hasDisplay = true
        }
    }

    private func releaseAll() {
        if hasSystem { IOPMAssertionRelease(systemID); hasSystem = false }
        if hasDisplay { IOPMAssertionRelease(displayID); hasDisplay = false }
    }

    private func save(_ value: Any, _ key: String) {
        if !TopBarStyle.isSnapshot { UserDefaults.standard.set(value, forKey: key) }
    }

    private static func storedHomeMinutes() -> Int? {
        guard let minutes = UserDefaults.standard.object(forKey: "keepAwake.homeMinutes") as? Int else { return 30 }
        return minutes > 0 ? minutes : nil
    }

    /// Active automatic keep-awake trigger (selected app, AC power, or external display), nil when none is active.
    private(set) var activeAutoTrigger: KeepAwakeTriggersPolicy.TriggerReason?

    @ObservationIgnored private var autoSystemID: IOPMAssertionID = 0
    @ObservationIgnored private var hasAutoSystem = false
    @ObservationIgnored private var autoTriggerObservers: [NSObjectProtocol] = []
    @ObservationIgnored private var autoLeaseTimer: Timer?

    /// Reconciles opt-in Keep Awake triggers (selected apps, AC power, external displays).
    /// Installs zero observers while all three triggers are off.
    func syncAutoTriggers() {
        guard !TopBarStyle.isSnapshot, !StartupPolicy.current.isQA else {
            stopAutoTriggers()
            return
        }
        let cfg = currentAutoTriggerConfig()
        guard cfg.anyEnabled else {
            stopAutoTriggers()
            return
        }
        if autoTriggerObservers.isEmpty {
            let ws = NSWorkspace.shared.notificationCenter
            for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
                autoTriggerObservers.append(ws.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.evaluateAutoTriggers() }
                })
            }
            autoTriggerObservers.append(NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.evaluateAutoTriggers() }
            })
            autoTriggerObservers.append(NotificationCenter.default.addObserver(forName: ProcessInfo.thermalStateDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.evaluateAutoTriggers() }
            })
            autoLeaseTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.evaluateAutoTriggers() }
            }
        }
        if cfg.onACPower {
            PowerMonitor.shared.onAutoTriggerChange = { [weak self] in self?.evaluateAutoTriggers() }
            PowerMonitor.shared.start(for: .autoTriggers)
        } else {
            PowerMonitor.shared.onAutoTriggerChange = {}
            PowerMonitor.shared.stop(for: .autoTriggers)
        }
        evaluateAutoTriggers()
    }

    func stopAutoTriggers() {
        PowerMonitor.shared.onAutoTriggerChange = {}
        PowerMonitor.shared.stop(for: .autoTriggers)
        let ws = NSWorkspace.shared.notificationCenter
        for token in autoTriggerObservers {
            ws.removeObserver(token)
            NotificationCenter.default.removeObserver(token)
        }
        autoTriggerObservers.removeAll()
        autoLeaseTimer?.invalidate()
        autoLeaseTimer = nil
        releaseAutoAssertion()
        activeAutoTrigger = nil
    }

    private func currentAutoTriggerConfig() -> KeepAwakeTriggersPolicy.Config {
        let store = SettingsStore.shared
        return KeepAwakeTriggersPolicy.Config(
            onSelectedApps: store.bool(KeepAwakeTriggersPolicy.onSelectedAppsSettingID),
            triggerAppsRaw: store.string(KeepAwakeTriggersPolicy.triggerAppsSettingID),
            onACPower: store.bool(KeepAwakeTriggersPolicy.onACPowerSettingID),
            onExternalDisplay: store.bool(KeepAwakeTriggersPolicy.onExternalDisplaySettingID)
        )
    }

    private func evaluateAutoTriggers() {
        let cfg = currentAutoTriggerConfig()
        guard cfg.anyEnabled else {
            stopAutoTriggers()
            return
        }
        let apps = NSWorkspace.shared.runningApplications
        let bundles = Set(apps.compactMap(\.bundleIdentifier))
        let names = Set(apps.compactMap(\.localizedName))
        let battery = MenuBarMeterSampler.battery()
        let onAC = !battery.onBattery
        let hasExternal = NSScreen.screens.contains { screen in
            guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else { return false }
            return CGDisplayIsBuiltin(id) == 0
        }
        let env = KeepAwakeTriggersPolicy.Environment(
            runningBundleIDs: bundles,
            runningAppNames: names,
            onACPower: onAC,
            hasExternalDisplay: hasExternal,
            batteryPercent: battery.percent,
            thermalCritical: ProcessInfo.processInfo.thermalState == .critical
        )
        let reason = KeepAwakeTriggersPolicy.activeTrigger(
            config: cfg,
            env: env,
            batteryFloor: batteryFloor,
            endWhenHot: endWhenHot
        )
        activeAutoTrigger = reason
        if let reason {
            // Reassert with a 5-minute lease so a crash never pins the Mac awake.
            releaseAutoAssertion()
            if create("PreventUserIdleSystemSleep", reason: reason.summary, timeout: Self.openEndedLease, into: &autoSystemID) {
                hasAutoSystem = true
            }
        } else {
            releaseAutoAssertion()
        }
    }

    private func releaseAutoAssertion() {
        if hasAutoSystem {
            IOPMAssertionRelease(autoSystemID)
            hasAutoSystem = false
        }
    }

    private func create(_ type: String, reason: String, timeout: Double, into id: inout IOPMAssertionID) -> Bool {
        var local = IOPMAssertionID(0)
        let result = IOPMAssertionCreateWithDescription(
            type as CFString,
            reason as CFString,
            "Session from Zeus. Ends when the countdown hits zero, a battery or heat rule trips, or you end it." as CFString,
            nil, nil,
            timeout,
            "TimeoutActionRelease" as CFString,
            &local)
        if result == kIOReturnSuccess {
            id = local
            return true
        }
        return false
    }
}
