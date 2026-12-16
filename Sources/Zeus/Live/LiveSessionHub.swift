import AppKit
import Carbon.HIToolbox
import Foundation
import ZeusCore

/// The real session: Gemini or OpenAI Live behind `LiveTransport`.
@MainActor
final class LiveVoiceTransport: LiveTransport {
    var onInputTranscript: (@MainActor (String, Bool) -> Void)?
    var onTurnComplete: (@MainActor () -> Void)?
    var onClosed: (@MainActor () -> Void)?
    var onReplyText: (@MainActor (String) -> Void)?
    private var usesOpenAI = false

    private var isLiveNow: Bool {
        usesOpenAI ? OpenAILiveController.shared.state == .live : GeminiLiveController.shared.state == .live
    }
    private var hasFailed: Bool {
        usesOpenAI ? OpenAILiveController.shared.state == .error : GeminiLiveController.shared.state == .error
    }

    func open(startIn: LiveStartMode, withMicrophone: Bool, streamsScreen: Bool) async -> Bool {
        // The same backend choice the Copilot bar makes.
        switch DesktopCopilotSettings.shared.connection {
        case .openAILive: usesOpenAI = true
        case .geminiLive: usesOpenAI = false
        default: usesOpenAI = GeminiTTSVoice.apiKey() == nil && OpenAILiveKey.isSaved
        }
        let gemini = GeminiLiveController.shared
        let openAI = OpenAILiveController.shared
        gemini.onLiveInputTranscript = { [weak self] text, isFinal in self?.onInputTranscript?(text, isFinal) }
        gemini.onLiveTurnComplete = { [weak self] in self?.turnEnded(reply: GeminiLiveController.shared.lastOutputTranscript) }
        openAI.onLiveInputTranscript = { [weak self] text, isFinal in self?.onInputTranscript?(text, isFinal) }
        openAI.onLiveTurnComplete = { [weak self] in self?.turnEnded(reply: OpenAILiveController.shared.lastOutputTranscript) }

        let result: Result<String, ZeusMessageError>
        if usesOpenAI {
            result = openAI.start(withMicrophone: withMicrophone)
        } else {
            result = gemini.start(model: VoiceSettings.shared.geminiLiveModel, withMicrophone: withMicrophone)
        }
        guard case .success = result else { return false }
        // Connecting takes a moment: wait for the session to report live, but never longer than 12 s.
        for _ in 0..<120 {
            if isLiveNow { return true }
            if hasFailed { return false }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return false
    }

    private func turnEnded(reply: String) {
        let text = reply.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty { onReplyText?(text) }
        onTurnComplete?()
    }

    func close() {
        GeminiLiveController.shared.onLiveInputTranscript = nil
        GeminiLiveController.shared.onLiveTurnComplete = nil
        OpenAILiveController.shared.onLiveInputTranscript = nil
        OpenAILiveController.shared.onLiveTurnComplete = nil
        GeminiLiveController.shared.stop()
        OpenAILiveController.shared.stop()
    }

    func sendText(_ text: String) {
        _ = usesOpenAI ? OpenAILiveController.shared.sendText(text) : GeminiLiveController.shared.sendText(text)
    }

    /// Both live backends run server-side voice detection, so a turn already ends where the person stops talking.
    /// Key-up has no earlier cut to send them: it moves the strip to "Thinking" at once, which is what it can honestly do.
    func commitAudio() {}

    func reading() -> LiveTransportReading { LiveTransportMeter.shared.reading() }
}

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
    func performApprovedStep() { DesktopActionReviewController.shared.approveFromButton() }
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
    private var originalHost: (any DesktopHost)?
    private var previousStatusObserver: ((String) -> Void)?
    private var escapeMonitors: [Any] = []
    private var reviewObservation: Task<Void, Never>?
    private let cursorDriverProvider: @MainActor () -> LiveCursorDriver?

    var settings: LiveSettingsValues { LiveSettingsStore.load(from: .standard) }

    init(cursorDriverProvider: @escaping @MainActor () -> LiveCursorDriver? = { BuddyControllerBridge.shared?.liveCursor }) {
        self.cursorDriverProvider = cursorDriverProvider
    }

    private func makeController() -> LiveSessionController {
        let driver = LiveCursorDriverProxy(hub: self)
        let controller = LiveSessionController(
            transport: LiveVoiceTransport(), run: runControl, cursor: driver, earcons: LiveEarconPlayer(),
            clock: SystemLiveClock(), settings: { LiveSettingsStore.load(from: .standard) },
            modelBytes: { DesktopCopilotExecutor.shared.counters.bytesUploaded })
        controller.onSessionActiveChanged = { [weak self] active in
            if active { self?.sessionBegan() } else { self?.sessionEnded() }
        }
        controller.onAnswerCard = { text in LiveAnswerCardPanel.shared.show(text: text) }
        let card = LiveAnswerCardPanel.shared
        card.targetProvider = { [weak self] in
            guard let visuals = self?.cursorDriver?.visuals, visuals.isActive else { return nil }
            let point = visuals.glide.to
            return CGRect(x: point.x - 12, y: point.y - 12, width: 24, height: 24)
        }
        card.avoidProvider = {
            let review = DesktopActionReviewController.shared
            return review.isReviewing ? [review.panelForTesting?.frame].compactMap { $0 } : []
        }
        return controller
    }

    fileprivate var cursorDriver: LiveCursorDriver? { cursorDriverProvider() }

    // MARK: Session glue

    private func sessionBegan() {
        let executor = DesktopCopilotExecutor.shared
        if let driver = cursorDriver, !(executor.host is LiveHostTap) {
            var installed: LiveHostTap?
            originalHost = executor.installHostDecorator { inner in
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
        let agent = DesktopCopilotAgent.shared
        previousStatusObserver = agent.onStatusChange
        let previous = previousStatusObserver
        agent.onStatusChange = { [weak self] status in
            previous?(status)
            MainActor.assumeIsolated { self?.controller.statusChanged(status) }
        }
        installEscapeMonitors()
        watchReviews()
    }

    private func sessionEnded() {
        let executor = DesktopCopilotExecutor.shared
        if let tap, let originalHost { executor.removeHostDecorator(tap, restoring: originalHost) }
        tap?.removePacing()
        tap = nil
        originalHost = nil
        runControl.tap = nil
        DesktopCopilotAgent.shared.onStatusChange = previousStatusObserver
        previousStatusObserver = nil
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

    /// The Live hotkey: the first free Control-Option candidate, so it never shadows Chat, the agent picker or the to-do key.
    func hotkeys() -> [(UInt32, UInt32, () -> Void)] {
        let choice = LiveShortcut.pick(taken: TalkChordRouting.holders().compactMap(\.shortcut))
        let modifiers = UInt32(controlKey) | UInt32(optionKey)
        return [(UInt32(choice.keyCode), modifiers, { [weak self] in
            MainActor.assumeIsolated { self?.controller.start(source: .shortcut) }
        })]
    }

    var shortcutTitle: String { LiveShortcut.pick(taken: TalkChordRouting.holders().compactMap(\.shortcut)).title }

    func toggleFromMenuBar() {
        if controller.isActive { controller.stop(source: .stopButton) } else { controller.start(source: .menuBar) }
    }

    /// The wake phrase starts Live when Desktop Copilot is on. Returns whether it took the wake.
    func startFromWakePhrase() -> Bool {
        guard DesktopCopilotAgent.shared.settings.enabled else { return false }
        controller.start(source: .wakePhrase)
        return true
    }

    /// Wires the strip into the notch. Called once at launch.
    func attach(to notch: NotchController) {
        notch.model.live = controller.strip
        notch.model.liveActions = LiveStripActions(
            stop: { [weak self] in self?.controller.stop(source: .stopButton) },
            resume: { [weak self] in self?.controller.resumeByPerson() },
            retry: { [weak self] in self?.controller.retry() },
            submitText: { [weak self] text in self?.controller.submitText(text) },
            requestKeyboard: { notch.makeKeyForLiveField() },
            approve: { [weak self] in self?.controller.approve(.click, ownEventTag: false) },
            cancelConfirmation: { [weak self] in self?.controller.cancelConfirmationByPerson() },
            hoverChanged: { notch.liveStripHoverChanged($0) })
        notch.onLiveWingClick = { [weak self] in self?.controller.start(source: .notchClick) }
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
