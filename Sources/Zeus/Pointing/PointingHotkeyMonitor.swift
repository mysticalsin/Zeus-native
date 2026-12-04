import AppKit
import ZeusCore

/// The pointing settings (`Settings > Assistant > Desktop pointing`). Pointing and drawing while held
/// are on from the first launch; the screenshot upload has its own separate consent and stays off.
enum PointingSettings {
    static var enabled: Bool { FeatureSettings.pointingEnabled() }
    static var drawWhileHeld: Bool { FeatureSettings.pointingDrawWhileHeld() }
    static var sendScreenshot: Bool { FeatureSettings.pointingSendScreenshot() }
    /// Double-tap Control opens a typed-question box. Off by default: macOS Dictation can also use
    /// "Press Control key twice", and both would fire.
    static var textEntry: Bool { FeatureSettings.bool("pointing.textEntry", default: false) }
    static var dictationFnControl: Bool { FeatureSettings.bool("pointing.dictationFnControl", default: false) }
    static var providerChoice: PointingProviderChoice {
        PointingProviderChoice(setting: FeatureSettings.string("pointing.provider", default: "Auto"))
    }
    static let shortcutChoices: [String: Shortcut] = [
        "Control-Option": .controlOption, "Right Option": .rightOption, "Fn (Globe)": .function,
    ]
    static func resolvedShortcut(defaults: UserDefaults = .standard) -> Shortcut {
        shortcutChoices[FeatureSettings.pointingShortcutName(defaults: defaults)] ?? .controlOption
    }
    static var shortcut: Shortcut { resolvedShortcut() }

    /// The same title the Pointing keys menu shows. An unknown stored value uses Control-Option.
    static var shortcutName: String {
        let stored = FeatureSettings.pointingShortcutName()
        return shortcutChoices[stored] == nil ? "Control-Option" : stored
    }

    /// The Assistant menu speaks which keys point. It does not start a pointing turn.
    @MainActor static var speakKeys: () -> Void = {}
    /// The trail row speaks pointing, the ink, screenshots, and typed questions. It does not start a turn.
    @MainActor static var speakTrail: () -> Void = {}
    /// The provider row speaks who pointing asks, and whether dictation uses Fn and Control. It does not read a key.
    @MainActor static var speakRoute: () -> Void = {}
}

/// Feeds the keyboard stream to `PointingKeyGesture` and reports what the hold did. It owns no
/// callbacks of its own: the tap lives in nonisolated code (`PointingEventTap`).
@MainActor
final class PointingHotkeyMonitor {
    enum Signal: Equatable { case began, ended, cancelled, escape, doubleTapControl, timedOut, blocked(String) }

    var onSignal: ((Signal) -> Void)?
    var shortcutProvider: () -> Shortcut = { PointingSettings.shortcut }
    /// False when the pointing key is the talk key or the second talk key: the Zeus talk turn owns that hold (docs/VOICE-KEY.md),
    /// so this monitor starts no turn and shows no VoiceOver notice for it. Esc and double Control still pass.
    var startsTurnsProvider: () -> Bool = {
        VoiceKey.pointingStartsTurns(talk: Preferences.shared.pushToTalk, pointing: PointingSettings.shortcut, pointingEnabled: true,
                                     secondTalk: SecondTalkRouting.lastSynced)
    }
    var voiceOverProvider: () -> Bool = { NSWorkspace.shared.isVoiceOverEnabled }
    /// The modifiers the system reports right now, for the stuck-key watchdog.
    var liveModifiers: () -> ShortcutModifiers? = {
        ShortcutModifiers(NSEvent.modifierFlags.intersection(.deviceIndependentFlagsMask))
    }
    var now: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    /// Of these ordinary keys, the ones the system reports down now. Nil until `start()` asks the keyboard itself.
    var keysStillDown: ((Set<UInt16>) -> Set<UInt16>)?
    /// How long an exact hold waits before it begins, when the owner sets its own. Nil asks tiling, as the voice keys do.
    var confirmProvider: (() -> TimeInterval)?
    /// Called once when the keyboard cannot be observed (neither Accessibility nor Input Monitoring).
    var onUnavailable: (() -> Void)?

    private var gesture = PointingKeyGesture()
    private var tap: PointingEventTap?
    private var announcedBlock = false
    /// A `.began` was reported, so its end must be reported too, even if ownership changed mid-hold.
    private var turnOpen = false
    private var watchdog: Timer?
    private var confirmWork: DispatchWorkItem?
    private var consumedKeys: NSObjectProtocol?
    private(set) var isRunning = false

    /// Keys the tiling tap consumes never reach the tap below. Feeding them in keeps a hold spoiled until every
    /// modifier is up, as the same chord unconsumed would. Idempotent.
    func observeConsumedKeys() {
        guard consumedKeys == nil else { return }
        consumedKeys = NotificationCenter.default.addObserver(
            forName: TilingConsumedKey.notification, object: nil, queue: .main) { [weak self] note in
            guard let event = TilingConsumedKey.event(in: note) else { return }
            MainActor.assumeIsolated { guard let self else { return }; self.feed(event, at: self.now()) }
        }
    }

    private func stopObservingConsumedKeys() {
        if let consumedKeys { NotificationCenter.default.removeObserver(consumedKeys) }
        consumedKeys = nil
    }

    /// Idempotent. Waits for the owner's own permission grant; never prompts.
    func start() {
        guard !isRunning else { return }
        isRunning = true
        if keysStillDown == nil { keysStillDown = ordinaryKeysDownInTheSystem }
        observeConsumedKeys()
        KeyListenAccess.whenGranted { [weak self] in self?.startTap() }
    }

    func stop() {
        isRunning = false
        stopObservingConsumedKeys()
        cancelConfirm()
        tap?.stop(); tap = nil
        stopWatchdog()
        gesture.reset()
        turnOpen = false
    }

    /// Sleep, wake or a display change: drops a hold in progress. Nothing is sent.
    func interruptGesture() {
        cancelConfirm()
        _ = gesture.interrupt(liveModifiers: liveModifiers())
        stopWatchdog()
        turnOpen = false
    }

    private func cancelConfirm() {
        confirmWork?.cancel()
        confirmWork = nil
    }

    /// While a hold is active, a few times a second, compare the tracked keys with the live ones.
    private func startWatchdog() {
        stopWatchdog()
        watchdog = PointingTimers.repeating(every: 0.25) { [weak self] in self?.watchdogTick() }
    }

    private func stopWatchdog() { watchdog?.invalidate(); watchdog = nil }

    /// Also the entry point for tests.
    func watchdogTick() {
        guard let output = gesture.tick(at: now(), liveModifiers: liveModifiers()) else { return }
        stopWatchdog()
        if output == .holdTimedOut, turnOpen { turnOpen = false; onSignal?(.timedOut) }
    }

    private func startTap() {
        guard isRunning, tap == nil else { return }
        let created = PointingEventTap { [weak self] event, time in self?.feed(event, at: time) }
        guard created.start() else { onUnavailable?(); return }
        tap = created
    }

    /// One keyboard event. Also the entry point for tests.
    func feed(_ event: ShortcutEvent, at time: TimeInterval) {
        if let keysStillDown { gesture.sweep(keysStillDown) }
        let wanted = shortcutProvider()
        if wanted != gesture.shortcut, !gesture.isActive { gesture.shortcut = wanted }
        if !gesture.isActive, !gesture.isArmed {
            gesture.confirm = confirmProvider?() ?? HotkeyMonitor.tilingConfirm(wanted)
        }
        let voiceOverOn = voiceOverProvider()
        let output = gesture.feed(event, at: time, voiceOverOn: voiceOverOn)
        let startsTurns = startsTurnsProvider()
        if startsTurns, gesture.blockedByVoiceOver, !announcedBlock {
            announcedBlock = true
            onSignal?(.blocked("VoiceOver is using Control and Option. Choose another pointing key in Settings."))
        }
        // Announce once per VoiceOver session, not on every attempt: re-arm only when VoiceOver goes off.
        if !voiceOverOn { announcedBlock = false }
        handle(output, startsTurns: startsTurns)
    }

    /// The confirm has passed: the hold begins if it is still exact. Also the entry point for tests.
    func confirmElapsed() {
        confirmWork = nil
        handle(gesture.confirmElapsed(at: now(), liveModifiers: liveModifiers()), startsTurns: startsTurnsProvider())
    }

    private func handle(_ output: PointingKeyGesture.Output?, startsTurns: Bool) {
        switch output {
        case .armed?:
            cancelConfirm()
            let after = gesture.confirm
            let item = DispatchWorkItem { [weak self] in
                MainActor.assumeIsolated { self?.confirmElapsed() }
            }
            confirmWork = item
            DispatchQueue.main.asyncAfter(deadline: .now() + after, execute: item)
        case .began?:
            cancelConfirm()
            // One hold, one turn: the talk turn already answers this key.
            guard startsTurns else { return }
            turnOpen = true; startWatchdog(); onSignal?(.began)
        case .ended?: cancelConfirm(); guard turnOpen else { return }; turnOpen = false; stopWatchdog(); onSignal?(.ended)
        case .cancelled?: cancelConfirm(); guard turnOpen else { return }; turnOpen = false; stopWatchdog(); onSignal?(.cancelled)
        case .holdTimedOut?: cancelConfirm(); guard turnOpen else { return }; turnOpen = false; stopWatchdog(); onSignal?(.timedOut)
        case .escape?: cancelConfirm(); onSignal?(.escape)
        case .doubleTapControl?: cancelConfirm(); onSignal?(.doubleTapControl)
        case nil: break
        }
    }
}
