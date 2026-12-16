import Foundation
import ZeusCore

/// One Zeus Live session. Every decision is `LiveSessionReducer`'s; this class turns events into effects and keeps
/// the strip model current. Nothing here touches a socket, a window or a sound directly: those are the injected
/// seams in `LiveRuntime.swift`, so the whole controller runs in a test on a fake clock.
@MainActor
final class LiveSessionController {
    let strip = LiveStripModel()
    private(set) var state = LiveSessionState.off
    /// How long the last start took from the call to the strip being on screen, in milliseconds.
    private(set) var lastAcknowledgementMs: Double?

    private let transport: any LiveTransport
    private let run: any LiveRunControl
    private let cursor: any LiveCursorControl
    private let earcons: any LiveEarconPlaying
    private let clock: any LiveClock
    private let settings: @MainActor () -> LiveSettingsValues
    private let modelBytes: @MainActor () -> Int

    /// Set by the app when the built-in speakers are the output with the mic open, and when the echo gate is on.
    var echoContext: @MainActor () -> (builtInSpeakersWithHotMic: Bool, echoGateActive: Bool) = { (false, false) }
    var isQuietHours: @MainActor () -> Bool = { false }
    /// Called when a session starts and ends, so the app can show or hide the rest of its Live surfaces.
    var onSessionActiveChanged: (@MainActor (Bool) -> Void)?
    /// Called with a reply too long for the strip.
    var onAnswerCard: (@MainActor (String) -> Void)?

    private var idleTimer: LiveTimer?
    private var doneTimer: LiveTimer?
    private var errorTimer: LiveTimer?
    private var approvalTimer: LiveTimer?
    private var noticeTimer: LiveTimer?
    private var meterTimer: LiveTimer?
    private var sessionNumber = 0
    private var connecting = false
    private var turnStart = LiveTransportReading.zero
    private var previousReading = LiveTransportReading.zero
    private var stepIndex = 0

    static let meterIntervalMs = 250.0
    static let liveHoldMs = 500.0
    private var lastLiveChannels: LiveChannels = []
    private var liveHoldUntilMs = 0.0

    init(transport: any LiveTransport, run: any LiveRunControl, cursor: any LiveCursorControl,
         earcons: any LiveEarconPlaying, clock: any LiveClock,
         settings: @escaping @MainActor () -> LiveSettingsValues, modelBytes: @escaping @MainActor () -> Int) {
        self.transport = transport
        self.run = run
        self.cursor = cursor
        self.earcons = earcons
        self.clock = clock
        self.settings = settings
        self.modelBytes = modelBytes
        transport.onInputTranscript = { [weak self] text, isFinal in self?.inputTranscript(text, isFinal: isFinal) }
        transport.onTurnComplete = { [weak self] in self?.turnCompleted() }
        transport.onClosed = { [weak self] in self?.transportClosed() }
        transport.onReplyText = { [weak self] text in self?.replyText(text) }
        run.onTakeover = { [weak self] in self?.dispatch(.takeover) }
        run.onGlobalEscape = { [weak self] in self?.escapePressed() }
    }

    var isActive: Bool { state.isActive }

    // MARK: Entry points

    /// Every entry point lands here. The shortcut toggles; the others do nothing mid-session.
    func start(source: LiveEntrySource) {
        let began = clock.nowMs()
        dispatch(.start(source))
        if state.isActive { lastAcknowledgementMs = clock.nowMs() - began }
    }

    func stop(source: LiveStopSource) { dispatch(.stop(source)) }

    func escapePressed() { dispatch(.escape(atMs: Int(clock.nowMs()))) }

    func pushToTalkReleased() {
        guard state.isActive else { return }
        beginTurnMetering()
        dispatch(.pushToTalkReleased)
    }

    func reviewRequired(allowsVoice: Bool) { dispatch(.reviewRequired(allowsVoice: allowsVoice)) }

    func approve(_ act: LiveApprovalAct, ownEventTag: Bool) { dispatch(.approve(act, ownEventTag: ownEventTag)) }

    func cancelConfirmationByPerson() { dispatch(.cancelConfirmation) }

    func retry() { dispatch(.retry) }

    /// The Resume button. Only a person's click or "continue" resumes; nothing resumes on its own.
    func resumeByPerson() { dispatch(.resume) }

    /// The review card closed (allowed, declined or timed out) on the executor's side. The strip leaves "Needs you".
    func confirmationEnded() {
        if state.phase == .asking { dispatch(.cancelConfirmation) }
    }

    // MARK: Voice and text, one path

    func inputTranscript(_ text: String, isFinal: Bool) {
        guard state.isActive else { return }
        if isFinal, let command = LiveVoicePhrases.command(for: text) {
            switch command {
            case .stop: stop(source: .voice)
            case .resume: dispatch(.resume)
            case .undo: run.undoLast()
            }
            return
        }
        strip.partialTranscript = LiveStripModel.tail(of: text, words: 8)
        if isFinal {
            strip.rememberExchange(text)
            beginTurnMetering()
            dispatch(.finalTranscript)
        } else {
            dispatch(.userActivity)
        }
    }

    func submitText(_ text: String) {
        guard state.isActive else { return }
        let line = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !line.isEmpty else { return }
        strip.partialTranscript = LiveStripModel.tail(of: line, words: 8)
        strip.rememberExchange(line)
        transport.sendText(line)
        beginTurnMetering()
        dispatch(.typedLine)
    }

    /// A reply longer than this does not fit a strip line or a label pill: it goes to the answer card.
    static let answerCardThreshold = 80

    func replyText(_ text: String) {
        strip.replyLine = text
        strip.rememberExchange(text)
        if text.count > Self.answerCardThreshold { onAnswerCard?(text) }
    }

    // MARK: Engine signals

    /// The executor's own status line (`DesktopCopilotAgent.onStatusChange`).
    func statusChanged(_ status: String) {
        guard state.isActive else { return }
        let reading = LiveStatusInterpreter.read(status)
        if let title = reading.chipTitle {
            stepIndex += 1
            strip.stepChip = LiveStepChip(index: stepIndex, total: nil, title: title)
        }
        if let event = reading.event { dispatch(event) }
    }

    /// The model finished a turn. With nothing running, that turn is over and Live goes back to listening.
    func turnCompleted() {
        guard state.phase == .preparing, !run.isTaskRunning else { return }
        // The reducer has no "turn ended with no task" event; a commit and a final step is the same walk.
        dispatch(.commit)
        dispatch(.stepEnded(moreSteps: false))
    }

    func transportClosed() {
        guard state.isActive else { return }
        dispatch(.runFailed)
    }

    // MARK: Reducer

    private func dispatch(_ event: LiveEvent) {
        let wasActive = state.isActive
        let step = LiveSessionReducer.reduce(state, event)
        state = step.state
        for effect in step.effects { apply(effect) }
        strip.phase = state.phase
        if state.phase != .asking {
            approvalTimer?.cancel()
            approvalTimer = nil
            strip.approvalSecondsLeft = nil
        }
        if state.phase == .listening { stepIndex = 0 }
        if wasActive != state.isActive { onSessionActiveChanged?(state.isActive) }
        refreshBadge()
    }

    private func apply(_ effect: LiveEffect) {
        switch effect {
        case .showStrip:
            noticeTimer?.cancel()
            strip.notice = nil
            strip.reset()
            strip.isVisible = true
            run.prepareForSession()
            sessionNumber += 1
            stepIndex = 0
        case .fadeCursorIn: cursor.fadeIn()
        case .showBadgeConnecting:
            connecting = true
            let current = currentReading()
            turnStart = current
            previousReading = current
            armMeter()
        case .playEarcon(let earcon): play(earcon)
        case .openTransports: openTransport()
        case .armIdleTimer(let seconds):
            idleTimer?.cancel()
            idleTimer = clock.schedule(afterMs: Double(seconds) * 1_000) { [weak self] in self?.dispatch(.idleTimeout) }
        case .closeTransports:
            transport.close()
            cancelTimers()
        case .clearBadge:
            meterTimer?.cancel()
            meterTimer = nil
            connecting = false
        case .showEndedNotice(let seconds): showNotice("Session ended", forSeconds: seconds)
        case .showIdleNotice(let seconds): showNotice("Live ended after no activity", forSeconds: Double(seconds))
        case .fadeCursorOut: cursor.fadeOut()
        case .clearGhosts, .holdConfirmation, .holdNextStepAsGhost, .duckSpeech, .voidGhost: break
        case .setKillFlag: run.setKillFlag()
        case .cancelRun: run.cancelRun()
        case .pauseRun: run.pauseRun()
        case .releaseHeldButtons: run.releaseHeldButtons()
        case .freezeCursorHollow: cursor.freezeHollow()
        case .armApprovalCountdown(let seconds): armApprovalCountdown(seconds)
        case .cancelConfirmation: run.cancelConfirmation()
        case .showNotSentNotice: showNotice("Not sent", forSeconds: 4, keepsSession: true)
        case .performApprovedStep: run.performApprovedStep()
        case .commitAudio: transport.commitAudio()
        case .resumeRun(let recheck): run.resumeRun(recheckRevision: recheck)
        case .retryLastRequest: break
        case .armDoneTimer(let seconds):
            doneTimer?.cancel()
            doneTimer = clock.schedule(afterMs: seconds * 1_000) { [weak self] in self?.dispatch(.doneTimeout) }
        case .armErrorTimer(let seconds):
            errorTimer?.cancel()
            errorTimer = clock.schedule(afterMs: seconds * 1_000) { [weak self] in self?.dispatch(.errorTimeout) }
        }
    }

    // MARK: Pieces

    private func play(_ earcon: LiveEarcon) {
        var context = LiveEarconContext()
        let values = settings()
        context.enabled = values.earconsOn
        context.volumePercent = values.earconVolumePercent
        let echo = echoContext()
        context.builtInSpeakersWithHotMic = echo.builtInSpeakersWithHotMic
        context.echoGateActive = echo.echoGateActive
        context.quietHours = isQuietHours()
        if let decision = LiveEarconPolicy.decision(earcon, context: context) { earcons.play(decision) }
    }

    private func openTransport() {
        let values = settings()
        let number = sessionNumber
        let withMicrophone = values.liveStream && values.startIn == .voice
        Task { @MainActor [weak self] in
            guard let self else { return }
            let opened = await transport.open(startIn: values.startIn, withMicrophone: withMicrophone,
                                              streamsScreen: values.liveStream)
            // A session that ended while the socket was opening must not come back to life.
            guard number == sessionNumber, state.isActive else {
                if opened { transport.close() }
                return
            }
            connecting = false
            if opened { refreshBadge() } else { dispatch(.runFailed) }
        }
    }

    private func showNotice(_ text: String, forSeconds seconds: Double, keepsSession: Bool = false) {
        strip.notice = text
        noticeTimer?.cancel()
        noticeTimer = clock.schedule(afterMs: seconds * 1_000) { [weak self] in
            guard let self else { return }
            strip.notice = nil
            if !keepsSession, !state.isActive { strip.isVisible = false }
        }
    }

    private func armApprovalCountdown(_ seconds: Int) {
        approvalTimer?.cancel()
        strip.approvalSecondsLeft = seconds
        scheduleApprovalTick()
    }

    private func scheduleApprovalTick() {
        approvalTimer = clock.schedule(afterMs: 1_000) { [weak self] in
            guard let self, let left = strip.approvalSecondsLeft else { return }
            if left <= 1 {
                strip.approvalSecondsLeft = 0
                dispatch(.approvalTimedOut)
            } else {
                strip.approvalSecondsLeft = left - 1
                scheduleApprovalTick()
            }
        }
    }

    private func cancelTimers() {
        for timer in [idleTimer, doneTimer, errorTimer, approvalTimer] { timer?.cancel() }
        idleTimer = nil
        doneTimer = nil
        errorTimer = nil
        approvalTimer = nil
    }

    // MARK: Privacy badge, from byte counters only

    private func currentReading() -> LiveTransportReading {
        var reading = transport.reading()
        reading.modelBytes = modelBytes()
        return reading
    }

    private func beginTurnMetering() {
        turnStart = currentReading()
        previousReading = turnStart
    }

    private func armMeter() {
        meterTimer?.cancel()
        meterTimer = clock.schedule(afterMs: Self.meterIntervalMs) { [weak self] in
            guard let self, state.isActive else { return }
            refreshBadge()
            armMeter()
        }
    }

    private func refreshBadge() {
        guard state.isActive else {
            strip.privacy = .onThisMac
            strip.privacyLabel = LivePrivacyBadge.label(.onThisMac, connecting: false)
            return
        }
        let current = currentReading()
        let snapshot = LiveTransportSnapshot(turnStart: turnStart, previous: previousReading, current: current,
                                             connecting: connecting, paused: state.phase == .paused)
        previousReading = current
        var badge = LivePrivacyBadge.state(snapshot)
        // A microphone stream sends every few tens of milliseconds, but the badge samples every 250 ms. Holding Live
        // for half a second after the last bytes keeps it from flickering to Paused between two samples. It is still
        // only ever the counters talking: no bytes, no Live.
        if case .live(let channels) = badge {
            lastLiveChannels = channels
            liveHoldUntilMs = clock.nowMs() + Self.liveHoldMs
        } else if badge == .paused, clock.nowMs() < liveHoldUntilMs, state.phase != .paused {
            badge = .live(lastLiveChannels)
        }
        strip.privacy = badge
        strip.privacyLabel = LivePrivacyBadge.label(badge, connecting: connecting)
    }
}
