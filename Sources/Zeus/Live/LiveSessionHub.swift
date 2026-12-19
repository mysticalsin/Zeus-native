import AppKit
import Carbon.HIToolbox
import Foundation
import ZeusCore

/// The desktop run as the controller sees it.
@MainActor
final class LiveDesktopRunControl: LiveRunControl {
    var onTakeover: (@MainActor () -> Void)?
    var onGlobalEscape: (@MainActor () -> Void)?
    /// Set by the hub while a session owns the executor's host.
    weak var tap: LiveHostTap?

    var isTaskRunning: Bool { DesktopCopilotAgent.shared.isRunning }

    func prepareForSession() { tap?.revive() }
    func setKillFlag() { tap?.kill() }
    func cancelRun() { DesktopCopilotAgent.shared.stop() }
    func pauseRun() { DesktopCopilotAgent.shared.stop() }
    /// The executor's own cancel ends a drag and releases its buttons; there is nothing more to hold here.
    func releaseHeldButtons() {}
    func resumeRun(recheckRevision: Bool) { tap?.revive() }
    /// The Allow once button resolves the review. Its own event tag check stays in the review controller.
    func performApprovedStep() -> Bool { DesktopActionReviewController.shared.approveFromButton() }
    func cancelConfirmation() { DesktopActionReviewController.shared.cancelActive() }
    /// No inverse exists on today's engine (undo is offered only when one does: a later lane).
    func undoLast() {}
}

/// Plays the six Live cues through the bundled sound catalog, capped at 250 ms.
@MainActor
final class LiveEarconPlayer: LiveEarconPlaying {
    func play(_ decision: LiveEarconDecision) {
        guard let player = ZeusSound.play(slot: decision.slot, style: nil) else { return }
        player.volume = Float(decision.volume)
        let limit = decision.maxSeconds
        DispatchQueue.main.asyncAfter(deadline: .now() + limit) { [weak player] in
            player?.setVolume(0, fadeDuration: 0.02)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { player?.stop() }
        }
    }
}

/// Builds the session, installs the host tap while it runs, and owns the hotkey, Escape and settings glue.
@MainActor
final class LiveSessionHub {
    static let shared = LiveSessionHub()

    let runControl = LiveDesktopRunControl()
    private(set) lazy var controller: LiveSessionController = makeController()
    private var tap: LiveHostTap?
    private var statusObserverToken: Int?
    private var runOutcomeObserverToken: Int?
    private var escapeMonitors: [Any] = []
    private var reviewObservation: Task<Void, Never>?
    private let cursorDriverProvider: @MainActor () -> LiveCursorDriver?
    private weak var notch: NotchController?
    private let injectedFallback: (any LiveFallbackSurface)?
    private lazy var realFallbackStrip = LiveFallbackStrip(model: controller.strip, actions: stripActions(requestKeyboard: {}))
    private var fallbackStrip: any LiveFallbackSurface { injectedFallback ?? realFallbackStrip }
    private var surfaceWatcher: Task<Void, Never>?
    /// The shortcut the last `hotkeys()` call registered (nil while VoiceOver runs or every candidate is taken).
    private(set) var registeredShortcut: LiveShortcutChoice?

    /// `registeredShortcut` as the Carbon shortcut the other Zeus key readers compare against.
    var registeredShortcutValue: Shortcut? {
        registeredShortcut.map { Shortcut(keyCode: $0.keyCode, modifiers: [.control, .option]) }
    }

    private let defaults: UserDefaults
    private let transportFactory: @MainActor () -> any LiveTransport

    var settings: LiveSettingsValues { LiveSettingsStore.load(from: defaults) }

    /// `defaults`, `transportFactory` and `fallbackSurface` are the seams a test uses: an ephemeral settings store, a fake
    /// transport and a recorder in place of the floating strip window.
    init(cursorDriverProvider: @escaping @MainActor () -> LiveCursorDriver? = { BuddyControllerBridge.shared?.liveCursor },
         defaults: UserDefaults = .standard,
         transportFactory: @escaping @MainActor () -> any LiveTransport = { LiveVoiceTransport() },
         fallbackSurface: (any LiveFallbackSurface)? = nil) {
        self.injectedFallback = fallbackSurface
        self.cursorDriverProvider = cursorDriverProvider
        self.defaults = defaults
        self.transportFactory = transportFactory
    }

    private func makeController() -> LiveSessionController {
        let driver = LiveCursorDriverProxy(hub: self)
        let box = UncheckedDefaults(defaults)
        let allowance = LiveScreenAllowance { box.defaults.object(forKey: LiveSettingsStore.Key.liveStream) as? Bool ?? true }
        let controller = LiveSessionController(
            transport: transportFactory(), run: runControl, cursor: driver, earcons: LiveEarconPlayer(),
            clock: SystemLiveClock(), settings: { [defaults] in LiveSettingsStore.load(from: defaults) },
            modelBytes: { DesktopCopilotExecutor.shared.counters.bytesUploaded },
            screenAllowed: { allowance.isAllowed })
        controller.onSessionActiveChanged = { [weak self] active in
            if active { self?.sessionBegan() } else { self?.sessionEnded() }
        }
        // Copilot's own sessions follow Live's switch for as long as a Live session is active. One started during Live stays
        // tied to that switch after Live ends (the safe direction: it can only send less, never more).
        DesktopCopilotAgent.shared.liveScreenGate = { [weak controller] in (controller?.isActive ?? false) ? allowance : nil }
        controller.onAnswerCard = { text in LiveAnswerCardPanel.shared.show(text: text) }
        let card = LiveAnswerCardPanel.shared
        card.targetProvider = { [weak self] in
            guard let visuals = self?.cursorDriver?.visuals, visuals.isActive else { return nil }
            let point = visuals.glide.to
            return CGRect(x: point.x - 12, y: point.y - 12, width: 24, height: 24)
        }
        card.avoidProvider = {
            let review = DesktopActionReviewController.shared
            return review.isReviewing ? [review.cardFrame].compactMap { $0 } : []
        }
        return controller
    }

    fileprivate var cursorDriver: LiveCursorDriver? { cursorDriverProvider() }

    // MARK: Session glue

    private func sessionBegan() {
        let executor = DesktopCopilotExecutor.shared
        if let driver = cursorDriver, tap == nil {
            var installed: LiveHostTap?
            _ = executor.installHostDecorator { inner in
                let made = LiveHostTap(
                    inner: inner, cursor: driver, speed: { [weak self] in self?.settings.cursorSpeed ?? .standard },
                    reduceMotion: { Motion.reduced },
                    screenHeight: { Double(NSScreen.screens.first?.frame.height ?? 900) },
                    caretRect: { CaretLocator.currentCaretRect() })
                installed = made
                return made
            }
            if let installed {
                tap = installed
                installed.installPacing()
                runControl.tap = installed
            }
        }
        // Observers added by token: the chat and the bar assign `onStatusChange` themselves mid-session, and a
        // Live session must neither lose its signals to that nor restore a stale callback when it ends.
        let agent = DesktopCopilotAgent.shared
        statusObserverToken = agent.addStatusObserver { [weak self] status in
            MainActor.assumeIsolated { self?.controller.statusChanged(status) }
        }
        runOutcomeObserverToken = agent.addRunOutcomeObserver { [weak self] outcome in
            MainActor.assumeIsolated { self?.controller.runEnded(outcome) }
        }
        installEscapeMonitors()
        watchReviews()
        watchSurface()
    }

    private func sessionEnded() {
        let executor = DesktopCopilotExecutor.shared
        if let tap { executor.removeHostDecorator(tap) }
        tap?.removePacing()
        tap = nil
        runControl.tap = nil
        if let token = statusObserverToken { DesktopCopilotAgent.shared.removeStatusObserver(token) }
        if let token = runOutcomeObserverToken { DesktopCopilotAgent.shared.removeRunOutcomeObserver(token) }
        statusObserverToken = nil
        runOutcomeObserverToken = nil
        for monitor in escapeMonitors { NSEvent.removeMonitor(monitor) }
        escapeMonitors = []
        reviewObservation?.cancel()
        reviewObservation = nil
    }

    /// A review card the executor raised becomes the strip's "Needs you".
    private func watchReviews() {
        reviewObservation?.cancel()
        reviewObservation = Task { @MainActor [weak self] in
            var wasReviewing = false
            while !Task.isCancelled {
                let reviewing = DesktopActionReviewController.shared.isReviewing
                if reviewing, !wasReviewing { self?.controller.reviewRequired(allowsVoice: false) }
                if !reviewing, wasReviewing { self?.controller.confirmationEnded() }
                wasReviewing = reviewing
                try? await Task.sleep(for: .milliseconds(80))
            }
        }
    }

    // MARK: Escape

    private func installEscapeMonitors() {
        guard escapeMonitors.isEmpty else { return }
        let handler: (NSEvent) -> Void = { [weak self] event in
            guard event.keyCode == UInt16(kVK_Escape) else { return }
            MainActor.assumeIsolated { self?.controller.escapePressed() }
        }
        if let global = NSEvent.addGlobalMonitorForEvents(matching: .keyDown, handler: handler) { escapeMonitors.append(global) }
        if let local = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { event in
            handler(event)
            return event
        }) { escapeMonitors.append(local) }
    }

    // MARK: Entry points

    /// The keys Live must stay off: the other Zeus shortcuts (Chat, the agent picker, the to-do key, the prompter pause
    /// and the approval answers while they are on) and the talk chord while it is active.
    private func takenShortcuts() -> [Shortcut] {
        let others = TalkChordRouting.holders(includingLive: false).compactMap(\.shortcut)
        let keyed = TilingKeyClash.Keys.live(liveShortcut: nil).others.map(\.shortcut)
        let dictation = DictationSettings.shared
        let heard = VoiceKey.effectiveTalkKey(chosen: Preferences.shared.pushToTalk, dictation: dictation.enabled ? dictation.key : nil,
                                              pointing: PointingSettings.enabled ? PointingSettings.shortcut : nil,
                                              voiceOverOn: NSWorkspace.shared.isVoiceOverEnabled)
        let chord = TalkChordRouting.current(heard: heard, shared: dictation.enabled && Preferences.shared.pushToTalk == dictation.key,
                                             excludingLive: true).chord
        return others + keyed + (chord.map { [$0] } ?? [])
    }

    static let holderName = "Zeus Live"

    /// The system "next input source" key, read from the preference it lives in.
    private static func inputSourceKeyOn() -> Bool {
        let value = CFPreferencesCopyAppValue("AppleSymbolicHotKeys" as CFString, "com.apple.symbolichotkeys" as CFString)
        return LiveShortcut.inputSourceKeyIsOn(symbolicHotKeys: value as? [String: Any])
    }

    /// The Live hotkey: the first free Control-Option candidate, so it never shadows Chat, the agent picker, the to-do key,
    /// the talk chord, the system input-source key or VoiceOver. Under VoiceOver there is no key; the menu item remains.
    /// What this registers is remembered, and that is what the settings card and the menu show.
    func hotkeys() -> [(UInt32, UInt32, () -> Void)] {
        let choice = LiveShortcut.choice(taken: takenShortcuts(), voiceOverOn: NSWorkspace.shared.isVoiceOverEnabled,
                                         inputSourceKeyOn: Self.inputSourceKeyOn())
        registeredShortcut = choice
        defaults.set(choice?.title ?? "", forKey: LiveSettingsStore.Key.registeredShortcutTitle)
        guard let choice else { return [] }
        let modifiers = UInt32(controlKey) | UInt32(optionKey)
        return [(UInt32(choice.keyCode), modifiers, { [weak self] in
            MainActor.assumeIsolated { self?.controller.start(source: .shortcut) }
        })]
    }

    /// The key actually registered, or what to say instead (shown on the settings card).
    var shortcutSummary: String {
        if let registeredShortcut { return "Press \(registeredShortcut.title)." }
        if NSWorkspace.shared.isVoiceOverEnabled { return "No key while VoiceOver runs. Use the Zeus menu bar item." }
        let stored = defaults.string(forKey: LiveSettingsStore.Key.registeredShortcutTitle) ?? ""
        return stored.isEmpty ? "No free key right now. Use the Zeus menu bar item." : "Press \(stored)."
    }

    /// The menu bar item's title, with the key that actually starts Live when there is one.
    var menuTitle: String {
        if controller.isActive { return "Stop Zeus Live" }
        if let registeredShortcut { return "Start Zeus Live (\(registeredShortcut.title))" }
        return "Start Zeus Live"
    }

    func toggleFromMenuBar() {
        if controller.isActive { controller.stop(source: .stopButton) } else { controller.start(source: .menuBar) }
    }

    /// The wake phrase starts Live only when the Live wake opt-in is on and Desktop Copilot is on. The request that was
    /// spoken with the wake phrase goes into the session. Returns whether it took the wake.
    func startFromWakePhrase(request: String) -> Bool {
        guard settings.wakeStartsLive, DesktopCopilotAgent.shared.settings.enabled else { return false }
        controller.start(source: .wakePhrase, initialRequest: request)
        return true
    }

    private func stripActions(requestKeyboard: @escaping () -> Void, hoverChanged: @escaping (Bool) -> Void = { _ in }) -> LiveStripActions {
        LiveStripActions(
            stop: { [weak self] in self?.controller.stop(source: .stopButton) },
            resume: { [weak self] in self?.controller.resumeByPerson() },
            retry: { [weak self] in self?.controller.retry() },
            submitText: { [weak self] text in self?.controller.submitText(text) },
            requestKeyboard: requestKeyboard,
            approve: { [weak self] in
                let tag = NSApp.currentEvent?.cgEvent?.getIntegerValueField(.eventSourceUserData)
                self?.controller.approve(.click, ownEventTag: DriveInputAttribution.isOwnEvent(userData: tag))
            },
            cancelConfirmation: { [weak self] in self?.controller.cancelConfirmationByPerson() },
            hoverChanged: hoverChanged)
    }

    /// Wires the strip into the notch. Called once at launch, only when the notch is on.
    func attach(to notch: NotchController) {
        self.notch = notch
        notch.model.live = controller.strip
        notch.model.liveActions = stripActions(requestKeyboard: { notch.makeKeyForLiveField() },
                                               hoverChanged: { notch.liveStripHoverChanged($0) })
        // A wing click starts Live only when its setting is on; otherwise the click keeps opening the notch.
        notch.onLiveWingClick = { [weak self] in
            guard let self, settings.notchClickStartsLive else { return false }
            controller.start(source: .notchClick)
            return true
        }
    }

    /// Keeps a visible strip on screen for as long as the session (or its end notice) shows. The notch carries it while
    /// it is closed; with the notch off or open, a small floating strip does, so the microphone is never open without
    /// the badge and Stop in view.
    private func watchSurface() {
        surfaceWatcher?.cancel()
        surfaceWatcher = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                let strip = controller.strip
                let needs = LiveSurfacePolicy.needsFallbackStrip(
                    stripVisible: strip.isVisible, notchAttached: notch != nil,
                    notchClosed: notch?.model.presentation == .closed)
                fallbackStrip.setTopInset(notch?.openPanelDepth ?? 0)
                // Stream switched off mid-session: the microphone closes with the screen.
                controller.applyLiveStreamSetting()
                // setVisible is idempotent, so it is simply told each poll.
                fallbackStrip.setVisible(needs)
                if !strip.isVisible, !controller.isActive { return }
                try? await Task.sleep(for: .milliseconds(120))
            }
        }
    }
}

/// Resolves the Buddy overlay's Live cursor lazily, because the buddy starts after the hub is first touched.
@MainActor
private final class LiveCursorDriverProxy: LiveCursorControl {
    unowned let hub: LiveSessionHub
    init(hub: LiveSessionHub) { self.hub = hub }
    func fadeIn() { hub.cursorDriverForProxy?.fadeIn() }
    func fadeOut() { hub.cursorDriverForProxy?.fadeOut() }
    func freezeHollow() { hub.cursorDriverForProxy?.freezeHollow() }
}

extension LiveSessionHub {
    fileprivate var cursorDriverForProxy: LiveCursorDriver? { cursorDriver }
}

/// UserDefaults is documented thread-safe; the voice session reads the stream switch from its own queue.
private struct UncheckedDefaults: @unchecked Sendable {
    let defaults: UserDefaults
    init(_ defaults: UserDefaults) { self.defaults = defaults }
}
