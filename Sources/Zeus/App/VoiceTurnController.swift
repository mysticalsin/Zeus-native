import AppKit
import ZeusCore

/// What one turn did, for the `zeus` CLI.
struct TurnResult: Sendable {
    var spoken = ""
    var actions: [String] = []
    var problems: [String] = []
    var error: String?
    var cancelled = false

    static let nothingHeard = TurnResult(error: "I didn't hear anything.")
}

/// One voice turn: hold the key → listen (screens captured now) → release → transcript →
/// Claude streams back → tags fly the spark, sentences are spoken as they arrive.
/// If an approval card is open, a short "ok" / "no" answers it instead.
@MainActor
final class VoiceTurnController {
    let buddy: BuddyController

    let notch: NotchController

    private let speech: SpeechInput

    let speaker: any LineSpeaking

    let presenter: any TalkVisualPresenting

    /// Whether the owner turned on drawing marks on the screen while Zeus answers (off by default).
    private let drawConsent: () -> Bool

    /// Whether the brain gets the screenshots (on by default), and whether Screen Recording is granted.
    private let seeScreenConsent: () -> Bool

    private let screenPermission: () -> Bool

    /// The "I can't see your screen" notice, given once per launch.
    private var sightNotice = ScreenSightNotice()

    /// A drawing from this controller's last answer may still be on screen.
    var drawActive = false

    /// Later explain beats. Cancelled when the next turn clears the drawing.
    var explainReveal: Task<Void, Never>?

    /// Sentence start times for the explain pen. Nil until that sentence's audio starts.
    private var explainAudioStarts: [TimeInterval?] = [nil, nil, nil]
    /// Last speech-clock time the explain pen was allowed to draw.
    var explainFrozen: Double = 0

    var explainBegan = Date()

    /// What one turn really sent, for the tests: the brain request, the route it asked for, and every capture the
    /// turn kept for POINT tags and the drive and walkthrough actions.
    struct TurnObservation {
        var request: BrainRequest
        var preferAppClaude: Bool
        var shots: [ScreenShot]
    }

    var turnObserver: ((TurnObservation) -> Void)?

    /// Tests only: the engines a turn races, in place of the router's choice.
    /// Whether the launched `claude` keeps screenshots out of the saved session (so it is sent them). Tests set it.
    var supportsNoSessionPersistence: () -> Bool = { ClaudeFlags.supportsNoSessionPersistence }

    private var pressCaptureAt: Date?
    private var pressCaptureMouse: CGPoint?
    private var pressCaptureAppPID: pid_t?

    var engineCandidatesOverride: (() -> [(engine: BrainEngineID, id: String, provider: BrainProvider)])?

    let brain: BrainProvider

    let chrome: ChromeActions

    /// Called when a listening turn stops for any reason, so the talk key's machine and the wake word listener forget it.
    var onListeningEnded: (() -> Void)?

    private var listening = false {
        didSet { if oldValue, !listening { onListeningEnded?() } }
    }

    /// Gold mic bars. A late level after the listen ends cannot turn them back on.
    private var micIndicator = MicIndicator()

    /// What a press, a release and an end do outside this controller: warm-ups, volume ducking, screen capture,
    /// the microphone start and stop. Tests swap these so no audio, volume, screen or process is touched.
    @MainActor struct Seams {
        /// The key-press warm-ups (brain, voice, local-model probe) stay written in `press()`; tests turn them off.
        var warmsOnPress = true
        var duckBegin: @MainActor () -> Void = { SystemAudioDucker.begin() }
        var duckEnd: @MainActor () -> Void = { SystemAudioDucker.end() }
        var captureScreens: @MainActor () async -> [ScreenShot] = { await ScreenCapture.captureAll() }
        var speechStart: @MainActor (SpeechInput) throws -> Int = { try $0.start() }
        /// The second value is the session `speechStart` returned. A stop for that session leaves a newer one running.
        var speechStop: @MainActor (SpeechInput, Int?) async -> String = { input, session in
            await input.stop(ownedSession: session)
        }
        static func silent() -> Seams { Seams(warmsOnPress: false, duckBegin: {}, duckEnd: {}, captureScreens: { [] }) }
    }

    var seams = Seams()

    /// The speech session of the turn that is listening, so a late capture failure never ends a newer turn.
    private var talkSession: Int?

    /// Voice ID's gate. A test injects its own through the initialiser; otherwise the app's shared one, looked up on
    /// first use so that building a controller never opens the Keychain or the support folder.
    private var injectedVoiceID: VoiceIDGate?
    var voiceID: VoiceIDGate {
        get { injectedVoiceID ?? .shared }
        set { injectedVoiceID = newValue }
    }

    /// Card on screen when this listen started. A spoken yes uses this id, not whichever card is up at the transcript.
    private var spokenApprovalCardID: String?

    /// Capture failures as the audio thread reports them, readable before their main-actor hop runs.
    private let captureFailures = CaptureFailureLatch()

    private var screenshotsTask: Task<[ScreenShot], Never>?

    private var tabTask: Task<TabContext?, Never>?

    private var turnTask: Task<TurnResult, Never>?

    private var currentTurn: UUID?

    /// Guarantees one reply plays at most one finish chime; a second finish event stays silent.
    private var finishChimeGate = FinishChimeGate()

    private var activeFinishReplyID: UUID?

    private var finishChimeTask: Task<Void, Never>?

    /// The spoken answer in flight: fast tiers racing and the deep follow-up behind them.
    private var fastRace: FastRaceRun?

    /// When the talk key was released, for the per-stage timing log.
    private var turnReleasedAt: ContinuousClock.Instant?

    /// When the last fast answer finished: the deep follow-up is spoken only inside the conversation window.
    private var lastAnswerAt: Date?

    private var history: [Exchange] = []
    /// Where personal memory and named agents live. Tests point these at temporary folders.
    var memoryPersistence = UserMemoryPersistence.shared
    var agentStore = AgentStore()

    /// True from release (or a wake phrase) until the turn's work is done.
    var turnRunning: Bool { turnRun.isActive }

    /// One slot for the turn in flight: a turn cancelled by a new press finishes later and must not clear the newer turn's flag.
    private var turnRun = LatestRun()

    /// When the recogniser last changed its live transcript (hands-free turns end on silence).
    private var lastPartialAt: ContinuousClock.Instant?

    /// The speech-trace generation opened by the current press. A late deliver from an older turn ignores it.
    private var speechGeneration = 0

    private var liveWords = LiveWordsHUD()

    private let levelSlot = LatestValueSlot<Double>()

    private let partialSlot = LatestValueSlot<String>()

    private var heardSomething = false
    /// A live partial cleared the speaker. The final transcript may commit after the level falls.
    private var liveSpeechAccepted = false
    /// A live partial was the speaker. That text must not become the committed turn.
    private var liveEchoRejected = false
    /// Unfiltered capture level for `SpeechEchoGate` (kept separate from `MicIndicator` debounce/clear).
    private var lastRawMicLevel: Double = 0

    private var handsFreeTask: Task<Void, Never>?

    /// Waits for Zeus's spoken reply to finish before reopening a wake hands-free turn.
    private var wakeRearmTask: Task<Void, Never>?

    /// Hands-free follow-ups after the wake word (O20): end after 90 s of silence, Esc, or ✕.
    private var wakeConversationActive = false

    /// A spoken turn just finished. The chat window uses this to leave after an idle wait.
    var onTurnFinished: @MainActor () -> Void = {}

    /// Explain drawing ended while Always On is off. Restarts the three-second stuck-chrome clock.
    var onStuckChrome: @MainActor () -> Void = {}

    /// The Murmure engine for this turn when "Use for voice commands too" is on; nil is Apple live.
    private var turnEngine: (any TranscriptionEngine)?
    /// Live incremental stream when `turnEngine` supports streaming (Cohere Transcribe 2, Parakeet, ElevenLabs).
    private var voiceStream: (any TranscriptionStream)?
    private var providerTestDepth = 0
    private var savedProviderSettings: (auto: Bool, provider: VoiceTTSProvider)?

    /// Starts a brain during a 0.7 s pause. A changed phrase drops it.
    private let ahead = AheadRunner()

    init(buddy: BuddyController, notch: NotchController, brain: BrainProvider,
         speaker: (any LineSpeaking)? = nil, presenter: (any TalkVisualPresenting)? = nil,
         drawConsent: @escaping () -> Bool = { FeatureSettings.talkDrawOnScreen() },

         seeScreen: @escaping () -> Bool = { FeatureSettings.talkSeeScreen() },

         screenPermission: @escaping () -> Bool = { CGPreflightScreenCaptureAccess() },
         voiceID: VoiceIDGate? = nil) {
        injectedVoiceID = voiceID
        _ = Microphones.cache // starts the device watch and the first list read off main, before any press
        self.drawConsent = drawConsent
        seeScreenConsent = seeScreen
        self.screenPermission = screenPermission
        self.buddy = buddy
        self.notch = notch
        self.brain = brain
        chrome = ChromeActions(notch: notch)
        speech = SpeechInput()
        speech.sttPathName = STTFlushLines.talkHold
        self.speaker = speaker ?? Speaker(languageCode: speech.localeIdentifier)
        self.presenter = presenter ?? TalkVisualPresenter()
        let levels = levelSlot
        let partials = partialSlot
        speech.onLevel = { [weak self, levels] level in
            guard levels.offer(level) else { return }
            Task { @MainActor in
                while let next = levels.take() {
                    self?.publishMicLevel(next)
                }
            }
        }
        // Live partials warm the fast path and time the end of a hands-free turn.
        // A burst keeps the newest text and publishes one caption when the words change.
        speech.onPartial = { [weak self, partials] text in
            guard partials.offer(text) else { return }
            Task { @MainActor in
                while let next = partials.take() {
                    self?.consumePartial(next)
                }
            }
        }
        FastActions.shared.onLateProblem = { [weak self] text in
            guard let self else { return }
            if let visual = ActionMissDraw.from(line: text) {
                self.showExplainPlan(visual, speak: true)
                self.say(text)
                self.buddy.showCaption(visual.boltCaption(at: 0))
            } else {
                self.say(text)
            }
        }
        // Perf rule: nothing warms at launch. The talk key going down warms the brain connection, the lean
        // `claude` process and the voice (`KeyDownWarmer`, `Speaker.prewarm`) while Tony is still speaking.
        BrainWarmScheduler.shared.start()
    }

    /// One live partial, after a burst has collapsed to the newest text.
    private func consumePartial(_ text: String) {
        guard listening else { return }
        let input = lastRawMicLevel
        guard SpeechEchoGate.acceptsListen(outputActive: speaker.isSpeaking, inputLevel: input, outputLevel: speaker.outputLevel) else {
            liveEchoRejected = true
            return
        }
        liveSpeechAccepted = true
        lastPartialAt = .now
        heardSomething = !text.trimmingCharacters(in: .whitespaces).isEmpty
        if liveWords.applyPartial(text), !liveWords.visible.isEmpty {
            buddy.showCaption(liveWords.visible)
        }
        // A matching command is armed here and runs only if these words are still the final ones.
        FastPath.shared.partial(text)
        armAhead(text)
    }

    /// After the words sit still for 0.7 s, start the fastest brain. Commands stay on the instant path.
    private func armAhead(_ text: String) {
        ahead.partial(text) { [weak self] utterance, _ in
            guard let self,
                  AheadBrain.canStart(utterance),
                  !BrainTurnPrep.usesFrontContext(transcript: utterance),
                  !ScreenAwareness.isScreenQuestion(utterance) else { return }
            // Same privacy rule and provider choice as the real turn, applied before any provider exists.
            // The speculative run is a fast-tier engine launched lean, never a full CLI setup.
            let task = RouterTask.classify(utterance)
            let ordered = BrainLatencyBook.shared.ordered(
                RouterSettings.shared.brainEngineCandidates(task: task, hasAnthropicKey: AnthropicAPIProvider.hasKey), id: \.id)
            let fast = Set(FastTier.fastRace(order: ordered.map(\.engine), ollamaWarm: RouterSettings.shared.ollamaHTTPReachable))
            guard let first = ordered.first(where: { fast.contains($0.engine) }) else { return }
            let request = BrainRequest(turn: UUID(), transcript: utterance, systemPrompt: ZeusPrompt.system, deep: false,
                                       firstTextBudget: Double(FastTier.firstTextBudgetMs) / 1000)
            self.ahead.begin(engineID: first.id, provider: first.provider, request: request)
        }
    }

    /// Something is going on: listening, a turn in flight, or speaking. The wake word waits.
    var isBusy: Bool { listening || turnRunning || speaker.isSpeaking }

    var speechLocale: String { speech.localeIdentifier }

    var isSpeaking: Bool { speaker.isSpeaking }

    var isListening: Bool { listening }

    var hasPendingApproval: Bool { notch.model.approval != nil }

    var voiceDescription: String { speaker.engineDescription }

    /// One answered turn driven by a scripted reply, for the tests that watch what the turn asks of the voice and the drawing.
    func runScriptedTurn(transcript: String, screenshots: [ScreenShot], replay: (id: String, events: AsyncThrowingStream<BrainEvent, Error>)? = nil,
                         replaySawScreen: Bool = true) async -> TurnResult {
        let turn = UUID()
        currentTurn = turn
        defer { if currentTurn == turn { currentTurn = nil } }
        return await runTurn(transcript: transcript, screenshots: screenshots, activeTab: nil, turn: turn, deep: false,
                             speak: true, awaitActions: false, replay: replay, replaySawScreen: replaySawScreen,
                             allowLazyCapture: false)
    }

    /// Hides the marks of the last answer. A turn that never drew makes no presenter call.
    /// Pass `preserveWhiteboard: true` when starting a new voice press so the user can ask a
    /// follow-up that builds on top of the drawing already visible on screen.
    func clearDrawingForNewTurn(preserveWhiteboard: Bool = false) {
        explainReveal?.cancel()
        explainReveal = nil
        explainAudioStarts = []
        if WhiteboardExplainPresenter.shared.hasActiveSession {
            if preserveWhiteboard {
                WhiteboardExplainPresenter.shared.pausePendingForBargeIn()
            } else {
                WhiteboardExplainPresenter.shared.stop(hideIfEmpty: true)
            }
        }
        guard drawActive else { return }
        drawActive = false
        presenter.clear()
    }

    /// Draws a research answer's sources on the display under the pointer, one site at a time.
    /// The summary is spoken by the caller. The marks still appear when that speech is off.
    func showResearch(_ plan: ResearchSourceDraw, speak: Bool) {
        showExplainPlan(plan, speak: speak, showStepCaptions: false)
    }

    /// Draws a research report Zeus could not save, under the pointer.
    /// The caller passes the spoken line. A saved report is not this card.
    func showReportMiss(_ plan: ReportMissDraw, line: String, speak: Bool) {
        showExplainPlan(plan, line: line, speak: speak)
    }

    /// Draws a saved research report, under the pointer.
    /// The caller passes the spoken line. Source sites are not this card.
    func showReportSaved(_ plan: ReportSavedDraw, line: String, speak: Bool) {
        showExplainPlan(plan, line: line, speak: speak)
    }

    /// Draws Zeus asking what to research, under the pointer.
    /// The caller passes the spoken line. A saved report is not this card.
    func showResearchAsk(_ plan: ResearchAskDraw, line: String, speak: Bool) {
        showExplainPlan(plan, line: line, speak: speak)
    }

    /// Menu › Stop Speaking (pressing the talk key also interrupts).
    func stopSpeaking() {
        cancelFinishChime()
        clearDrawingForNewTurn()
        VisualizePresenter.shared.stop(hide: false)
        fastRace?.cancel()
        handsFreeTask?.cancel()
        handsFreeTask = nil
        if listening {
            listening = false
            talkSession = nil
            speech.onCaptureFailure = nil
            speech.cancel()
        }
        PersistentClaudeSession.shared.abortBusy()
        turnRun.invalidate()
        turnTask?.cancel()
        if let turn = currentTurn {
            currentTurn = nil
            Task { await brain.cancel(turn: turn) }
        }
        ahead.cancel()
        speaker.cancelSpeechCues()
        seams.duckEnd()
        wakeConversationActive = false
        buddy.model.captionVisible = false
        buddy.idle()
    }

    /// Optional test observer fired whenever a reply finish chime actually plays.
    var onFinishChimePlayed: (() -> Void)?

    private func beginFinishChimeReply(_ id: UUID) {
        if activeFinishReplyID == id { return }
        finishChimeTask?.cancel()
        finishChimeTask = nil
        activeFinishReplyID = id
        finishChimeGate.beginReply(id)
    }

    private func cancelFinishChime() {
        finishChimeTask?.cancel()
        finishChimeTask = nil
        activeFinishReplyID = nil
        finishChimeGate.cancelReply()
    }

    /// Plays at most one finish chime per reply once speech finishes. A second finish event,
    /// a cancelled reply, or a stale reply id stays silent.
    private func scheduleFinishChime(for replyID: UUID?, speak: Bool) {
        guard let targetID = replyID ?? activeFinishReplyID,
              activeFinishReplyID == targetID,
              !finishChimeGate.playedForActiveReply else { return }
        if !speak || !speaker.isSpeaking {
            if finishChimeGate.consumeFinish(for: targetID) {
                if let onFinishChimePlayed { onFinishChimePlayed() } else { ZeusSound.play(.voiceDone) }
            }
            return
        }
        guard finishChimeTask == nil else { return }
        finishChimeTask = Task { @MainActor [weak self] in
            let deadline = ContinuousClock.now.advanced(by: .seconds(60))
            while let self, !Task.isCancelled, self.speaker.isSpeaking, ContinuousClock.now < deadline {
                try? await Task.sleep(for: .milliseconds(50))
            }
            guard let self, !Task.isCancelled, self.activeFinishReplyID == targetID else { return }
            self.finishChimeTask = nil
            if self.finishChimeGate.consumeFinish(for: targetID) {
                if let onFinishChimePlayed = self.onFinishChimePlayed { onFinishChimePlayed() } else { ZeusSound.play(.voiceDone) }
            }
        }
    }

    /// Test seams for proving cancelled and stale reply IDs stay silent.
    func beginFinishChimeForTest(_ id: UUID) { beginFinishChimeReply(id) }

    func cancelFinishChimeForTest() { cancelFinishChime() }

    func scheduleFinishChimeForTest(for id: UUID?, speak: Bool = false) { scheduleFinishChime(for: id, speak: speak) }

    /// Talk turns listen on the microphone chosen for talk (Settings > Voice), resolved now: Automatic is no device, This Mac's
    /// microphone is the built-in device, a specific input is itself or Automatic when it is gone. Dictation's choice is separate.
    /// The device list is read only when a device is chosen.
    static func applyChosenMicrophone(to speech: SpeechInput, defaults: UserDefaults = .standard,
                                      devices: () -> [MicrophoneDevice] = { Microphones.cache.devices() },

                                      builtInUID: () -> String? = { Microphones.cache.builtInUID() }) {
        let choice = TalkMicrophoneChoice.load(defaults)
        speech.deviceUID = choice == .automatic ? nil : choice.resolvedUID(devices: devices(), builtInUID: builtInUID())
    }

    @discardableResult

    func press(builtinCue: Bool = true) -> Bool {
        if seams.warmsOnPress, !listening {
            _ = speech.configure(localeIdentifier: DictationSettings.shared.language.localeIdentifier)
        }
        speechGeneration = speech.noteKeyDown(path: .talkHold)
        // A press during a live turn (a hands-free or wake turn) cuts in and restarts the capture.
        // Keep an existing whiteboard drawing visible so follow-ups can sketch right on top of it.
        clearDrawingForNewTurn(preserveWhiteboard: true)
        ExplanationAudioArbitration.yieldToNewCapture()
        // A new press always interrupts whatever ZEUS was doing.
        if seams.warmsOnPress { BrainWarmScheduler.shared.talkKeyDown() }
        fastRace?.cancel()
        // The talk key pauses a running lesson so the owner can ask a question; anything else just stops.
        if VisualizePresenter.shared.isLessonActive {
            VisualizePresenter.shared.pauseLessonForVoice()
        } else {
            VisualizePresenter.shared.stop(hide: false)
        }
        // A hands-free silence timer or wake rearm from an earlier turn must not release the key the owner is holding now.
        handsFreeTask?.cancel()
        handsFreeTask = nil
        wakeRearmTask?.cancel()
        wakeRearmTask = nil
        cancelVoiceStream()
        turnRun.invalidate()
        // A barge-in stops generation now, then the key-down warm-up gives the next turn a ready process.
        PersistentClaudeSession.shared.abortBusy()
        if seams.warmsOnPress {
            KeyDownWarmer.talkKeyDown()
            // Off the critical path: the local-model check is read from this cache when the answer starts.
            Task { RouterSettings.shared.noteOllamaHTTPReachable(await OllamaHTTPProbe.isReachable()) }
        }
        turnTask?.cancel()
        screenshotsTask?.cancel()
        screenshotsTask = nil
        tabTask?.cancel()
        tabTask = nil
        if let turn = currentTurn {
            currentTurn = nil
            Task { await brain.cancel(turn: turn) }
        }
        ahead.cancel()
        cancelFinishChime()
        speaker.bargeInFromUser()
        buddy.model.captionVisible = false
        liveWords.clear()

        let dictationController = DictationHub.shared.controller
        turnEngine = dictationController?.voiceEngine
        if seams.warmsOnPress {
            dictationController?.warmVoiceEngine(turnEngine)
        }
        // Voice ID (off by default) listens to this same turn only to judge a spoken approval: no second microphone.
        speech.recordsSamples = turnEngine != nil || (notch.model.approval != nil && voiceID.isActive)
        if let engine = turnEngine, let stream = dictationController?.openVoiceStream(for: engine) {
            voiceStream = stream
            speech.onSamples = { chunk in stream.send(chunk) }
        } else {
            speech.onSamples = nil
        }
        // When a ready local engine handles the turn, Apple Speech is optional (live captions only);
        // disabling recognition when Apple Speech is unavailable lets WhisperKit/Parakeet run on mic alone.
        speech.recognizes = turnEngine == nil ? true : (VoicePermissions.speech == .authorized && speech.supportsOnDevice)
        speech.contextualStrings = DictationVocabularyPrompt.terms(dictationController?.vocabulary ?? Vocabulary())
        Self.applyChosenMicrophone(to: speech)
        captureFailures.reset()
        spokenApprovalCardID = nil
        let failures = captureFailures
        speech.onCaptureFailure = { [weak self] session, origin, failure in
            // Recorded on the calling thread, so a release before the main-actor hop below still sees it.
            failures.record(session: session, failure: failure)
            Task { @MainActor in self?.handleCaptureFailure(session: session, origin: origin, failure: failure) }
        }
        do {
            talkSession = try seams.speechStart(speech)
            spokenApprovalCardID = SpokenApprovalCapture.atSpeechStart(displayedCardID: notch.model.approval?.id)
        } catch {
            // A start throws before it touches a running capture, so a live turn keeps its handler and session.
            if !listening {
                speech.onCaptureFailure = nil
                cancelVoiceStream()
            }
            speech.noteDelivered(generation: speechGeneration)
            VoiceLog.logContent("error", error.localizedDescription, prefix: "can't start listening (mic \(VoicePermissions.mic), speech \(VoicePermissions.speech)): ")
            ZeusSound.play(.voiceError)
            let effectiveAccess = turnEngine != nil ? VoicePermissions.microphoneOnlyAccess : VoicePermissions.access
            if let cue = effectiveAccess.deniedCue, let pane = effectiveAccess.deniedPane {
                VoicePermissions.notifyDenied(cue, pane)
            } else {
                let notice = "I can't hear you yet. Check that Zeus has microphone and speech recognition access."
                if let visual = HearDraw.from(message: notice) {
                    showExplainPlan(visual, speak: true)
                    say(notice)
                    buddy.showCaption(visual.boltCaption(at: 0))
                } else {
                    say(notice)
                }
            }
            return false
        }
        listening = true
        VoiceLog.log("listen", "started (recogniser \(speech.localeIdentifier))")
        if builtinCue { ZeusSound.play(.listenStart) }
        seams.duckBegin()
        lastPartialAt = nil
        heardSomething = false
        liveSpeechAccepted = false
        liveEchoRejected = false
        lastRawMicLevel = 0
        FastPath.shared.reset()
        liveWords.clear()
        buddy.listen()
        publishMicLevel(nil)
        // Screens are captured while you talk, so the answer isn't waiting on them.
        pressCaptureAt = Date()
        pressCaptureMouse = NSEvent.mouseLocation
        pressCaptureAppPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        screenshotsTask = Task { await seams.captureScreens() }
        // With Chrome in front, the extension reads the page you're looking at.
        let chromeInFront = NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.google.Chrome"
        tabTask = chromeInFront ? Task { await ChromeBridge.activeTab(elements: true) } : nil
        return true
    }

    func release(builtinCue: Bool = true) {
        guard listening else { return }
        // Capture already gave up for this turn: end it as a failure and do not read or send the partial.
        if let session = talkSession, let failure = captureFailures.failure(for: session) {
            handleCaptureFailure(session: session, origin: 0, failure: failure)
            return
        }
        listening = false
        publishMicLevel(nil)
        speech.onCaptureFailure = nil
        let heardSession = talkSession
        talkSession = nil
        turnReleasedAt = .now
        VoiceLatency.shared.begin()
        VoiceLog.log("listen", "stopped")
        if builtinCue { ZeusSound.play(.listenStop) }
        seams.duckEnd()
        handsFreeTask?.cancel()
        handsFreeTask = nil
        // Reuse the ready press-time capture unless the user switched apps, moved the pointer
        // substantially (>240 px), or held a long (>12 s) turn.
        if seams.warmsOnPress {
            let now = Date()
            let nowMouse = NSEvent.mouseLocation
            let nowPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
            let movedFar = pressCaptureMouse.map { hypot(nowMouse.x - $0.x, nowMouse.y - $0.y) > 240 } ?? false
            let appSwitched = pressCaptureAppPID != nil && nowPID != pressCaptureAppPID
            let staleCapture = pressCaptureAt.map { now.timeIntervalSince($0) > 12.0 } ?? false
            if movedFar || appSwitched || staleCapture {
                screenshotsTask?.cancel()
                screenshotsTask = Task { await seams.captureScreens() }
                if appSwitched || staleCapture {
                    tabTask?.cancel()
                    let chromeNow = NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.google.Chrome"
                    tabTask = chromeNow ? Task { await ChromeBridge.activeTab(elements: true) } : nil
                }
            }
        }
        buddy.think()
        let run = turnRun.begin()
        turnTask = Task {
            let result = await finishTurn(session: heardSession, run: run)
            let live = turnRun.finish(run)
            if live { self.voiceTurnEnded() }
            if live, wakeConversationActive, result.error == nil, !result.cancelled {
                rearmWakeHandsFree()
            }
            return result
        }
    }

    /// The talk keys became another shortcut while held (⌃⌥C opens Chat): stop listening and send nothing.
    func cancelListening() {
        guard endListeningWithoutSending() else { return }
        VoiceLog.log("listen", "cancelled: the talk keys became another shortcut")
        VisualizePresenter.shared.voiceTurnEnded()
    }

    /// The microphone kept changing (AirPods switching) and capture gave up: end the turn, send nothing, say why.
    func handleCaptureFailure(session: Int, origin: UInt64, failure: SpeechInput.CaptureFailure) {
        guard listening, CaptureFailureHint.owns(session: session, active: talkSession) else { return }
        guard endListeningWithoutSending() else { return }
        // A flapping microphone must not reopen another hands-free turn.
        wakeConversationActive = false
        VoiceLog.log("listen", "capture failed (\(failure)): the turn ended without sending")
        ZeusSound.play(.voiceError)
        notch.topBar?.show(.hint(CaptureFailureHint.text(for: failure)))
    }

    /// Test seam: marks a turn as listening on `session` without opening the microphone.
    func beginListeningForTesting(session: Int) {
        listening = true
        talkSession = session
    }

    var isListeningForTesting: Bool { listening }

    var captureHandlerInstalledForTesting: Bool { speech.onCaptureFailure != nil }

    var talkSessionForTesting: Int? { talkSession }

    var wakeConversationActiveForTesting: Bool {
        get { wakeConversationActive }
        set { wakeConversationActive = newValue }
    }

    /// Test seam: the speech input reports a capture failure the way its audio thread does.
    func deliverCaptureFailureForTesting(session: Int, failure: SpeechInput.CaptureFailure) {
        speech.onCaptureFailure?(session, 0, failure)
    }

    /// Writes the gold bars only when the drawn level changes. A closed listen forces them off.
    private func publishMicLevel(_ raw: Double?) {
        if listening, let raw, raw.isFinite {
            let clamped = min(1, max(0, raw))
            lastRawMicLevel = clamped
            if turnEngine != nil, !speech.recognizes, clamped > 0.04,
               SpeechEchoGate.acceptsListen(outputActive: speaker.isSpeaking, inputLevel: clamped, outputLevel: speaker.outputLevel) {
                liveSpeechAccepted = true
                if clamped > 0.08 {
                    heardSomething = true
                    lastPartialAt = .now
                }
            }
        }
        _ = micIndicator.sample(listening: listening, level: raw)
        let shown = micIndicator.level
        if buddy.model.audioLevel != shown { buddy.model.audioLevel = shown }
    }

    private func cancelVoiceStream() {
        speech.onSamples = nil
        if let stream = voiceStream {
            voiceStream = nil
            stream.cancel()
        }
    }

    @discardableResult

    private func endListeningWithoutSending() -> Bool {
        guard listening else { return false }
        listening = false
        speech.onCaptureFailure = nil
        speech.preferImmediateStop = false
        talkSession = nil
        spokenApprovalCardID = nil
        handsFreeTask?.cancel()
        handsFreeTask = nil
        wakeRearmTask?.cancel()
        wakeRearmTask = nil
        cancelVoiceStream()
        ahead.cancel()
        speech.cancel()
        screenshotsTask?.cancel()
        screenshotsTask = nil
        tabTask?.cancel()
        tabTask = nil
        turnEngine = nil
        seams.duckEnd()
        liveWords.clear()
        liveSpeechAccepted = false
        liveEchoRejected = false
        lastRawMicLevel = 0
        publishMicLevel(nil)
        buddy.model.captionVisible = false
        buddy.idle()
        return true
    }

    /// "Hey Zeus, open Spotify": the request already heard by the wake-word listener runs as a
    /// voice turn at once. "Hey Zeus" alone opens a hands-free turn that ends when you stop talking.
    func wakeTurn(request: String, voice wake: VoiceIDGate.WakeVerdict? = nil) {
        guard !listening else { return }
        clearDrawingForNewTurn(preserveWhiteboard: true)
        wakeConversationActive = true
        wakeRearmTask?.cancel()
        wakeRearmTask = nil
        buddy.call()
        let request = Self.dropWakeEchoes(request.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !request.isEmpty else { VoiceLog.log("wake", "no request after the phrase: listening hands-free"); handsFree(); return }
        VoiceLog.logContent("wake", request, prefix: "same-breath request: ")
        // The same interruption a key press makes: the previous answer, its deep follow-up and any speculative run stop.
        fastRace?.cancel()
        VisualizePresenter.shared.stop(hide: false)
        ahead.cancel()
        turnTask?.cancel()
        if let turn = currentTurn {
            currentTurn = nil
            Task { await brain.cancel(turn: turn) }
        }
        speaker.bargeInFromUser()
        buddy.model.captionVisible = false
        let heardAt = ContinuousClock.now
        VoiceLatency.shared.begin(at: heardAt)
        // Only the LLM path uses these; the fast path never waits for them.
        screenshotsTask = Task { await seams.captureScreens() }
        let chromeInFront = NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.google.Chrome"
        tabTask = chromeInFront ? Task { await ChromeBridge.activeTab(elements: true) } : nil
        buddy.think()
        spokenApprovalCardID = SpokenApprovalCapture.atSpeechStart(displayedCardID: notch.model.approval?.id)
        let generation = speechGeneration
        let run = turnRun.begin()
        turnTask = Task {
            let result = await complete(transcript: request, finalAt: heardAt, run: run, speechGenerationAtRelease: generation,
                                        approvalVoice: approvalVerdict(forWake: wake))
            let live = turnRun.finish(run)
            if live, wakeConversationActive, result.error == nil, !result.cancelled {
                rearmWakeHandsFree()
            } else if live {
                self.voiceTurnEnded()
            }
            return result
        }
    }

    /// Waits for Zeus to finish speaking before reopening the wake follow-up mic so output audio
    /// does not immediately trigger echo rejection or false silence timers.
    /// Every voice turn ends here: a lesson the talk key paused picks up again, then the usual hook runs.
    private func voiceTurnEnded() {
        VisualizePresenter.shared.voiceTurnEnded()
        onTurnFinished()
    }

    private func rearmWakeHandsFree() {
        wakeRearmTask?.cancel()
        wakeRearmTask = Task { @MainActor [weak self] in
            let deadline = ContinuousClock.now + .seconds(20)
            while let self, !Task.isCancelled, self.wakeConversationActive, !self.listening,
                  self.speaker.isSpeaking, ContinuousClock.now < deadline {
                try? await Task.sleep(for: .milliseconds(60))
            }
            guard let self, !Task.isCancelled, self.wakeConversationActive, !self.listening else { return }
            self.wakeRearmTask = nil
            // The microphone stays closed while a lesson narrates; the wake phrase starts the next turn.
            guard !VisualizePresenter.shared.isLessonNarrating else { return }
            self.handsFree()
        }
    }

    /// Milliseconds in a `Duration`, for the wake and idle quiet checks.
    private static func milliseconds(_ duration: Duration) -> Int {
        let parts = duration.components
        return Int((parts.seconds * 1_000) + (parts.attoseconds / 1_000_000_000_000_000))
    }

    /// A voice turn without the key: starts listening and stops after quiet once you have spoken.
    func handsFree() {
        guard press() else { return }
        handsFreeTask?.cancel()
        let opened = ContinuousClock.now
        let wakeEndOfSpeechMs = WakeConversationTiming.endOfUtteranceSilenceMs
        let idleLimit: Duration = wakeConversationActive ? .seconds(WakeConversationTiming.silenceWhenEmpty) : .seconds(4)
        let hardLimit: Duration = wakeConversationActive ? .seconds(WakeConversationTiming.hardLimit) : .seconds(12)
        handsFreeTask = Task { @MainActor [weak self] in
            while let self, self.listening, !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                let now = ContinuousClock.now
                let quietFor = self.lastPartialAt.map { now - $0 } ?? (now - opened)
                let quietMs = Self.milliseconds(quietFor)
                let stop: Bool
                if self.heardSomething, self.wakeConversationActive {
                    stop = STTQuiet.reached(quietForMs: quietMs, thresholdMs: wakeEndOfSpeechMs)
                } else if self.heardSomething {
                    stop = STTHandsFree.quietEnded(quietForMs: quietMs)
                } else {
                    stop = STTQuiet.reached(quietForMs: quietMs, thresholdMs: Self.milliseconds(idleLimit))
                }
                if stop { break }
                if now - opened > hardLimit { break }
            }
            guard let self, !Task.isCancelled, self.listening else { return }
            self.release()
        }
    }

    /// `zeus listen`: a hands-free voice turn of up to `seconds`, as if the talk key were held.
    func listenTurn(seconds: Double) async -> TurnResult {
        guard !listening else { return TurnResult(error: "Zeus is already listening.") }
        guard press() else {
            return TurnResult(error: "Zeus can't hear yet: microphone or speech recognition access is missing.")
        }
        try? await Task.sleep(for: .seconds(max(1, min(seconds, 60))))
        if listening { release() }
        return await turnTask?.value ?? .nothingHeard
    }

    /// `zeus "..."`: a typed turn through the same fast path, brain, tags, actions and approvals as a spoken one.
    func textTurn(_ text: String, turn: UUID, deep: Bool, speak: Bool) async -> TurnResult {
        currentTurn = turn
        defer { if currentTurn == turn { currentTurn = nil } }
        var screenshots: [ScreenShot] = []
        if !CLIAccess.turnRestricted, seeScreenConsent() || drawConsent() || ScreenAwareness.isScreenQuestion(text) {
            screenshots = await seams.captureScreens()
        }
        guard currentTurn == turn, !Task.isCancelled else {
            return TurnResult(cancelled: true)
        }
        let result = await deliver(transcript: text, finalAt: .now, screenshots: screenshots, activeTab: nil, turn: turn,
                                   deep: deep, speak: speak, awaitActions: true, loadCaptures: false)
        if currentTurn == turn { currentTurn = nil }
        voiceTurnEnded()
        return result
    }

    /// Show-me: the marked screenshot plus where the mark is, answered aloud.
    func annotationTurn(_ prompt: String, screenshots: [ScreenShot]) async -> TurnResult {
        let turn = UUID()
        currentTurn = turn
        defer { if currentTurn == turn { currentTurn = nil } }
        beginFinishChimeReply(turn)
        let chromeInFront = NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.google.Chrome"
        let activeTab = chromeInFront ? chrome.prepare(await ChromeBridge.activeTab(elements: true)) : nil
        let result = await runTurn(transcript: prompt, screenshots: screenshots, activeTab: activeTab, turn: turn,
                                   deep: false, speak: true, awaitActions: false, forceSeeScreen: true, personWords: "")
        return result
    }

    func cancel(turn: UUID) {
        if currentTurn == turn { currentTurn = nil }
        if activeFinishReplyID == turn { cancelFinishChime() }
        Task { await brain.cancel(turn: turn) }
    }

    private func finishTurn(session: Int?, run: UInt64) async -> TurnResult {
        let generation = speechGeneration
        let engine = turnEngine
        let stream = voiceStream
        voiceStream = nil
        speech.preferImmediateStop = (engine != nil)
        let live = await seams.speechStop(speech, session).trimmingCharacters(in: .whitespacesAndNewlines)
        speech.preferImmediateStop = false
        speech.onSamples = nil
        guard stillCurrent(generation: generation, run: run) else {
            stream?.cancel()
            return dropFinishedTurn(generation: generation)
        }
        var transcript = live
        var approvalVoice: VoiceIDVerdict?
        if let engine, let session, let dictation = DictationHub.shared.controller {
            let samples = speech.takeSamples(owning: session)
            if spokenApprovalCardID != nil, voiceID.isActive {
                approvalVoice = await voiceID.approvalVerdict(forAudio: samples)
            }
            guard stillCurrent(generation: generation, run: run) else {
                stream?.cancel()
                return dropFinishedTurn(generation: generation)
            }
            if !samples.isEmpty {
                transcript = await dictation.transcribeVoice(samples: samples, live: transcript, with: engine, stream: stream)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            } else {
                stream?.cancel()
            }
        } else {
            stream?.cancel()
            if let session, spokenApprovalCardID != nil, voiceID.isActive {
                approvalVoice = await voiceID.approvalVerdict(forAudio: speech.takeSamples(owning: session))
            }
        }
        guard stillCurrent(generation: generation, run: run) else {
            return dropFinishedTurn(generation: generation)
        }
        turnEngine = nil
        let input = lastRawMicLevel
        if !SpeechEchoGate.acceptsCommitted(acceptedLive: liveSpeechAccepted, rejectedEcho: liveEchoRejected, outputActive: speaker.isSpeaking, inputLevel: input, outputLevel: speaker.outputLevel) {
            transcript = ""
        }
        liveSpeechAccepted = false
        liveEchoRejected = false
        lastRawMicLevel = 0
        publishMicLevel(nil)
        speech.noteDelivered(generation: generation)
        return await complete(transcript: transcript, finalAt: .now, run: run, speechGenerationAtRelease: generation, approvalVoice: approvalVoice)
    }

    private func stillCurrent(generation: Int, run: UInt64) -> Bool {
        !Task.isCancelled && speechGeneration == generation && turnRun.isCurrent(run)
    }

    private func dropFinishedTurn(generation: Int) -> TurnResult {
        speech.noteDelivered(generation: generation)
        if speechGeneration == generation && !listening {
            turnEngine = nil
            cancelVoiceStream()
            liveSpeechAccepted = false
            liveEchoRejected = false
            lastRawMicLevel = 0
            publishMicLevel(nil)
            spokenApprovalCardID = nil
        }
        return TurnResult(cancelled: true)
    }

    /// Whether a spoken yes may resolve the card. The one place the verdict meets `SpokenApprovalCapture`: Voice ID off
    /// leaves the old rule; on, only a match passes.
    func spokenApprovalMayResolve(capturedCardID: String?, displayedCardID: String?, judged: VoiceIDVerdict?) -> Bool {
        SpokenApprovalCapture.applies(capturedCardID: capturedCardID, displayedCardID: displayedCardID,
                                      voice: voiceID.approvalVoice(judged: judged))
    }

    /// The verdict a wake turn brings to the card decision: its own wake's, never another's.
    func approvalVerdict(forWake wake: VoiceIDGate.WakeVerdict?) -> VoiceIDVerdict? {
        voiceID.approvalVoice(wake: wake)
    }

    /// A finished transcript: approval answers, walkthrough steering, the fast path, then the LLM.
    private func complete(transcript rawTranscript: String, finalAt: ContinuousClock.Instant,
                          run: UInt64? = nil, speechGenerationAtRelease: Int? = nil,
                          approvalVoice: VoiceIDVerdict? = nil) async -> TurnResult {
        guard !Task.isCancelled else {
            spokenApprovalCardID = nil
            return TurnResult(cancelled: true)
        }
        let currentRun = turnRun.generation
        switch VoicePipelineSeam.admitToModel(
            transcript: rawTranscript,
            speechGeneration: speechGenerationAtRelease ?? speechGeneration,
            currentSpeechGeneration: speechGeneration,
            run: run ?? currentRun,
            currentRun: currentRun,
            cancelled: false,
            captureFailed: false
        ) {
        case .drop:
            if speechGenerationAtRelease == nil || speechGenerationAtRelease == speechGeneration {
                spokenApprovalCardID = nil
            }
            return TurnResult(cancelled: true)
        case .nothingHeard:
            spokenApprovalCardID = nil
            VoiceLog.log("transcript", "(\(speech.diagnostics.nothingHeardSummary))")
            buddy.idle()
            buddy.hideCaptionNow()
            return .nothingHeard
        case .send:
            break
        }
        let transcript = rawTranscript.trimmingCharacters(in: .whitespacesAndNewlines)
        VoiceLog.logContent("transcript", transcript)
        if turnReleasedAt == nil { turnReleasedAt = finalAt }
        if !VoiceLatency.shared.isActive { VoiceLatency.shared.begin(at: finalAt) }
        VoiceLatency.shared.mark(.transcriptFinal)

        let options = SettingsStore.shared
        let capturedCardID = spokenApprovalCardID
        spokenApprovalCardID = nil
        if let approval = notch.model.approval, options.bool("voice.answers"),
           let verdict = ApprovalPhrases.verdict(for: transcript, approve: options.words("voice.approveWords"),
                                                 deny: options.words("voice.denyWords"), open: options.words("voice.openWords")) {
            // Voice ID (off by default) never authorises: once it is in play only a matched voice may answer a card.
            // A missing verdict (a wake turn, a failed model, too little speech) is unjudged, and the card stays.
            guard spokenApprovalMayResolve(capturedCardID: capturedCardID, displayedCardID: approval.id, judged: approvalVoice) else {
                buddy.idle()
                buddy.hideCaptionNow()
                return TurnResult(spoken: "")
            }
            guard ApprovalPhrases.voiceMayApply(verdict, risk: approval.risk) else {
                let answer = "That one is high risk. Click it, or press Control-Option-Y."
                buddy.idle()
                say(answer)
                buddy.showCaption(answer)
                buddy.hideCaption()
                return TurnResult(spoken: answer)
            }
            approval.resolve(verdict)
            buddy.idle()
            let result = verdict == .allow ? "Approved" : verdict == .ask ? "Over to the app" : "Denied"
            let answer = result == "Approved" ? "Approved." : result == "Denied" ? "Denied." : "Over to the app."
            if let visual = ApprovalDraw.plan(result: result) {
                showExplainPlan(visual, speak: true)
                say(answer)
                buddy.showCaption(visual.boltCaption(at: 0))
            } else {
                say(answer)
            }
            return TurnResult(spoken: answer)
        }

        // Optional. Off leaves "stop" for the browser agent and a walkthrough.
        if NotchStopAll.matchesVoice(transcript, enabled: AgentSettings.shared.voiceStop) {
            let desktopRunWasActive = DesktopCopilotAgent.shared.isRunning || DesktopCopilotExecutor.shared.isExecuting
            VoiceLatency.shared.markStopRequested(desktopRunActive: desktopRunWasActive)
            let stopped = notch.stopAllSupervised()
            VoiceLatency.shared.markStopAcknowledged(desktopRunActive: desktopRunWasActive)
            buddy.idle()
            let answer = stopped.isEmpty ? "Nothing is running." : "Stopped."
            let names = stopped.compactMap { id in notch.model.sessions.first { $0.id == id }?.agent }
            let visual = stopped.isEmpty ? StopAllDraw.idle() : StopAllDraw.halted(names: names)
            if let visual {
                showExplainPlan(visual, speak: true)
                say(answer)
                buddy.showCaption(visual.boltCaption(at: 0))
            } else {
                say(answer)
            }
            return TurnResult(spoken: answer)
        }

        // "stop" ends a running browser agent, no model call.
        if BrowserAgentRunner.shared.handle(transcript: transcript) {
            buddy.idle()
            buddy.hideCaptionNow()
            return TurnResult(spoken: "")
        }

        // "continue" / "keep going" resumes a browser agent that hit its step limit, no model call.
        if BrowserAgentRunner.shared.handleContinue(transcript: transcript) {
            buddy.idle()
            buddy.hideCaptionNow()
            return TurnResult(spoken: "")
        }

        // "next", "back", "stop" steer a running walkthrough, no model call.
        if WalkthroughController.shared.handle(transcript: transcript) {
            buddy.idle()
            buddy.hideCaptionNow()
            return TurnResult(spoken: "")
        }

        if let spoken = await LearnedSteps.handle(transcript) {
            buddy.idle()
            if let visual = Self.shortcutVisual(transcript: transcript, spoken: spoken) {
                showExplainPlan(visual, speak: true)
                say(spoken)
                buddy.showCaption(visual.boltCaption(at: 0))
            } else {
                say(spoken)
            }
            return TurnResult(spoken: spoken)
        }
        if let selected = TextInserter.selectedText(),
           let edit = SelectionRewrite.plan(utterance: transcript, selection: selected) {
            HandsHUD.shared.present(edit, notch: notch)
            buddy.idle()
            buddy.hideCaptionNow()
            return TurnResult(spoken: "")
        }

        // Instant commands act before anything waits on the screenshots, the tab or the AX snapshot.
        let turn = UUID()
        currentTurn = turn
        let shouldSpeak = SettingsStore.shared.bool("voice.speakReplies")
        let result = await deliver(transcript: transcript, finalAt: finalAt, screenshots: [], activeTab: nil,
                                   turn: turn, deep: false, speak: shouldSpeak, awaitActions: false, loadCaptures: true)
        if currentTurn == turn { currentTurn = nil }
        return result
    }

    /// Instant answers, then the fast path, then the brain. Screenshots load only when a model is needed.
    private func deliver(transcript: String, finalAt: ContinuousClock.Instant, screenshots: [ScreenShot],
                         activeTab: TabContext?, turn: UUID, deep: Bool, speak: Bool, awaitActions: Bool,
                         loadCaptures: Bool) async -> TurnResult {
        beginFinishChimeReply(turn)
        if CLIAccess.turnRestricted {
            return await deliverRestricted(transcript: transcript, turn: turn, deep: deep, speak: speak, awaitActions: awaitActions)
        }
        let route = InstantTable.route(transcript)
        if case .files(let query) = route {
            return await openFound(query, transcript: transcript, speak: speak)
        }
        if case .mixed(let command, let rest) = route {
            _ = await understand(command, finalAt: finalAt, speak: speak)
            let mixedShots: [ScreenShot]
            if loadCaptures {
                mixedShots = await screenshotsTask?.value ?? []
            } else {
                mixedShots = screenshots
            }
            let mixedTab = loadCaptures ? chrome.prepare(await tabTask?.value) : activeTab
            return await runTurn(transcript: rest, screenshots: mixedShots, activeTab: mixedTab, turn: turn,
                                 deep: deep, speak: speak, awaitActions: awaitActions, pageText: false)
        }
        if case .web(let query) = route, let url = URL(string: query), let page = await PageFetch.text(from: url) {
            let told = "Page text:\n\(UntrustedEnvelope.wrap(page, source: "fetched web page").text)\n\n\(transcript)"
            return await runTurn(transcript: told, screenshots: [], activeTab: activeTab, turn: turn,
                                 deep: deep, speak: speak, awaitActions: awaitActions, pageText: true, personWords: transcript)
        }
        // Explain, screen, front-context, and pointing asks must not be answered by a blind speculative run.
        if ExplainShowcase.blocksModelRace(transcript)
            || VoiceVisualExplainRouter.handles(transcript)
            || VisualizeRouter.isExplicitVisualizeAsk(transcript)
            || VisualizeRouter.isMechanismHowIsAsk(transcript)
            || VisualizeRouter.shouldTriggerVisualize(transcript, allowScreenConceptExplain: true)
            || VisualizeRouter.shouldRefineActiveScene(
                transcript, hasActiveScene: VisualizePresenter.shared.isVisible
            )
            || WhiteboardExplainProtocol.shouldUseVisualExplain(transcript)
            || WhiteboardExplainProtocol.shouldContinueVisualExplain(
                transcript, hasActiveDrawing: WhiteboardExplainPresenter.shared.hasActiveSession
            )
            || ScreenAwareness.isScreenQuestion(transcript)
            || BrainTurnPrep.usesFrontContext(transcript: transcript)
            || SpokenPointingAsk.blocksModel(transcript)
            || DesktopCopilotAgent.claimsTranscript(transcript, settings: DesktopCopilotAgent.shared.settings) {
            ahead.cancel()
        }
        if let replay = ahead.take(matching: transcript) {
            return await runTurn(transcript: transcript, screenshots: [], activeTab: activeTab, turn: turn,
                                 deep: deep, speak: speak, awaitActions: awaitActions, replay: replay,
                                 pageText: !InstantTable.allowsScreenshots(route))
        }
        if let handled = await understand(
            transcript,
            finalAt: finalAt,
            speak: speak,
            preloadedScreenshots: loadCaptures ? [] : screenshots,
            preloadedTab: loadCaptures ? nil : activeTab
        ) { return handled }
        let wantsScreenContext = seeScreenConsent()
            || drawConsent()
            || ScreenAwareness.isScreenQuestion(transcript)
            || BrainTurnPrep.usesFrontContext(transcript: transcript)
        let tab: TabContext? = (loadCaptures && wantsScreenContext) ? chrome.prepare(await tabTask?.value) : activeTab
        let hasPageText = !(tab?.text?.isEmpty ?? true) || !(tab?.extract?.isEmpty ?? true)
        let pageTextOnly = InstantTable.needsPageTextOnly(route: route, hasPageText: hasPageText)
        let shots: [ScreenShot]
        if pageTextOnly {
            shots = []
        } else if loadCaptures && wantsScreenContext {
            shots = await screenshotsTask?.value ?? []
        } else if loadCaptures {
            shots = []
        } else {
            shots = screenshots
        }
        return await runTurn(transcript: transcript, screenshots: shots, activeTab: tab, turn: turn,
                             deep: deep, speak: speak, awaitActions: awaitActions,
                             pageText: pageTextOnly)
    }

    private func speakInstant(_ answer: String, transcript: String, speak: Bool) -> TurnResult {
        VoiceLog.log("route", "rules")
        VoiceLog.log("brain", "engine=local model=none first_token_ms=0 done_ms=0")
        buddy.idle()
        if let plan = LocalAnswerDraw.plan(answer: answer) {
            showLocalAnswer(plan, speak: speak)
            if speak { say(answer) }
            buddy.showCaption(plan.bolt)
        } else if speak {
            say(answer)
        } else {
            buddy.showCaption(answer)
            buddy.hideCaption()
        }
        remember(transcript, answer)
        return TurnResult(spoken: answer)
    }

    private func speakToday(_ plan: TodayBoardDraw, _ spoken: String, transcript: String, speak: Bool) -> TurnResult {
        showExplainPlan(plan, speak: speak)
        if speak { say(spoken) }
        buddy.showCaption(plan.boltCaption(at: 0))
        remember(transcript, spoken)
        return TurnResult(spoken: spoken)
    }

    /// Builds a present card's steps under the pointer while each step is spoken.
    /// A card with no words is not this drawing.
    func showPresentSteps(_ plan: PresentStepsDraw, spoken: [String], speak: Bool) {
        let speakNow = speak && SettingsStore.shared.bool("voice.speakReplies")
        showExplainPlan(plan, speak: speakNow) {
            if speakNow {
                for line in spoken { self.speaker.speak(Self.voiced(line)) }
            }
        }
    }

    /// Speaks a line the owner asked Zeus to say, and draws the short card.
    /// A blank line stays spoken only.
    func sayAloud(_ text: String) {
        guard let plan = LocalAnswerDraw.plan(answer: text) else {
            say(text)
            return
        }
        showLocalAnswer(plan, speak: true)
        say(text)
        buddy.showCaption(plan.bolt)
    }

    func speakWithGeminiOverride(
        _ text: String,
        voice: String?,
        model: GeminiTTSModel?,
        factors: GeminiVoiceFactors?
    ) async -> String? {
        guard let concrete = speaker as? Speaker else {
            sayAloud(text)
            return voice ?? VoiceSettings.shared.geminiVoice
        }
        return await concrete.speakGeminiDirect(text, voice: voice, model: model, factors: factors)
    }

    func speakWithProvider(_ text: String, provider: VoiceTTSProvider) async -> Bool {
        let settings = VoiceSettings.shared
        if providerTestDepth == 0 {
            savedProviderSettings = (settings.engineAuto, settings.ttsProvider)
        }
        providerTestDepth += 1
        settings.engineAuto = false
        settings.ttsProvider = provider
        defer {
            providerTestDepth -= 1
            if providerTestDepth == 0, let original = savedProviderSettings {
                savedProviderSettings = nil
                settings.ttsProvider = original.provider
                settings.engineAuto = original.auto
            }
        }
        guard let concrete = speaker as? Speaker else {
            sayAloud(text)
            return true
        }
        let stream = AsyncStream<String> { continuation in
            continuation.yield(text)
            continuation.finish()
        }
        let outcome = await concrete.speak(sentenceStream: stream)
        return outcome.sentences > 0 && outcome.engine != "none"
    }

    func renderSpeechWAV(_ text: String, to destination: URL) async -> Bool {
        guard let concrete = speaker as? Speaker else { return false }
        return await concrete.renderTestLine(text, to: destination)
    }

    /// Draws the short local answer on the display under the pointer. The caller speaks the full line.
    func showLocalAnswer(_ plan: LocalAnswerDraw, speak: Bool) {
        clearDrawingForNewTurn()
        let shot = illustrationShot()
        let draw = ExplainShowcase.scaled(plan.draw, toWidth: shot.pixelWidth, toHeight: shot.pixelHeight)
        let token = UUID()
        guard presenter.begin(draw, shot: shot, token: token) else { return }
        drawActive = true
        explainBegan = Date()
        explainFrozen = 0
        presenter.reveal(sentence: 0, token: token)
        buddy.flight(to: boltScreen(plan.guide, shot: shot), label: plan.bolt)
        explainReveal = Task { @MainActor [weak self] in
            guard let self, !Task.isCancelled else { return }
            await self.finishExplainDrawing(token: token, speak: speak)
        }
    }

    private func openFound(_ query: String, transcript: String, speak: Bool) async -> TurnResult {
        if CLIAccess.turnRestricted { return refuseRestricted(speak: speak) }
        let started = Date()
        let paths = await Task.detached(priority: .userInitiated) { SpotlightClient.paths(matching: query) }.value
        let ms = Int(Date().timeIntervalSince(started) * 1000)
        VoiceLog.log("route", "rules")
        VoiceLog.log("brain", "engine=local model=none first_token_ms=\(ms) done_ms=\(ms)")
        guard let path = SpotlightQuery.pick(paths: paths, query: query) else {
            let missing = "I couldn't find that."
            buddy.idle()
            if let visual = FileFoundDraw.missing() {
                showExplainPlan(visual, speak: speak)
                if speak { say(missing) } else { buddy.showCaption(missing); buddy.hideCaption() }
                buddy.showCaption(visual.boltCaption(at: 0))
            } else if speak {
                say(missing)
            } else {
                buddy.showCaption(missing)
                buddy.hideCaption()
            }
            remember(transcript, missing)
            return TurnResult(spoken: missing)
        }
        NSWorkspace.shared.open(URL(fileURLWithPath: path))
        let name = URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
        let answer = "Opening \(name)."
        buddy.idle()
        if let visual = FileFoundDraw.plan(name: name) {
            showExplainPlan(visual, speak: speak)
            if speak { say(answer) } else { buddy.showCaption(answer); buddy.hideCaption() }
            buddy.showCaption(visual.boltCaption(at: 0))
        } else if speak {
            say(answer)
        } else {
            buddy.showCaption(answer)
            buddy.hideCaption()
        }
        remember(transcript, answer, fromScreen: true) // names a file
        return TurnResult(spoken: answer, actions: ["files \(path)"])
    }

    /// Everything answered without the LLM, in order: local rules (`FastIntent`), the to-do and
    /// brief phrases (`LocalTurns`), then the decision engine (Jev). nil means "LLM".
    private func understand(
        _ transcript: String,
        finalAt: ContinuousClock.Instant,
        speak: Bool,
        preloadedScreenshots: [ScreenShot] = [],
        preloadedTab: TabContext? = nil
    ) async -> TurnResult? {
        if let command = FocusSessionAsk.command(in: transcript) {
            if CLIAccess.turnRestricted { return refuseRestricted(speak: speak) }
            let result = performFocus(command, speak: speak)
            remember(transcript, result.spoken)
            return result
        }
        let fast = FastPath.shared
        if let plan = fast.confirmedPlan(for: transcript) {
            return await perform(plan, engine: "Rules", transcript: transcript, finalAt: finalAt, speak: speak)
        }
        switch fast.rules(transcript) {
        case .hit(let plan, let engine): return await perform(plan, engine: engine, transcript: transcript, finalAt: finalAt, speak: speak)
        case .ask(let question, let engine): return askBack(question, engine: engine, transcript: transcript, speak: speak)
        case .miss: break
        }
        if let result = answerExplainAsk(in: Self.explainAskRoutesGroup1, transcript: transcript, speak: speak) { return result }
        if MeetingAsk.matches(transcript) {
            if CLIAccess.turnRestricted { return refuseRestricted(speak: speak) }
            let result = joinSpokenMeeting(speak: speak)
            remember(transcript, result.spoken)
            return result
        }
        if let body = ReminderAsk.body(in: transcript) {
            if CLIAccess.turnRestricted { return refuseRestricted(speak: speak) }
            let result = addSpokenReminder(body, speak: speak)
            remember(transcript, result.spoken)
            return result
        }
        if let command = KeepAwakeAsk.command(in: transcript) {
            if CLIAccess.turnRestricted { return refuseRestricted(speak: speak) }
            let result = performKeepAwake(command, speak: speak)
            remember(transcript, result.spoken)
            return result
        }
        if let result = answerExplainAskIf(ClockAsk.matches, transcript: transcript, speak: speak, answer: { $0.answerClock(speak: $1) }) { return result }
        if let city = CityTimeAsk.city(in: transcript) {
            let result = answerCityTime(city, speak: speak)
            remember(transcript, result.spoken)
            return result
        }
        if let result = answerExplainAsk(in: Self.explainAskRoutesGroup3, transcript: transcript, speak: speak) { return result }
        if let who = RecordingAsk.who(in: transcript) {
            let result = answerRecording(who, speak: speak)
            remember(transcript, result.spoken)
            return result
        }
        if let result = answerExplainAsk(in: Self.explainAskRoutesGroup4, transcript: transcript, speak: speak) { return result }
        if PrompterAsk.matches(transcript) {
            let result = answerScript(transcript, speak: speak)
            remember(transcript, result.spoken)
            return result
        }
        if let result = answerExplainAsk(in: Self.explainAskRoutesGroup5, transcript: transcript, speak: speak) { return result }
        if ChatCountAsk.matches(transcript) {
            let result = answerChats(transcript, speak: speak)
            remember(transcript, result.spoken)
            return result
        }
        if let result = answerExplainAsk(in: Self.explainAskRoutesGroup6, transcript: transcript, speak: speak) { return result }
        if let answer = PersonaQueries.localAnswer(for: transcript) {
            return speakInstant(answer, transcript: transcript, speak: speak)
        }
        if let memoryReply = handleMemory(transcript, speak: speak) {
            return memoryReply
        }
        if let brainReply = await handleSecondBrain(transcript, speak: speak) {
            return brainReply
        }
        if let watchReply = handleWatch(transcript, speak: speak) {
            return watchReply
        }
        if let routineReply = handleRoutineVoice(transcript, speak: speak) {
            return routineReply
        }
        // To-dos and the daily brief are answered on the Mac, no model call.
        if let local = await LocalTurns.handle(transcript, topBar: notch.topBar) {
            if case .add(let items)? = TodoVoice.parse(transcript) {
                let titles = items.map { TodoQuickAdd.parse($0).title }
                if let plan = TodoListDraw.plan(titles: titles) {
                    showExplainPlan(plan, speak: speak)
                    if speak { say(local) }
                    buddy.showCaption(plan.boltCaption(at: 0))
                    remember(transcript, local)
                    return TurnResult(spoken: local)
                }
            }
            if let kind = TodoVoice.parse(transcript) {
                if case .today = kind, let plan = TodayController.shared.board {
                    return speakToday(plan, local, transcript: transcript, speak: speak)
                }
                if case .brief = kind, let plan = TodayController.shared.board {
                    return speakToday(plan, local, transcript: transcript, speak: speak)
                }
            }
            if let plan = TodoDoneDraw.from(line: local) {
                showExplainPlan(plan, speak: speak)
                if speak { say(local) }
                buddy.showCaption(plan.boltCaption(at: 0))
                remember(transcript, local)
                return TurnResult(spoken: local)
            }
            return speakInstant(local, transcript: transcript, speak: speak)
        }
        let continuingWhiteboard = WhiteboardExplainProtocol.shouldContinueVisualExplain(
            transcript, hasActiveDrawing: WhiteboardExplainPresenter.shared.hasActiveSession
        )
        let refiningVisualize = !continuingWhiteboard
            && VisualizeRouter.shouldRefineActiveScene(
                transcript, hasActiveScene: VisualizePresenter.shared.isVisible
            )
        let screenConceptVisualize = VisualizeRouter.isScreenConceptExplainAsk(transcript)
        let wantsVisualizeStudio = !continuingWhiteboard
            && !VisualizeRouter.prefersDesktopWhiteboard(transcript)
            && (refiningVisualize
                || screenConceptVisualize
                || (!ScreenAwareness.isScreenQuestion(transcript)
                    && !WhiteboardExplainProtocol.isLiveScreenOrWalkthroughAsk(transcript)
                    && (VisualizeRouter.shouldTriggerVisualize(transcript, allowScreenConceptExplain: false)
                        || WhiteboardExplainProtocol.shouldUseVisualExplain(transcript))))
        if wantsVisualizeStudio {
            if let studio = await runVisualizeStudioTurn(
                transcript: transcript,
                speak: speak,
                refining: refiningVisualize,
                wantsScreenCapture: screenConceptVisualize,
                preloadedScreenshots: preloadedScreenshots,
                preloadedTab: preloadedTab
            ) {
                return studio
            }
        }
        if continuingWhiteboard || WhiteboardExplainProtocol.shouldUseVisualExplain(transcript) {
            if let visual = await runVisualExplainTurn(transcript: transcript, speak: speak, continuing: continuingWhiteboard) {
                return visual
            }
        }
        let liveScreenOrWalkthrough = ScreenAwareness.isScreenQuestion(transcript)
            || WhiteboardExplainProtocol.isLiveScreenOrWalkthroughAsk(transcript)
        if !liveScreenOrWalkthrough,
           VoiceVisualExplainRouter.handles(transcript) || ExplainShowcase.plan(for: transcript) != nil {
            let placed = await explainOverlayPlacement(for: transcript)
            if let placed, placed.anchored, let revision = placed.captureRevision {
                return presentExplain(placed.shown(at: revision), transcript: transcript, speak: speak)
            }
            if VoiceVisualExplainRouter.handles(transcript) {
                // Already granted, or nothing. `frontRead` does not prompt.
                let read = await ScreenTextFinder.frontRead()
                let packet = ExplainWalkthroughCaptureShare.admit(explainCaptureOffer(transcript, read: read))
                if let turn = packet.explainTurn {
                    return presentProtocolExplain(turn, transcript: transcript, speak: speak, display: read.display)
                }
            }
            if let placed {
                return presentExplain(placed.conceptual, transcript: transcript, speak: speak)
            }
        }
        if let pointed = await pointSpokenAsk(transcript, speak: speak) {
            return pointed
        }
        if !CLIAccess.turnRestricted,
           DesktopCopilotAgent.shared.settings.enabled,
           let desktopReply = await DesktopCopilotAgent.shared.tryLocalOrPoint(transcript, fromVoice: true) {
            return speakInstant(desktopReply, transcript: transcript, speak: speak)
        }
        // "Ask Scout to ..." goes to that agent, not to command understanding.
        if AgentRouter.route(transcript, agents: AgentStore().profiles()) != nil { return nil }
        guard !Task.isCancelled else { return TurnResult(cancelled: true) }
        switch await fast.engine(transcript) {
        case .hit(let plan, let engine): return await perform(plan, engine: engine, transcript: transcript, finalAt: finalAt, speak: speak)
        case .ask(let question, let engine): return askBack(question, engine: engine, transcript: transcript, speak: speak)
        case .miss: return nil
        }
    }

    /// A browser-agent line. A page that kept changing is drawn; other lines stay spoken.
    func browserSaid(_ text: String) {
        if let visual = PageStaleDraw.from(line: text) {
            showExplainPlan(visual, speak: true)
            say(text)
            buddy.showCaption(visual.boltCaption(at: 0))
        } else if let visual = StepLimitDraw.from(line: text) {
            showExplainPlan(visual, speak: true)
            say(text)
            buddy.showCaption(visual.boltCaption(at: 0))
        } else if let visual = LoopStopDraw.from(line: text) {
            showExplainPlan(visual, speak: true)
            say(text)
            buddy.showCaption(visual.boltCaption(at: 0))
        } else if let visual = UnsureStopDraw.from(line: text) {
            showExplainPlan(visual, speak: true)
            say(text)
            buddy.showCaption(visual.boltCaption(at: 0))
        } else if let visual = StuckDraw.from(line: text) {
            showExplainPlan(visual, speak: true)
            say(text)
            buddy.showCaption(visual.boltCaption(at: 0))
        } else if let visual = SecretFieldDraw.from(line: text) {
            showExplainPlan(visual, speak: true)
            say(text)
            buddy.showCaption(visual.boltCaption(at: 0))
        } else if let visual = NoAIDraw.from(line: text) {
            showExplainPlan(visual, speak: true)
            say(text)
            buddy.showCaption(visual.boltCaption(at: 0))
        } else if let visual = EarlyStopDraw.from(line: text) {
            showExplainPlan(visual, speak: true)
            say(text)
            buddy.showCaption(visual.boltCaption(at: 0))
        } else if let visual = NotReadyDraw.from(line: text) {
            showExplainPlan(visual, speak: true)
            say(text)
            buddy.showCaption(visual.boltCaption(at: 0))
        } else if let visual = AgentOffDraw.from(line: text) {
            showExplainPlan(visual, speak: true)
            say(text)
            buddy.showCaption(visual.boltCaption(at: 0))
        } else if let visual = DeclinedStopDraw.from(line: text) {
            showExplainPlan(visual, speak: true)
            say(text)
            buddy.showCaption(visual.boltCaption(at: 0))
        } else if let visual = BrowserSetupDraw.from(line: text) {
            showExplainPlan(visual, speak: true)
            say(text)
            buddy.showCaption(visual.boltCaption(at: 0))
        } else if let visual = NoGoalDraw.from(line: text) {
            showExplainPlan(visual, speak: true)
            say(text)
            buddy.showCaption(visual.boltCaption(at: 0))
        } else if let visual = UnusableStepsDraw.from(line: text) {
            showExplainPlan(visual, speak: true)
            say(text)
            buddy.showCaption(visual.boltCaption(at: 0))
        } else if let visual = EndpointMissDraw.from(line: text) {
            showExplainPlan(visual, speak: true)
            say(text)
            buddy.showCaption(visual.boltCaption(at: 0))
        } else if let visual = PageListDraw.from(line: text) {
            showExplainPlan(visual, speak: true)
            say(text)
            buddy.showCaption(visual.boltCaption(at: 0))
        } else if let visual = BrowserStoppedDraw.from(line: text) {
            showExplainPlan(visual, speak: true)
            say(text)
            buddy.showCaption(visual.boltCaption(at: 0))
        } else {
            say(text)
        }
    }

    /// The talk shortcut VoiceOver is holding. A pointing hint stays on the notch.
    func keysBlocked(_ text: String) {
        if let visual = VoiceOverDraw.from(line: text) {
            showExplainPlan(visual, speak: true)
            say(text)
            buddy.showCaption(visual.boltCaption(at: 0))
        } else {
            say(text)
        }
    }

    /// A walkthrough line. A finished tour is drawn; step cues stay spoken.
    func walkthroughSaid(_ text: String) {
        if let visual = TourDoneDraw.from(line: text) {
            showExplainPlan(visual, speak: true)
            say(text)
            buddy.showCaption(visual.boltCaption(at: 0))
        } else if let visual = TourStopDraw.from(line: text) {
            showExplainPlan(visual, speak: true)
            say(text)
            buddy.showCaption(visual.boltCaption(at: 0))
        } else {
            say(text)
        }
    }

    /// A model action that failed. Accessibility for Drive is drawn; other lines stay spoken.
    func sayActionProblem(_ problem: String) {
        let spoken = SpokenFailure.line(problem)
        if let visual = DriveAccessDraw.from(line: problem) ?? DriveAccessDraw.from(line: spoken) {
            showExplainPlan(visual, speak: true)
            say(spoken)
            buddy.showCaption(visual.boltCaption(at: 0))
        } else if let visual = LeftAloneDraw.from(line: spoken) {
            showExplainPlan(visual, speak: true)
            say(spoken)
            buddy.showCaption(visual.boltCaption(at: 0))
        } else if let visual = ProjectMissDraw.from(line: spoken) {
            showExplainPlan(visual, speak: true)
            say(spoken)
            buddy.showCaption(visual.boltCaption(at: 0))
        } else if let visual = TourFailDraw.from(line: spoken) {
            showExplainPlan(visual, speak: true)
            say(spoken)
            buddy.showCaption(visual.boltCaption(at: 0))
        } else if let visual = ShellBlockDraw.from(line: spoken) {
            showExplainPlan(visual, speak: true)
            say(spoken)
            buddy.showCaption(visual.boltCaption(at: 0))
        } else if let visual = RunUnclearDraw.from(line: spoken) {
            showExplainPlan(visual, speak: true)
            say(spoken)
            buddy.showCaption(visual.boltCaption(at: 0))
        } else if let visual = LinkMissDraw.from(line: spoken) {
            showExplainPlan(visual, speak: true)
            say(spoken)
            buddy.showCaption(visual.boltCaption(at: 0))
        } else if let visual = StepMissDraw.from(line: spoken) {
            showExplainPlan(visual, speak: true)
            say(spoken)
            buddy.showCaption(visual.boltCaption(at: 0))
        } else if let visual = TypeSkipDraw.from(line: spoken) {
            showExplainPlan(visual, speak: true)
            say(spoken)
            buddy.showCaption(visual.boltCaption(at: 0))
        } else if let visual = SendSkipDraw.from(line: spoken) {
            showExplainPlan(visual, speak: true)
            say(spoken)
            buddy.showCaption(visual.boltCaption(at: 0))
        } else if let visual = BadPlanDraw.from(line: spoken) {
            showExplainPlan(visual, speak: true)
            say(spoken)
            buddy.showCaption(visual.boltCaption(at: 0))
        } else if let visual = TabOpenDraw.from(line: spoken) {
            showExplainPlan(visual, speak: true)
            say(spoken)
            buddy.showCaption(visual.boltCaption(at: 0))
        } else if let visual = ClickLeftDraw.from(line: spoken) {
            showExplainPlan(visual, speak: true)
            say(spoken)
            buddy.showCaption(visual.boltCaption(at: 0))
        } else if let visual = PageUntouchedDraw.from(line: spoken) {
            showExplainPlan(visual, speak: true)
            say(spoken)
            buddy.showCaption(visual.boltCaption(at: 0))
        } else if let visual = TabHistoryDraw.from(line: spoken) {
            showExplainPlan(visual, speak: true)
            say(spoken)
            buddy.showCaption(visual.boltCaption(at: 0))
        } else if let visual = ScreenStaleDraw.from(line: spoken) {
            showExplainPlan(visual, speak: true)
            say(spoken)
            buddy.showCaption(visual.boltCaption(at: 0))
        } else if let visual = ScrollRangeDraw.from(line: spoken) {
            showExplainPlan(visual, speak: true)
            say(spoken)
            buddy.showCaption(visual.boltCaption(at: 0))
        } else if let visual = SwitchReadDraw.from(line: spoken) {
            showExplainPlan(visual, speak: true)
            say(spoken)
            buddy.showCaption(visual.boltCaption(at: 0))
        } else if let visual = KeyUnknownDraw.from(line: spoken) {
            showExplainPlan(visual, speak: true)
            say(spoken)
            buddy.showCaption(visual.boltCaption(at: 0))
        } else if let visual = FindMissDraw.from(line: spoken) {
            showExplainPlan(visual, speak: true)
            say(spoken)
            buddy.showCaption(visual.boltCaption(at: 0))
        } else if let visual = FolderMissDraw.from(line: spoken) {
            showExplainPlan(visual, speak: true)
            say(spoken)
            buddy.showCaption(visual.boltCaption(at: 0))
        } else if let visual = WentAwayDraw.from(line: spoken) {
            showExplainPlan(visual, speak: true)
            say(spoken)
            buddy.showCaption(visual.boltCaption(at: 0))
        } else if let visual = CantDirectDraw.from(line: spoken) {
            showExplainPlan(visual, speak: true)
            say(spoken)
            buddy.showCaption(visual.boltCaption(at: 0))
            } else if let visual = WindowMissDraw.from(line: spoken) {
                showExplainPlan(visual, speak: true)
                say(spoken)
                buddy.showCaption(visual.boltCaption(at: 0))
            } else if let visual = AskLeftDraw.from(line: spoken) {
                showExplainPlan(visual, speak: true)
                say(spoken)
                buddy.showCaption(visual.boltCaption(at: 0))
            } else if let visual = DocumentMissDraw.from(line: spoken) {
                showExplainPlan(visual, speak: true)
                say(spoken)
                buddy.showCaption(visual.boltCaption(at: 0))
            } else if let visual = PageBlockDraw.from(line: spoken) {
                showExplainPlan(visual, speak: true)
                say(spoken)
                buddy.showCaption(visual.boltCaption(at: 0))
            } else if let visual = TabMissDraw.from(line: spoken) {
                showExplainPlan(visual, speak: true)
                say(spoken)
                buddy.showCaption(visual.boltCaption(at: 0))
            } else if let visual = AssistantMissDraw.from(line: spoken) {
                showExplainPlan(visual, speak: true)
                say(spoken)
                buddy.showCaption(visual.boltCaption(at: 0))
            } else if let visual = NoTabDraw.from(line: spoken) {
                showExplainPlan(visual, speak: true)
                say(spoken)
                buddy.showCaption(visual.boltCaption(at: 0))
            } else if let visual = DocumentGoneDraw.from(line: spoken) {
                showExplainPlan(visual, speak: true)
                say(spoken)
                buddy.showCaption(visual.boltCaption(at: 0))
            } else if let visual = PageTargetDraw.from(line: spoken) {
                showExplainPlan(visual, speak: true)
                say(spoken)
                buddy.showCaption(visual.boltCaption(at: 0))
            } else if let visual = NoFieldDraw.from(line: spoken) {
                showExplainPlan(visual, speak: true)
                say(spoken)
                buddy.showCaption(visual.boltCaption(at: 0))
            } else if let visual = ClickOffDraw.from(line: spoken) {
                showExplainPlan(visual, speak: true)
                say(spoken)
                buddy.showCaption(visual.boltCaption(at: 0))
            } else if let visual = ClickMissDraw.from(line: spoken) {
                showExplainPlan(visual, speak: true)
                say(spoken)
                buddy.showCaption(visual.boltCaption(at: 0))
            } else if let visual = ElementMissDraw.from(line: spoken) {
                showExplainPlan(visual, speak: true)
                say(spoken)
                buddy.showCaption(visual.boltCaption(at: 0))
            } else if let visual = ChoiceMissDraw.from(line: spoken) {
                showExplainPlan(visual, speak: true)
                say(spoken)
                buddy.showCaption(visual.boltCaption(at: 0))
            } else if let visual = NotFieldDraw.from(line: spoken) {
                showExplainPlan(visual, speak: true)
                say(spoken)
                buddy.showCaption(visual.boltCaption(at: 0))
            } else if let visual = MissingPieceDraw.from(line: spoken) {
                showExplainPlan(visual, speak: true)
                say(spoken)
                buddy.showCaption(visual.boltCaption(at: 0))
            } else if let visual = FieldMissDraw.from(line: spoken) {
                showExplainPlan(visual, speak: true)
                say(spoken)
                buddy.showCaption(visual.boltCaption(at: 0))
            } else if let visual = DriveBusyDraw.from(line: spoken) {
                showExplainPlan(visual, speak: true)
                say(spoken)
                buddy.showCaption(visual.boltCaption(at: 0))
            } else {
                say(spoken)
            }
    }

    /// Speaks a command-line control refusal and draws Control, then Off.
    func sayControlOff(_ note: String, speak: Bool) {
        if let visual = ControlOffDraw.from(line: note) {
            showExplainPlan(visual, speak: speak)
            if speak { say(note) } else { buddy.showCaption(note); buddy.hideCaption() }
            buddy.showCaption(visual.boltCaption(at: 0))
        } else if speak {
            say(note)
        } else {
            buddy.showCaption(note)
            buddy.hideCaption()
        }
    }

    /// Draws a research failure that is a spoken answer failure, under the pointer.
    /// The caller passes the spoken line. A saved report is not this card.
    func showResearchFailure(_ plan: AnswerFailDraw, line: String, speak: Bool) {
        showExplainPlan(plan, speak: speak)
        if speak { say(line) } else { buddy.showCaption(line); buddy.hideCaption() }
        buddy.showCaption(plan.boltCaption(at: 0))
    }

    /// Draws a research failure that is the missing Claude command-line tool, under the pointer.
    /// The caller passes the spoken line. A spoken answer failure is not this card.
    func showResearchClaudeTool(_ plan: ClaudeToolDraw, line: String, speak: Bool) {
        showExplainPlan(plan, speak: speak)
        if speak { say(line) } else { buddy.showCaption(line); buddy.hideCaption() }
        buddy.showCaption(plan.boltCaption(at: 0))
    }

    /// The card for a shortcut Zeus just saved, refused, or replayed.
    private static func shortcutVisual(transcript: String, spoken: String) -> ShortcutDraw? {
        if spoken == "Done." { return ShortcutDraw.done() }
        guard let parsed = NamedShortcutPhrase.parse(transcript) else { return nil }
        if spoken.hasPrefix("Saved ") {
            return ShortcutDraw.saved(phrase: parsed.phrase, steps: parsed.steps)
        }
        return ShortcutDraw.notSaved(phrase: parsed.phrase)
    }

    private static func projectAppTitle(_ app: FastIntent.ProjectApp) -> String {
        switch app {
        case .vscode: "VS Code"
        case .cursor: "Cursor"
        case .xcode: "Xcode"
        case .finder: "Finder"
        case .terminal: "Terminal"
        }
    }

    /// Runs a fast action. The action starts first; the spoken ack follows in parallel.
    private func perform(_ plan: FastActions.Plan, engine: String, transcript: String,
                         finalAt: ContinuousClock.Instant, speak: Bool) async -> TurnResult {
        if CLIAccess.turnRestricted { return refuseRestricted(speak: speak) }
        let fast = FastPath.shared
        let interval = fast.signposter.beginInterval("fast action", "\(plan.intent.intentLabel, privacy: .public)")
        buddy.idle()
        let problem = await plan.run { [weak self] in
            let elapsed = FastPath.ms(ContinuousClock.now - finalAt)
            fast.signposter.emitEvent("action started", "\(elapsed, format: .fixed(precision: 1), privacy: .public) ms")
            VoiceLog.log("route", "fast via \(engine): \(plan.intent.intentLabel)")
            VoiceLog.log("action", "\(VoiceLog.described(plan.summary)) started \(String(format: "%.0f", elapsed)) ms after the transcript")
            IntelligenceCenter.shared.announce(engine: engine, summary: plan.summary)
            AvatarStatus.shared.flash(.done, for: 1.5)
            if let ack = plan.ack, !ack.isEmpty, let self {
                if case .addEvent(let text) = plan.intent,
                   let parsed = CalendarQuickAdd.parse(text), parsed.hadDate,
                   let visual = CalendarEventDraw.plan(title: parsed.title, when: Self.eventWhen(parsed)) {
                    self.showExplainPlan(visual, speak: speak)
                    if speak { self.say(ack) } else { self.buddy.showCaption(ack); self.buddy.hideCaption() }
                    self.buddy.showCaption(visual.boltCaption(at: 0))
                } else if case .addTodos(let items) = plan.intent,
                          let visual = TodoListDraw.plan(titles: items.map { TodoQuickAdd.parse($0).title }) {
                    self.showExplainPlan(visual, speak: speak)
                    if speak { self.say(ack) } else { self.buddy.showCaption(ack); self.buddy.hideCaption() }
                    self.buddy.showCaption(visual.boltCaption(at: 0))
                } else if case .codeAgent(let tool, let project, let task) = plan.intent,
                          let visual = AgentStartDraw.plan(tool: (tool ?? CodingTool.preferred()).title,
                                                           project: project, task: task) {
                    self.showExplainPlan(visual, speak: speak)
                    if speak { self.say(ack) } else { self.buddy.showCaption(ack); self.buddy.hideCaption() }
                    self.buddy.showCaption(visual.boltCaption(at: 0))
                } else if case .timer(let seconds) = plan.intent, let visual = TimerDraw.plan(seconds: seconds) {
                    self.showExplainPlan(visual, speak: speak)
                    if speak { self.say(ack) } else { self.buddy.showCaption(ack); self.buddy.hideCaption() }
                    self.buddy.showCaption(visual.boltCaption(at: 0))
                } else if case .openProject(let name, let app) = plan.intent,
                          let visual = ProjectOpenDraw.plan(name: name, app: Self.projectAppTitle(app)) {
                    self.showExplainPlan(visual, speak: speak)
                    if speak { self.say(ack) } else { self.buddy.showCaption(ack); self.buddy.hideCaption() }
                    self.buddy.showCaption(visual.boltCaption(at: 0))
                } else if case .openURL(let url) = plan.intent, let visual = SiteOpenDraw.plan(url: url.absoluteString) {
                    self.showExplainPlan(visual, speak: speak)
                    if speak { self.say(ack) } else { self.buddy.showCaption(ack); self.buddy.hideCaption() }
                    self.buddy.showCaption(visual.boltCaption(at: 0))
                } else if case .polyglot(let start) = plan.intent {
                    let visual = TranslationDraw.plan(starting: start)
                    self.showExplainPlan(visual, speak: speak)
                    if speak { self.say(ack) } else { self.buddy.showCaption(ack); self.buddy.hideCaption() }
                    self.buddy.showCaption(visual.boltCaption(at: 0))
                } else if case .openApp = plan.intent, let visual = AppLaunchDraw.from(summary: plan.summary) {
                    self.showExplainPlan(visual, speak: speak)
                    if speak { self.say(ack) } else { self.buddy.showCaption(ack); self.buddy.hideCaption() }
                    self.buddy.showCaption(visual.boltCaption(at: 0))
                } else if case .media(let command) = plan.intent, let visual = MediaDraw.plan(action: command.rawValue) {
                    self.showExplainPlan(visual, speak: speak)
                    if speak { self.say(ack) } else { self.buddy.showCaption(ack); self.buddy.hideCaption() }
                    self.buddy.showCaption(visual.boltCaption(at: 0))
                } else if case .research(let topic, let deep) = plan.intent,
                          !ResearchRunner.shared.isRunning,
                          let visual = ResearchStartDraw.plan(topic: topic, deep: deep) {
                    self.showExplainPlan(visual, speak: speak)
                    if speak { self.say(ack) } else { self.buddy.showCaption(ack); self.buddy.hideCaption() }
                    self.buddy.showCaption(visual.boltCaption(at: 0))
                } else if let visual = AppCloseDraw.from(summary: plan.summary) {
                    self.showExplainPlan(visual, speak: speak)
                    if speak { self.say(ack) } else { self.buddy.showCaption(ack); self.buddy.hideCaption() }
                    self.buddy.showCaption(visual.boltCaption(at: 0))
                } else if case .openTerminal = plan.intent, let visual = TerminalOpenDraw.from(summary: plan.summary) {
                    self.showExplainPlan(visual, speak: speak)
                    if speak { self.say(ack) } else { self.buddy.showCaption(ack); self.buddy.hideCaption() }
                    self.buddy.showCaption(visual.boltCaption(at: 0))
                } else if case .playOnSpotify = plan.intent, let visual = SpotifyPlayDraw.from(summary: plan.summary) {
                    self.showExplainPlan(visual, speak: speak)
                    if speak { self.say(ack) } else { self.buddy.showCaption(ack); self.buddy.hideCaption() }
                    self.buddy.showCaption(visual.boltCaption(at: 0))
                } else if case .beamer = plan.intent, let visual = BeamerDraw.from(summary: plan.summary) {
                    self.showExplainPlan(visual, speak: speak)
                    if speak { self.say(ack) } else { self.buddy.showCaption(ack); self.buddy.hideCaption() }
                    self.buddy.showCaption(visual.boltCaption(at: 0))
                } else if speak {
                    self.say(ack)
                } else {
                    self.buddy.showCaption(ack)
                    self.buddy.hideCaption()
                }
            }
        }
        fast.signposter.endInterval("fast action", interval)
        // QA7 round 10: `plan.ack == nil` means "says nothing, the notch cue is enough" (see
        // `AckLines.rawNeutral`'s `.media`/`.volume`/`.locking` cases) -- `say()` is correctly
        // never called for those below, but this field used to fall back to `plan.summary`
        // ("Play", a bare verb) and report it as if it had been spoken. Report what was actually
        // said, which is nothing.
        var result = TurnResult(spoken: plan.ack ?? "", actions: ["fast \(plan.intent.intentLabel) via \(engine): \(plan.summary)"])
        if problem == nil, case .cancelTimer = plan.intent {
            let visual = TimerDraw.cancelled()
            showExplainPlan(visual, speak: speak)
            buddy.showCaption(visual.boltCaption(at: 0))
        }
        if let problem {
            result.problems.append(problem)
            AvatarStatus.shared.flash(.error, for: 2)
            VoiceLog.logContent("error", problem, prefix: "action problem: ")
            ZeusSound.play(.voiceError)
            let spoken = SpokenFailure.line(problem)
            if let visual = ActionMissDraw.from(line: spoken) {
                showExplainPlan(visual, speak: speak)
                if speak { say(spoken) } else { buddy.showCaption(spoken); buddy.hideCaption() }
                buddy.showCaption(visual.boltCaption(at: 0))
            } else if let visual = VolumeBlockDraw.from(line: spoken) {
                showExplainPlan(visual, speak: speak)
                if speak { say(spoken) } else { buddy.showCaption(spoken); buddy.hideCaption() }
                buddy.showCaption(visual.boltCaption(at: 0))
            } else if let visual = LockFailDraw.from(line: spoken) {
                showExplainPlan(visual, speak: speak)
                if speak { say(spoken) } else { buddy.showCaption(spoken); buddy.hideCaption() }
                buddy.showCaption(visual.boltCaption(at: 0))
            } else if let visual = CalendarAccessDraw.from(line: spoken) {
                showExplainPlan(visual, speak: speak)
                if speak { say(spoken) } else { buddy.showCaption(spoken); buddy.hideCaption() }
                buddy.showCaption(visual.boltCaption(at: 0))
            } else if let visual = CalendarFailDraw.from(line: spoken) {
                showExplainPlan(visual, speak: speak)
                if speak { say(spoken) } else { buddy.showCaption(spoken); buddy.hideCaption() }
                buddy.showCaption(visual.boltCaption(at: 0))
            } else if let visual = ProjectMissDraw.from(line: spoken) {
                showExplainPlan(visual, speak: speak)
                if speak { say(spoken) } else { buddy.showCaption(spoken); buddy.hideCaption() }
                buddy.showCaption(visual.boltCaption(at: 0))
            } else if let visual = TodoMissDraw.from(line: spoken) {
                showExplainPlan(visual, speak: speak)
                if speak { say(spoken) } else { buddy.showCaption(spoken); buddy.hideCaption() }
                buddy.showCaption(visual.boltCaption(at: 0))
            } else if let visual = BeamerMissDraw.from(line: spoken) {
                showExplainPlan(visual, speak: speak)
                if speak { say(spoken) } else { buddy.showCaption(spoken); buddy.hideCaption() }
                buddy.showCaption(visual.boltCaption(at: 0))
            } else if let visual = PolyglotOffDraw.from(line: spoken) {
                showExplainPlan(visual, speak: speak)
                if speak { say(spoken) } else { buddy.showCaption(spoken); buddy.hideCaption() }
                buddy.showCaption(visual.boltCaption(at: 0))
            } else if let visual = SpotifyPressDraw.from(line: spoken) {
                showExplainPlan(visual, speak: speak)
                if speak { say(spoken) } else { buddy.showCaption(spoken); buddy.hideCaption() }
                buddy.showCaption(visual.boltCaption(at: 0))
            } else if let visual = MenuMissDraw.from(line: spoken) {
                showExplainPlan(visual, speak: speak)
                if speak { say(spoken) } else { buddy.showCaption(spoken); buddy.hideCaption() }
                buddy.showCaption(visual.boltCaption(at: 0))
            } else if let visual = NoTimerDraw.from(line: spoken) {
                showExplainPlan(visual, speak: speak)
                if speak { say(spoken) } else { buddy.showCaption(spoken); buddy.hideCaption() }
                buddy.showCaption(visual.boltCaption(at: 0))
            } else if let visual = ResearchBusyDraw.from(line: spoken) {
                showExplainPlan(visual, speak: speak)
                if speak { say(spoken) } else { buddy.showCaption(spoken); buddy.hideCaption() }
                buddy.showCaption(visual.boltCaption(at: 0))
            } else if speak {
                say(spoken)
            } else {
                buddy.showCaption(spoken)
                buddy.hideCaption()
            }
        }
        remember(transcript, plan.ack ?? plan.summary)
        if problem == nil { scheduleFinishChime(for: currentTurn, speak: speak) }
        return result
    }

    static let restrictedNote = "I didn't do that. From the command line I can't capture the screen, run actions or agents, or read or change your memory, notes, reminders and routines. Turn on 'Allow command-line control' in Settings ▸ Privacy."

    /// For a reply whose action tag was refused: the action was not run.
    static let blockedActionNote = "I didn't run that action. Command-line control is off. Turn on 'Allow command-line control' in Settings ▸ Privacy."

    func refuseRestricted(speak: Bool) -> TurnResult {
        VoiceLog.log("action", "refused (command-line control off)")
        buddy.idle()
        let note = Self.restrictedNote
        sayControlOff(note, speak: speak)
        var result = TurnResult(spoken: note)
        result.problems.append(note)
        return result
    }

    /// Not sure which one you meant: ask instead of guessing.
    private func askBack(_ question: String, engine: String, transcript: String, speak: Bool) -> TurnResult {
        VoiceLog.logContent("route", question, prefix: "fast via \(engine) asks: ")
        buddy.idle()
        if let visual = ChoiceDraw.from(question: question) {
            showExplainPlan(visual, speak: speak)
            if speak { say(question) } else { buddy.showCaption(question); buddy.hideCaption() }
            buddy.showCaption(visual.boltCaption(at: 0))
        } else if speak {
            say(question)
        } else {
            buddy.showCaption(question)
            buddy.hideCaption()
        }
        remember(transcript, question)
        return TurnResult(spoken: question)
    }

    /// Screen Recording is an input. This does not request it, and it does not attach pixels.
    private func explainCaptureOffer(_ transcript: String, read: ScreenTextFinder.Read) -> ExplainWalkthroughCaptureShare.Offer {
        let granted = screenPermission()
        let readable = granted && !read.boxes.isEmpty
        let display = read.display.map { frame in
            VoiceVisualDisplayBox(minX: Double(frame.minX), minY: Double(frame.minY),
                                  width: Double(frame.width), height: Double(frame.height))
        }
        return ExplainWalkthroughCaptureShare.Offer(
            flow: .explain,
            utterance: transcript,
            screenRecordingGranted: granted,
            pixelsAuthorized: false,
            showZeusInShare: SettingsStore.shared.bool(ZeusScreenSharePolicy.showInSharingKey),
            captureRevision: readable ? 0 : -1,
            displayID: readable ? "front" : "",
            windowID: readable ? "front" : "",
            words: read.boxes.map { box in
                ExplainWalkthroughCaptureShare.Word(
                    id: box.id,
                    text: box.text,
                    fromZeusSurface: false,
                    box: VoiceVisualWordBox(text: box.text, minX: Double(box.frame.minX), minY: Double(box.frame.minY),
                                            width: Double(box.frame.width), height: Double(box.frame.height))
                )
            },
            wantedTargetID: nil,
            heldRevision: nil,
            display: display
        )
    }

    /// Local tour shots stay only when this look is a current, granted capture. Pixels are not attached.
    private func walkthroughCaptureOffer(title: String, shots: [ScreenShot]) -> ExplainWalkthroughCaptureShare.Offer {
        let granted = screenPermission()
        let readable = granted && !shots.isEmpty
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let utterance = (trimmed.isEmpty || VoiceVisualExplainRouter.handles(trimmed)) ? "how do I continue" : trimmed
        return ExplainWalkthroughCaptureShare.Offer(
            flow: .walkthrough,
            utterance: utterance,
            screenRecordingGranted: granted,
            pixelsAuthorized: false,
            showZeusInShare: SettingsStore.shared.bool(ZeusScreenSharePolicy.showInSharingKey),
            captureRevision: readable ? 0 : -1,
            displayID: readable ? "turn" : "",
            windowID: readable ? "front" : "",
            words: [],
            wantedTargetID: nil,
            heldRevision: nil
        )
    }

    /// Launches Zeus's native Visualize Studio (Metal 3D CAD Engine A or 120Hz 2D Tactile Engine C)
    /// for conceptual, physical, or algorithmic explanations, streaming NDJSON live in under one second
    /// (or opening instant flagship parametric models in < 15 ms) while synchronizing speech with `Speaker`.
    private func runVisualizeStudioTurn(
        transcript: String,
        speak: Bool,
        refining: Bool = false,
        wantsScreenCapture: Bool = false,
        preloadedScreenshots: [ScreenShot] = [],
        preloadedTab: TabContext? = nil
    ) async -> TurnResult? {
        guard !TopBarStyle.isSnapshot else { return nil }
        let activeSceneSummary: String? = (refining && VisualizePresenter.shared.isVisible)
            ? VisualizePresenter.shared.director.scene.contextSummary(stepIndex: VisualizePresenter.shared.director.stepIndex)
            : nil
        let engineOverride: String? = (refining && VisualizePresenter.shared.isVisible)
            ? VisualizeRouter.refinementEngineOverride(
                for: transcript,
                activeEngine: VisualizePresenter.shared.director.scene.header.engine
            )
            : nil

        let taskKind = RouterTask.classify(transcript)
        let restricted = CLIAccess.turnRestricted
        let referencesScreen = wantsScreenCapture || ScreenAwareness.isScreenQuestion(transcript)

        var visualShots: [ScreenShot] = []
        if !restricted, referencesScreen, seeScreenConsent(), screenPermission() {
            if let captured = await screenshotsTask?.value, !captured.isEmpty {
                visualShots = Array(captured.prefix(1))
            } else if !preloadedScreenshots.isEmpty {
                visualShots = Array(preloadedScreenshots.prefix(1))
            }
        }
        var activeTab: TabContext?
        if !restricted, referencesScreen {
            if let tab = await tabTask?.value {
                activeTab = chrome.prepare(tab)
            } else if let preloadedTab {
                activeTab = chrome.prepare(preloadedTab)
            }
        }

        // If the user explicitly asked to explain something on their screen, never hallucinate a diagram
        // when screen access/consent is off or no screen/tab data arrived: fall through to ScreenSightNotice.
        if wantsScreenCapture && visualShots.isEmpty && activeTab == nil {
            return nil
        }

        let frontApp = NSWorkspace.shared.frontmostApplication?.localizedName
        let externalApp: String? = (!restricted && frontApp?.isEmpty == false && frontApp?.localizedCaseInsensitiveContains("Zeus") == false)
            ? frontApp
            : nil
        let windowContext = restricted ? nil : Self.context(controls: false)
        let recentHistory = Array(history.suffix(3))
        let context = VisualizeContext(
            appName: externalApp,
            windowContext: windowContext,
            activeTabTitle: activeTab?.title,
            activeTabURL: activeTab?.url,
            activeTabSelection: activeTab?.selection,
            activeTabExcerpt: activeTab?.extract ?? activeTab?.text,
            recentExchanges: recentHistory.map {
                VisualizeContext.ExchangeSnippet(user: $0.user, assistant: $0.assistant)
            },
            activeSceneSummary: activeSceneSummary,
            hasScreenshot: !visualShots.isEmpty,
            screenReferenced: referencesScreen
        )

        let candidates = engineCandidatesOverride?() ?? RouterSettings.shared.brainEngineCandidates(
            task: taskKind,
            hasAnthropicKey: AnthropicAPIProvider.hasKey,
            claude: brain,
            preferAppClaude: true
        )
        let speaksNow = speak && SettingsStore.shared.bool("voice.speakReplies")
        clearDrawingForNewTurn(preserveWhiteboard: false)
        buddy.idle()

        // A plain "explain how X works" ask with no override, refinement or screenshots becomes a narrated lesson.
        let startsLesson = !refining && engineOverride == nil && visualShots.isEmpty
            && VisualizeRouter.isLessonAsk(transcript)
        let result: VisualizePresenter.PresentationResult
        if startsLesson {
            result = await VisualizePresenter.shared.presentLesson(
                topic: transcript,
                candidates: candidates,
                speaker: speaksNow ? speaker : nil,
                context: context,
                history: recentHistory
            )
        } else {
            result = await VisualizePresenter.shared.presentLive(
                topic: transcript,
                overrideEngine: engineOverride,
                candidates: candidates,
                speaker: speaker,
                speak: speaksNow,
                context: context,
                screenshots: visualShots,
                history: recentHistory
            )
        }
        if result.superseded {
            return TurnResult(cancelled: true)
        }
        guard !Task.isCancelled else {
            // The talk key cancels this turn. A lesson it paused keeps its own stream and survives.
            if !(startsLesson && VisualizePresenter.shared.isLessonActive) {
                VisualizePresenter.shared.stop(hide: false)
            }
            buddy.idle()
            return TurnResult(cancelled: true)
        }
        let spoken = result.spoken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !spoken.isEmpty else { return nil }
        VoiceLog.log("route", "visualize engine=\(result.engine.rawValue) steps=\(result.stepCount) builtin=\(result.usedBuiltin) refined=\(refining) shots=\(visualShots.count)")
        buddy.showCaption(Self.captionTail(spoken))
        buddy.hideCaption()
        remember(transcript, spoken, fromScreen: context.carriesScreenContent)
        // A lesson narrates for a long time after this returns; a finish chime now would be wrong.
        if !startsLesson { scheduleFinishChime(for: currentTurn, speak: speaksNow) }
        return TurnResult(spoken: spoken, actions: [startsLesson ? "visualize.lesson" : "visualize.explain"])
    }

    /// Live HeyClicky-style visual explanation: streams structured NDJSON beats from Zeus's active
    /// brain directly onto `WhiteboardGlassOverlay`, animating each stroke in sync with `Speaker`.
    /// Returns `nil` only when no brain is available or the call fails before producing output.
    private func runVisualExplainTurn(transcript: String, speak: Bool, continuing: Bool = false) async -> TurnResult? {
        guard !TopBarStyle.isSnapshot else { return nil }
        let taskKind = RouterTask.classify(transcript)
        let restricted = CLIAccess.turnRestricted
        let referencesScreen = ScreenAwareness.isScreenQuestion(transcript)
            || BrainTurnPrep.usesFrontContext(transcript: transcript)
        var visualShots: [ScreenShot] = []
        if !restricted, referencesScreen, seeScreenConsent(), screenPermission() {
            if let captured = await screenshotsTask?.value, !captured.isEmpty {
                visualShots = Array(captured.prefix(1))
            }
        }
        let candidates = engineCandidatesOverride?() ?? RouterSettings.shared.brainEngineCandidates(
            task: taskKind,
            hasAnthropicKey: AnthropicAPIProvider.hasKey,
            claude: brain,
            preferAppClaude: true
        )
        let ordered = BrainLatencyBook.shared.ordered(candidates, id: \.id)
        guard !ordered.isEmpty else { return nil }

        let fastSet = Set(FastTier.fastRace(order: ordered.map(\.engine), ollamaWarm: RouterSettings.shared.ollamaHTTPReachable))
        var raced = ordered.filter { fastSet.contains($0.engine) }
        if raced.isEmpty { raced = Array(ordered.prefix(2)) }
        let visualGroups = TalkSightPolicy.raceGroups(ids: raced.map(\.id), carriesImages: !visualShots.isEmpty)
        let visualRaced = raced.filter { visualGroups.primary.contains($0.id) }
        let finalTiers = visualRaced.isEmpty ? raced : visualRaced

        let priorTitle = continuing ? WhiteboardExplainPresenter.shared.activeTitle : nil
        let priorMarks = continuing ? WhiteboardExplainPresenter.shared.activeMarkSummaries() : []
        let screenHint = (restricted || !referencesScreen) ? nil : Self.context(controls: false)
        let system = WhiteboardExplainProtocol.systemPrompt(
            for: transcript,
            screenHint: screenHint,
            continuingTitle: priorTitle,
            existingMarks: priorMarks
        )
        let turnID = currentTurn ?? UUID()
        // Keep axSummary and firstTextBudget nil when no screenshot rides the NDJSON request so API providers
        // send the raw transcript instead of wrapping it with ZeusPrompt's "Use [POINT:none]." suffix.
        let request = BrainRequest(
            turn: turnID,
            transcript: transcript,
            screenshots: visualShots,
            axSummary: nil,
            activeTab: nil,
            history: [],
            systemPrompt: system,
            deep: false,
            firstTextBudget: visualShots.isEmpty ? nil : 18,
            carriesDrawImage: !visualShots.isEmpty,
            screenReason: nil
        )

        let speaksNow = speak && SettingsStore.shared.bool("voice.speakReplies")
        let fallbackTitle = priorTitle ?? String(transcript.prefix(48)).trimmingCharacters(in: .whitespacesAndNewlines)
        var parser = WhiteboardExplainStreamParser(fallbackTitle: fallbackTitle)
        var sessionGen: UInt64?
        var emittedCount = 0
        var winnerID: String?

        let race = FastRaceRun(
            tiers: finalTiers.map { FastRaceRun.Tier(id: $0.id, provider: $0.provider) },
            request: request,
            deepTier: nil,
            deepReason: nil,
            callbacks: FastRaceRun.Callbacks(
                filler: { [weak self] in
                    guard speaksNow, let self, self.currentTurn == turnID else { return }
                    self.buddy.showCaption(continuing ? "Adding that to the sketch..." : "Sketching that out...")
                },
                tierFailed: { id, text in
                    BrainLatencyBook.shared.recordFailure(id)
                    VoiceLog.logContent("route", text, prefix: "visual-explain \(id) failed; detail ")
                },
                firstText: { id, ms in
                    winnerID = id
                    VoiceLog.log("brain", "route=whiteboard-explain engine=\(id) first_token_ms=\(ms)")
                    BrainLatencyBook.shared.record(id, firstTokenMs: Double(ms))
                },
                deliverDeep: { _ in }
            )
        )
        fastRace = race
        defer { if fastRace === race { fastRace = nil } }

        do {
            try await race.run { delta in
                let newBeats = parser.feed(delta)
                for beat in newBeats {
                    let gen: UInt64
                    if let existing = sessionGen {
                        gen = existing
                    } else {
                        clearDrawingForNewTurn(preserveWhiteboard: continuing)
                        buddy.idle()
                        let started = WhiteboardExplainPresenter.shared.beginSession(
                            title: priorTitle ?? parser.title,
                            buddy: buddy,
                            keepExisting: continuing
                        )
                        sessionGen = started
                        gen = started
                    }
                    if !continuing, let beatTitle = beat.title, !beatTitle.isEmpty {
                        WhiteboardExplainPresenter.shared.updateTitle(beatTitle, generation: gen)
                    }
                    WhiteboardExplainPresenter.shared.enqueueBeat(
                        beat,
                        beatIndex: emittedCount,
                        generation: gen,
                        speaker: speaker,
                        buddy: buddy,
                        speak: speaksNow
                    )
                    emittedCount += 1
                }
            }
        } catch {
            if Task.isCancelled {
                if continuing {
                    WhiteboardExplainPresenter.shared.pausePendingForBargeIn()
                } else {
                    WhiteboardExplainPresenter.shared.stop(hideIfEmpty: true)
                }
                buddy.idle()
                return TurnResult(cancelled: true)
            }
            VoiceLog.logContent("route", error.localizedDescription, prefix: "visual-explain race failed: ")
            if emittedCount == 0 {
                return nil
            }
        }

        guard !Task.isCancelled else {
            if continuing {
                WhiteboardExplainPresenter.shared.pausePendingForBargeIn()
            } else {
                WhiteboardExplainPresenter.shared.stop(hideIfEmpty: true)
            }
            buddy.idle()
            return TurnResult(cancelled: true)
        }

        if let plan = parser.finish(), !plan.beats.isEmpty {
            let gen: UInt64
            if let existing = sessionGen {
                gen = existing
            } else {
                clearDrawingForNewTurn(preserveWhiteboard: continuing)
                buddy.idle()
                let started = WhiteboardExplainPresenter.shared.beginSession(
                    title: priorTitle ?? plan.title,
                    buddy: buddy,
                    keepExisting: continuing
                )
                sessionGen = started
                gen = started
            }
            if !continuing {
                WhiteboardExplainPresenter.shared.updateTitle(plan.title, generation: gen)
            }
            if emittedCount < plan.beats.count {
                for index in emittedCount..<plan.beats.count {
                    WhiteboardExplainPresenter.shared.enqueueBeat(
                        plan.beats[index],
                        beatIndex: index,
                        generation: gen,
                        speaker: speaker,
                        buddy: buddy,
                        speak: speaksNow
                    )
                }
            }
            if speaksNow {
                WhiteboardExplainPresenter.shared.scheduleFallbackReveal(
                    beats: plan.beats,
                    generation: gen,
                    speaker: speaker
                )
            }
            let spoken = plan.spokenText
            VoiceLog.log("route", "whiteboard-explain engine=\(winnerID ?? "brain") beats=\(plan.beats.count) continuing=\(continuing)")
            buddy.showCaption(Self.captionTail(spoken))
            buddy.hideCaption()
            remember(transcript, spoken, fromScreen: request.carriesScreenContent)
            scheduleFinishChime(for: currentTurn, speak: speaksNow)
            return TurnResult(spoken: spoken, actions: ["whiteboard.explain"])
        }

        // Model replied with real plain prose instead of JSON: speak that real answer instead of a local stub.
        let cleanedProse = ResponseSanitizer.stripArtifacts(parser.rawText)
            .replacingOccurrences(of: "```json", with: "")
            .replacingOccurrences(of: "```", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanedProse.isEmpty && !cleanedProse.hasPrefix("{") {
            if !continuing { WhiteboardExplainPresenter.shared.stop(hideIfEmpty: true) }
            buddy.idle()
            if speaksNow { say(cleanedProse) }
            buddy.showCaption(Self.captionTail(cleanedProse))
            buddy.hideCaption()
            remember(transcript, cleanedProse, fromScreen: request.carriesScreenContent)
            scheduleFinishChime(for: currentTurn, speak: speaksNow)
            return TurnResult(spoken: cleanedProse)
        }
        return nil
    }

    /// Any explain request: the scene protocol is already built, then speech is queued in the same turn.
    /// The opening beat is on screen when the first line is queued. Later beats appear when that
    /// phrase's audio starts on the speech playback clock. A 0.7s gap is only the silent sketch.
    /// `display` is the frame the granted OCR read used. The overlay is scaled onto that screen.
    private func presentProtocolExplain(_ turn: VoiceVisualExplainTurn, transcript: String, speak: Bool, display: CGRect? = nil) -> TurnResult {
        VoiceLog.log("route", "explain-protocol")
        VoiceLog.log("brain", "engine=\(turn.usedModelDraft ? "draft" : "local") model=none first_token_ms=0 done_ms=0")
        clearDrawingForNewTurn()
        let shot = illustrationShot(on: display)
        let draw = ExplainShowcase.scaled(turn.overlay, toWidth: shot.pixelWidth, toHeight: shot.pixelHeight)
        let token = UUID()
        let ready = presenter.begin(draw, shot: shot, token: token)
        drawActive = ready
        explainBegan = Date()
        explainFrozen = 0
        explainAudioStarts = Array(repeating: nil, count: turn.phrases.count)
        let speaksNow = speak && turn.speaksWhileDrawing && SettingsStore.shared.bool("voice.speakReplies")
        if speaksNow {
            speaker.armExplainCues(turn.phrases.enumerated().map { index, phrase in
                ExplainLine(text: phrase.text, cueID: phrase.id.isEmpty ? "protocol-\(index)" : phrase.id)
            })
        }
        if ready {
            let indexes = Array(Set(draw.marks.map(\.at))).sorted()
            if let first = indexes.first {
                presenter.reveal(sentence: first, token: token)
            }
            explainReveal = Task { @MainActor [weak self] in
                var shown = Set(indexes.prefix(1))
                var sawSpeech = false
                var quietSince: Date?
                while !Task.isCancelled {
                    guard let self else { return }
                    let elapsed = self.explainElapsed(speech: speaksNow)
                    let due = VoiceVisualExplainPlayback.visibleBeats(
                        markIndexes: indexes,
                        phraseCount: turn.phrases.count,
                        audioStarts: self.explainAudioStarts,
                        elapsed: elapsed,
                        speak: speaksNow
                    )
                    for beat in due where shown.insert(beat).inserted {
                        self.presenter.reveal(sentence: beat, token: token)
                    }
                    if indexes.allSatisfy({ shown.contains($0) }) { break }
                    if speaksNow {
                        if self.speaker.isSpeaking || self.explainAudioStarts.contains(where: { $0 != nil }) {
                            sawSpeech = true
                        }
                        if self.speaker.isSpeaking {
                            quietSince = nil
                        } else if sawSpeech {
                            if quietSince == nil { quietSince = Date() }
                            if let quietSince, Date().timeIntervalSince(quietSince) >= 0.2 { break }
                        } else if Date().timeIntervalSince(self.explainBegan) >= max(VoiceVisualExplainPlayback.silentGap, 3.0) {
                            break
                        }
                    }
                    try? await Task.sleep(for: .milliseconds(40))
                }
                guard let self, !Task.isCancelled else { return }
                await self.finishExplainDrawing(token: token, speak: speaksNow)
            }
        }
        if speaksNow {
            for (index, phrase) in turn.phrases.enumerated() {
                speaker.speak(Self.voiced(phrase.text), onStart: { [weak self] in
                    guard let self, index < self.explainAudioStarts.count else { return }
                    let sample = self.speaker.sampleSpeechCues()
                    if self.speaker.drivesSpeechClock, sample.timingAvailable {
                        self.explainAudioStarts[index] = sample.playhead
                    } else {
                        self.explainAudioStarts[index] = Date().timeIntervalSince(self.explainBegan)
                    }
                })
            }
        }
        let spoken = turn.phrases.map(\.text).joined(separator: " ")
        buddy.showCaption(Self.captionTail(spoken))
        buddy.hideCaption()
        remember(transcript, spoken)
        scheduleFinishChime(for: currentTurn, speak: speaksNow)
        return TurnResult(spoken: spoken)
    }

    /// Speaks the explanation and draws it on the display under the pointer, in one turn.
    /// Beat 0 is shown first. The voice lines from `ExplainShowcase.speakDraw` are queued
    /// after that frame, so the narration plays while the pen is already moving. A moving ask
    /// grows the pen, then the upward arrow, then the asked-end card. A still ask draws the box
    /// one side at a time during the first sentence, then the arrow, then the card. Later beats
    /// follow `ExplainBeatSchedule` even when no voice engine starts, so the sequence is not
    /// spoken-only and not painted all at once. No new capture and no model request.
    /// `talk.drawOnScreen` still gates a screenshot sent to an engine. This path does not send one.
    private func presentExplain(_ plan: ExplainShowcase, transcript: String, speak: Bool) -> TurnResult {
        let speakNow = speak && SettingsStore.shared.bool("voice.speakReplies")
        VoiceLog.log("route", "explain-showcase")
        VoiceLog.log("brain", "engine=local model=none first_token_ms=0 done_ms=0")
        clearDrawingForNewTurn()
        let shot = illustrationShot()
        let draw = plan.scaled(toWidth: shot.pixelWidth, toHeight: shot.pixelHeight)
        let token = UUID()
        let surface = presenter
        let ready = surface.begin(draw, shot: shot, token: token)
        drawActive = ready
        explainBegan = Date()
        explainFrozen = 0
        explainAudioStarts = Array(repeating: nil, count: plan.sentences.count)
        if speakNow {
            speaker.armExplainCues(plan.sentences.enumerated().map { index, text in
                ExplainLine(text: text, cueID: "explain-\(index)")
            })
        }
        VoiceLog.log("draw", "explain marks=\(draw.marks.count) pen=\(plan.stroke.count) display=\(Int(shot.displayFrame.width))x\(Int(shot.displayFrame.height))")
        // Leave listening before the pen flies. idle() clears a flight, so it has to run first.
        buddy.idle()
        if plan.travels, ready {
            showPen(plan.penFrame(at: 0), shot: shot, token: token, label: plan.caption(forBeat: plan.penFrame(at: 0)?.beat ?? 0))
            explainReveal = Task { @MainActor [weak self] in
                var shown = plan.penFrame(at: 0)?.pointCount ?? 0
                var shownBeat = plan.penFrame(at: 0)?.beat ?? -1
                while !Task.isCancelled {
                    guard let self else { return }
                    let elapsed = self.explainElapsed(speech: speakNow)
                    guard let frame = plan.penFrame(at: elapsed, audioStarts: self.explainAudioStarts) else { return }
                    if frame.pointCount != shown || frame.beat != shownBeat {
                        shown = frame.pointCount
                        shownBeat = frame.beat
                        self.showPen(frame, shot: shot, token: token, label: plan.caption(forBeat: frame.beat))
                    }
                    if frame.finished { break }
                    if speakNow, self.speaker.drivesSpeechClock, !self.speaker.isSpeaking {
                        if let final = plan.penFrame(at: 1_000_000, audioStarts: self.explainAudioStarts) {
                            self.showPen(final, shot: shot, token: token, label: plan.caption(forBeat: final.beat))
                        }
                        break
                    }
                    try? await Task.sleep(for: .milliseconds(40))
                }
                guard let self, !Task.isCancelled else { return }
                await self.finishExplainDrawing(token: token, speak: speakNow)
            }
        } else if ready, plan.builtFrame(at: 0) != nil {
            showBuilt(plan.builtFrame(at: 0), shot: shot, token: token, caption: plan.boltCaption(at: 0))
            flyGuide(plan, at: 0, shot: shot, label: plan.boltCaption(at: 0))
            explainReveal = Task { @MainActor [weak self] in
                var ink = plan.builtInkCount(at: 0)
                var beats = plan.schedule.revealed(at: 0).count
                while !Task.isCancelled {
                    guard let self else { return }
                    let elapsed = self.explainElapsed(speech: speakNow)
                    let shownBeats = plan.schedule.revealed(at: elapsed).count
                    let count = plan.builtInkCount(at: elapsed)
                    if count != ink || shownBeats != beats {
                        let beatChanged = shownBeats != beats
                        ink = count
                        beats = shownBeats
                        self.showBuilt(plan.builtFrame(at: elapsed), shot: shot, token: token, caption: plan.boltCaption(at: elapsed))
                        if beatChanged {
                            self.flyGuide(plan, at: elapsed, shot: shot, label: plan.boltCaption(at: elapsed))
                        }
                    }
                    if shownBeats >= plan.schedule.indexes.count { break }
                    if speakNow, self.speaker.drivesSpeechClock, !self.speaker.isSpeaking {
                        self.showBuilt(plan.builtFrame(at: 1_000_000), shot: shot, token: token, caption: plan.boltCaption(at: 1_000_000))
                        self.flyGuide(plan, at: 1_000_000, shot: shot, label: plan.boltCaption(at: 1_000_000))
                        break
                    }
                    try? await Task.sleep(for: .milliseconds(40))
                }
                guard let self, !Task.isCancelled else { return }
                await self.finishExplainDrawing(token: token, speak: speakNow)
            }
        } else if ready {
            let beats = plan.schedule.indexes
            if let first = beats.first { surface.reveal(sentence: first, token: token) }
            flyGuide(plan, at: 0, shot: shot, label: plan.boltCaption(at: 0))
            explainReveal = Task { @MainActor [weak self] in
                for (offset, beat) in beats.dropFirst().enumerated() {
                    let target = Double(offset + 1) * ExplainBeatSchedule.gap
                    if speakNow, self?.speaker.drivesSpeechClock == true {
                        while !Task.isCancelled {
                            guard let self else { return }
                            let elapsed = self.explainElapsed(speech: true)
                            if elapsed >= target { break }
                            if !self.speaker.isSpeaking, elapsed + 0.000_001 < target { break }
                            try? await Task.sleep(for: .milliseconds(40))
                        }
                    } else {
                        try? await Task.sleep(for: .seconds(ExplainBeatSchedule.gap))
                    }
                    guard !Task.isCancelled else { return }
                    let elapsed = self?.explainElapsed(speech: speakNow) ?? target
                    self?.presenter.reveal(sentence: beat, token: token)
                    self?.flyGuide(plan, at: elapsed, shot: shot, label: plan.boltCaption(at: elapsed))
                }
                guard let self, !Task.isCancelled else { return }
                await self.finishExplainDrawing(token: token, speak: speakNow)
            }
        }
        let narration = plan.speakDraw(speakReplies: speakNow)
        if let narration, narration.speaksWhileDrawing {
            for (index, sentence) in narration.lines.enumerated() {
                speaker.speak(Self.voiced(sentence), onStart: { [weak self] in
                    guard let self, index < self.explainAudioStarts.count else { return }
                    let sample = self.speaker.sampleSpeechCues()
                    if self.speaker.drivesSpeechClock, sample.timingAvailable {
                        self.explainAudioStarts[index] = sample.playhead
                    } else {
                        self.explainAudioStarts[index] = Date().timeIntervalSince(self.explainBegan)
                    }
                })
            }
        }
        let spoken = plan.explanation
        buddy.showCaption(Self.captionTail(spoken))
        buddy.hideCaption()
        remember(transcript, spoken)
        scheduleFinishChime(for: currentTurn, speak: speakNow)
        return TurnResult(spoken: spoken)
    }

    /// Media time while speech is driving the drawing. A silent explain keeps the phrase-gap schedule.
    func explainElapsed(speech: Bool) -> Double {
        guard speech, speaker.drivesSpeechClock else {
            return Date().timeIntervalSince(explainBegan)
        }
        let sample = speaker.sampleSpeechCues()
        let choice = SpeechDrawClock.choose(playhead: sample.playhead, state: sample.state,
                                             timingAvailable: sample.timingAvailable, speechEnabled: true, frozen: explainFrozen)
        if choice.usePhraseSchedule {
            return Date().timeIntervalSince(explainBegan)
        }
        if !choice.frozen { explainFrozen = choice.elapsed }
        return choice.frozen ? explainFrozen : choice.elapsed
    }

    /// The marks stay up through the last spoken sentence, then the presenter keeps them a few seconds.
    /// Also clears the bolt caption / pointing chrome so "Playing" (and other task words) do not stick
    /// beside Zeus after the answer is done, especially when Always On (bolt in notch) is off.
    func finishExplainDrawing(token: UUID, speak: Bool) async {
        if speak {
            while speaker.isSpeaking {
                if Task.isCancelled { return }
                try? await Task.sleep(for: .milliseconds(80))
            }
        }
        presenter.answerFinished(token: token)
        let alwaysOn = AvatarStatus.shared.alwaysInNotch
        let finish = PostTaskStatusClear.explainFinish(
            alwaysOn: alwaysOn,
            listening: listening,
            conversationActive: wakeConversationActive,
            activity: buddy.postTaskActivity()
        )
        if let delay = finish.hideCaptionAfter {
            buddy.hideCaption(after: delay)
        }
        if finish.idleNow {
            buddy.idle()
        } else if PostTaskStatusClear.shouldArmStuckChromeDismiss(
            alwaysOn: alwaysOn,
            listening: listening,
            conversationActive: wakeConversationActive
        ) {
            onStuckChrome()
        }
    }

    private func flyGuide(_ plan: ExplainShowcase, at elapsed: TimeInterval, shot: ScreenShot, label: String) {
        guard let bolt = plan.guideBolt(at: elapsed) else { return }
        buddy.flight(to: boltScreen(bolt, shot: shot), label: label)
    }

    private func showBuilt(_ draw: TalkDraw?, shot: ScreenShot, token: UUID, caption: String) {
        guard let draw else { return }
        let captioned = ExplainShowcase.withSpokenCaption(draw, caption: caption)
        let scaled = ExplainShowcase.scaled(captioned, toWidth: shot.pixelWidth, toHeight: shot.pixelHeight)
        guard presenter.showFrame(scaled, token: token) else {
            if presenter.penShouldStop(token) {
                buddy.idle()
                explainReveal?.cancel()
            }
            return
        }
    }

    private func showPen(_ frame: ExplainPenFrame?, shot: ScreenShot, token: UUID, label: String) {
        guard let frame else { return }
        let captioned = ExplainShowcase.withSpokenCaption(frame.draw, caption: label)
        let scaled = ExplainShowcase.scaled(captioned, toWidth: shot.pixelWidth, toHeight: shot.pixelHeight)
        guard presenter.showFrame(scaled, token: token) else {
            if presenter.penShouldStop(token) {
                buddy.idle()
                explainReveal?.cancel()
            }
            return
        }
        let bolt = boltScreen(frame.bolt, shot: shot)
        buddy.flight(to: bolt, label: label)
    }

    /// Canvas point to AppKit global point on the shot's display. Y flips to the bottom-left origin.
    func boltScreen(_ point: TalkDraw.Point, shot: ScreenShot) -> CGPoint {
        let px = point.x * Double(shot.pixelWidth) / ExplainShowcase.canvasWidth
        let py = point.y * Double(shot.pixelHeight) / ExplainShowcase.canvasHeight
        let scaleX = max(Double(shot.pixelWidth) / Double(shot.displayFrame.width), 0.001)
        let scaleY = max(Double(shot.pixelHeight) / Double(shot.displayFrame.height), 0.001)
        return CGPoint(x: shot.displayFrame.minX + px / scaleX, y: shot.displayFrame.maxY - py / scaleY)
    }

    /// The display under the pointer, else the main display. The frame is the one
    /// `TalkVisualPresenter` matches, so the marks land on that screen. JPEG bytes stay empty.
    /// `on` keeps a granted OCR read on the display it measured, even if the pointer has since moved.
    func illustrationShot(on measured: CGRect? = nil) -> ScreenShot {
        let screens = NSScreen.screens
        let pointer = NSEvent.mouseLocation
        let matched = measured.flatMap { target in
            screens.first { screen in
                let frame = screen.frame
                return abs(frame.minX - target.minX) < 1 && abs(frame.minY - target.minY) < 1
                    && abs(frame.width - target.width) < 1 && abs(frame.height - target.height) < 1
            }
        }
        let chosen = matched ?? screens.first { $0.frame.contains(pointer) } ?? NSScreen.main ?? screens.first
        let frame = chosen?.frame ?? CGRect(x: 0, y: 0, width: CGFloat(ExplainShowcase.canvasWidth), height: CGFloat(ExplainShowcase.canvasHeight))
        let scale = Double(chosen?.backingScaleFactor ?? 1)
        let pixels = VisualFlight.pixelSize(width: Double(frame.width), height: Double(frame.height), scale: scale)
        return ScreenShot(jpegData: Data(), label: "illustration canvas", pixelWidth: pixels.width, pixelHeight: pixels.height, displayFrame: frame)
    }

    func remember(_ user: String, _ assistant: String, fromScreen: Bool = false) {
        // A restricted command-line turn leaves no trace for a later turn to read.
        guard !CLIAccess.turnRestricted else { return }
        history.append(Exchange(user: user, assistant: assistant, fromScreen: fromScreen))
        if history.count > 10 { history.removeFirst(history.count - 10) }
    }

    private func handleSecondBrain(_ transcript: String, speak: Bool) async -> TurnResult? {
        guard let topic = BrainRecall.topic(from: transcript), let vault = connectedBrainVault() else { return nil }
        let answer: String? = await Task.detached(priority: .userInitiated) {
            guard SecondBrain.looksLikeVault(vault) else { return nil }
            return BrainRecall.spokenAnswer(vault: vault, topic: topic)
        }.value
        guard !Task.isCancelled, let answer else { return nil }
        VoiceLog.log("route", "second-brain")
        if let plan = VaultMissDraw.from(line: answer) {
            buddy.idle()
            showExplainPlan(plan, speak: speak)
            if speak { say(answer) }
            buddy.showCaption(plan.boltCaption(at: 0))
            remember(transcript, answer, fromScreen: true) // quotes notes
            return TurnResult(spoken: answer)
        }
        return speakInstant(answer, transcript: transcript, speak: speak)
    }

    private func connectedBrainVault() -> URL? {
        if let path = TodoController.shared.connection?.source.path {
            return URL(fileURLWithPath: path)
        }
        if let env = ProcessInfo.processInfo.environment["ZEUS_BRAIN_FIXTURE"], !env.isEmpty {
            return URL(fileURLWithPath: env)
        }
        return BrainToday.defaultRoot()
    }

    private func handleMemory(_ transcript: String, speak: Bool) -> TurnResult? {
        guard let cmd = UserMemoryCommands.parse(transcript) else { return nil }
        let persistence = memoryPersistence
        var reply: String
        var shown: MemoryKeptDraw?
        var pendingFact: String?
        // Logged instead of the reply: the reply can quote stored personal memories.
        var logOutcome = "handled"
        do {
            // A file that can't be read is never treated as empty: nothing is changed or saved.
            var store = try persistence.loadChecked()
            var changed = false
            switch cmd.kind {
            case .remember(let text):
                switch store.rememberRule(text) {
                case .storedRule, .storedFact:
                    reply = "Got it. I'll remember that."
                    changed = true
                    pendingFact = text
                case .rejectedSensitive:
                    reply = "I can't store sensitive things like that."
                    shown = MemoryKeptDraw.refused()
                case .rejectedScreenSource:
                    reply = "I only remember what you tell me, not what's on screen."
                    shown = MemoryKeptDraw.refused()
                }
            case .forget(let phrase):
                // "that" alone is the bare command; a named phrase never reaches here as "that".
                let outcome: UserMemoryStore.ForgetOutcome = phrase == "that"
                    ? .removed(store.forgetNewest()) : store.forgetOne(matching: phrase)
                switch outcome {
                case .removed(let removed):
                    reply = removed == 0 ? "I didn't find that." : "Forgot one item."
                    changed = removed > 0
                    logOutcome = removed == 0 ? "forget: none found" : "forget: removed \(removed)"
                case .needsChoice(let candidates):
                    // Never bulk-delete: list what matched and ask which one.
                    let listed = candidates.prefix(4).map { "\"\($0)\"" }.joined(separator: ", ")
                    reply = "That matches \(candidates.count) things: \(listed). Which one should I forget? Say it more exactly."
                    logOutcome = "forget: needs choice, \(candidates.count) matches"
                }
            }
            if changed {
                do { try persistence.save(store) } catch {
                    VoiceLog.logContent("error", error.localizedDescription, prefix: "memory save: ")
                    reply = "I couldn't save that, so nothing changed."
                    pendingFact = nil
                    shown = nil
                    logOutcome = "save failed"
                }
            }
        } catch {
            VoiceLog.logContent("error", error.localizedDescription, prefix: "memory load: ")
            reply = "I can't read my memory file, so I left it alone."
            logOutcome = "load failed"
        }
        VoiceLog.log("memory", logOutcome)
        if let pendingFact, let kept = MemoryKeptDraw.plan(fact: pendingFact) { shown = kept }
        buddy.idle()
        if let unchanged = MemoryUnchangedDraw.from(line: reply) {
            showExplainPlan(unchanged, speak: speak)
            if speak { say(reply) } else { buddy.showCaption(reply); buddy.hideCaption() }
            buddy.showCaption(unchanged.boltCaption(at: 0))
        } else if let unread = MemoryUnreadDraw.from(line: reply) {
            showExplainPlan(unread, speak: speak)
            if speak { say(reply) } else { buddy.showCaption(reply); buddy.hideCaption() }
            buddy.showCaption(unread.boltCaption(at: 0))
        } else if let ask = ForgetAskDraw.from(line: reply) {
            showExplainPlan(ask, speak: speak)
            if speak { say(reply) } else { buddy.showCaption(reply); buddy.hideCaption() }
            buddy.showCaption(ask.boltCaption(at: 0))
        } else if let missed = ForgetMissDraw.from(line: reply) {
            showExplainPlan(missed, speak: speak)
            if speak { say(reply) } else { buddy.showCaption(reply); buddy.hideCaption() }
            buddy.showCaption(missed.boltCaption(at: 0))
        } else if let forgot = ForgotDraw.from(line: reply) {
            showExplainPlan(forgot, speak: speak)
            if speak { say(reply) } else { buddy.showCaption(reply); buddy.hideCaption() }
            buddy.showCaption(forgot.boltCaption(at: 0))
        } else {
            if let shown { showExplainPlan(shown, speak: speak) }
            if speak { say(reply) } else { buddy.showCaption(reply); buddy.hideCaption() }
            if let shown { buddy.showCaption(shown.boltCaption(at: 0)) }
        }
        remember(transcript, reply)
        return TurnResult(spoken: reply)
    }

    private static func watchWait(_ watch: ZeusWatch) -> String {
        switch watch.trigger {
        case .shellTest: "Build finishes"
        case .windowShows: "Appears"
        case .windowGone: "Goes away"
        }
    }

    /// Draws a watch on the display under the pointer. The caller speaks the full line.
    /// Stopping names no target. The shell test stays off the card.
    func showWatch(_ plan: WatchDraw, reply: String, speak: Bool) {
        showExplainPlan(plan, line: reply, speak: speak, hideCaptionWhenSilent: true)
    }

    private func handleWatch(_ transcript: String, speak: Bool) -> TurnResult? {
        if transcript.lowercased().contains("stop watching") {
            ZeusWatchRunner.shared.stopAll()
            let reply = "Stopped watching."
            buddy.idle()
            showWatch(WatchDraw.stopped(), reply: reply, speak: speak)
            return TurnResult(spoken: reply)
        }
        guard let watch = ZeusWatchVoice.parse(transcript) else { return nil }
        if CLIAccess.turnRestricted { return refuseRestricted(speak: speak) }
        ZeusWatchRunner.shared.startWatch(watch)
        let reply = "I'll watch for that."
        buddy.idle()
        if let plan = WatchDraw.plan(label: watch.label, waiting: Self.watchWait(watch)) {
            showWatch(plan, reply: reply, speak: speak)
        } else if speak {
            say(reply)
        } else {
            buddy.showCaption(reply)
            buddy.hideCaption()
        }
        return TurnResult(spoken: reply)
    }

    private func handleRoutineVoice(_ transcript: String, speak: Bool) -> TurnResult? {
        guard let parsed = RoutineVoiceParse.parse(transcript) else { return nil }
        if CLIAccess.turnRestricted { return refuseRestricted(speak: speak) }
        let routine = Routine(name: parsed.name, prompt: parsed.prompt, schedule: parsed.schedule, engine: Routine.voiceDefaultEngine)
        RoutineRunner.shared.add(routine)
        let reply = "Routine saved."
        buddy.idle()
        let when = RoutineSavedDraw.whenLine(daily: parsed.schedule.days == .daily, hour: parsed.schedule.hour,
                                             minute: parsed.schedule.minute)
        if let plan = RoutineSavedDraw.plan(name: parsed.name, when: when) {
            showExplainPlan(plan, speak: speak)
            if speak { say(reply) } else { buddy.showCaption(reply); buddy.hideCaption() }
            buddy.showCaption(plan.boltCaption(at: 0))
        } else if speak {
            say(reply)
        } else {
            buddy.showCaption(reply)
            buddy.hideCaption()
        }
        return TurnResult(spoken: reply)
    }

    func runTurn(transcript: String, screenshots: [ScreenShot], activeTab: TabContext?, turn: UUID,
                         deep: Bool, speak: Bool, awaitActions: Bool,
                         replay: (id: String, events: AsyncThrowingStream<BrainEvent, Error>)? = nil,
                         pageText: Bool = false,
                         // The speculative run behind `replay` was started before the screenshots and the draw prompt
                         // were in hand, so its answer never draws (its coordinates would mean nothing).
                         replaySawScreen: Bool = false,
                         forceSeeScreen: Bool = false,
                         allowLazyCapture: Bool = true,
                         // What the person said, when `transcript` also carries text the app added.
                         personWords: String? = nil) async -> TurnResult {
        let said = personWords ?? transcript
        // Named agents: "ask Scout to ...", "Scribe, ...". Each has its own persona and memory.
        let route = AgentRouter.route(transcript, agents: agentStore.profiles())
        if let route, let note = route.remember {
            if AgentNoteDraw.hides(note) {
                let reply = "I can't store that."
                buddy.idle()
                if let visual = AgentNoteDraw.refused(agent: route.agent.name) {
                    showExplainPlan(visual, speak: speak)
                    if speak { say(reply) } else { buddy.showCaption(reply); buddy.hideCaption() }
                    buddy.showCaption(visual.boltCaption(at: 0))
                } else if speak {
                    say(reply)
                } else {
                    buddy.showCaption(reply)
                    buddy.hideCaption()
                }
                return TurnResult(spoken: reply)
            }
            var memory = agentStore.memory(for: route.agent)
            memory.remember(note, pinned: true)
            try? agentStore.save(memory, for: route.agent)
            let reply = "\(route.agent.name) will remember that."
            NSLog("[ZEUS] agent %@: pinned note (%d notes)", route.agent.name, memory.notes.count)
            buddy.idle()
            if let visual = AgentNoteDraw.plan(agent: route.agent.name, note: note) {
                showExplainPlan(visual, speak: speak)
                if speak { say(reply) } else { buddy.showCaption(reply); buddy.hideCaption() }
                buddy.showCaption(visual.boltCaption(at: 0))
            } else if speak {
                say(reply)
            } else {
                buddy.showCaption(reply)
                buddy.hideCaption()
            }
            return TurnResult(spoken: reply)
        }
        VoiceLog.log("route", "brain (LLM)\(route.map { ", agent \($0.agent.name)" } ?? "")")
        // No network or process work before the engines start: the Ollama check runs at key press and the
        // launch warm-up never blocks a turn (both used to wait here, ahead of the first token).
        VoiceAnswerLatency.beginTurn()
        var system = ZeusPrompt.system
        let spokenTranscript = route?.request ?? transcript
        // A CLI turn without 'Allow command-line control': no screen, no window text, no actions.
        let restricted = CLIAccess.turnRestricted
        let includeFront = !restricted && BrainTurnPrep.usesFrontContext(transcript: spokenTranscript)
        // Single AX walk per turn, keeping controls alongside Chrome activeTab and including Quartz bounds for grounding.
        let axSummary = includeFront ? Self.context(controls: true, includeFrames: true) : nil
        let awareness = ScreenAwareness.plan(transcript: spokenTranscript,
                                             axSummary: axSummary,
                                             tab: activeTab)
        if pageText {
            system += "\n\nAnswer from the page text you were given. Do not use a screenshot."
        } else if !awareness.promptPrefix.isEmpty {
            system += "\n\n" + awareness.promptPrefix
            NSLog("[ZEUS] screen awareness: axTokens=%d preferPixels=%@", awareness.axTokenEstimate, awareness.preferPixels ? "yes" : "no")
        }
        // The owner's memory and earlier turns never enter a restricted prompt.
        let memoryBlock = restricted ? "" : memoryPersistence.load().promptBlock(for: transcript)
        if !memoryBlock.isEmpty { system += "\n\n" + memoryBlock }
        var shots = restricted ? [] : screenshots
        var attemptedLiveCapture = false
        if allowLazyCapture, !restricted, !pageText, awareness.needsCapture, shots.isEmpty {
            guard !Task.isCancelled else { return TurnResult(cancelled: true) }
            attemptedLiveCapture = seams.warmsOnPress
            shots = await seams.captureScreens()
            guard !Task.isCancelled else { return TurnResult(cancelled: true) }
        }
        // Seeing the screen sends one image per display to the image-capable provider and keeps pixels even when window
        // text exists. Drawing marks is a separate consent: it cuts the request to the cursor display.
        let seeScreen = forceSeeScreen || seeScreenConsent(), drawConsented = drawConsent()
        let sight = TalkSightPolicy.plan(
            seeScreen: seeScreen, drawConsent: drawConsented, restricted: restricted, pageRoute: pageText,
            textAnswersIt: awareness.preferPixels == false && !awareness.promptPrefix.isEmpty, captured: shots)
        shots = sight.kept
        let drawing = sight.drawing
        if drawing {
            system += "\n\n" + ZeusPrompt.drawInstructions()
        }
        // Only the brain request is cut to one display; POINT screenN tags and the drive and walkthrough actions keep every capture.
        let requestShots = sight.request
        var screenReason: ScreenSightReason?
        var owesSightNotice = false
        if requestShots.isEmpty {
            if shots.isEmpty {
                let deniedByCapture = (attemptedLiveCapture || (allowLazyCapture && seams.warmsOnPress)) && ScreenCapture.lastPermissionDenied
                let granted = screenPermission() && !deniedByCapture
                screenReason = granted ? .notCaptured : .permissionOff
                let wantsNotice = drawConsented || forceSeeScreen || ScreenAwareness.needsVisualSightNotice(transcript: spokenTranscript)
                owesSightNotice = !granted && !restricted && !pageText && (seeScreen || drawConsented) && wantsNotice
            } else {
                screenReason = .turnedOff // captured for POINT and drive, but seeing and drawing are both off
            }
        }
        let drawToken = UUID()
        var carriesAgentMemory = false
        if let route {
            let memory = agentStore.memory(for: route.agent)
            carriesAgentMemory = !memory.promptBlock.isEmpty
            system += "\n\n" + AgentRouter.preamble(route.agent, memory: memory)
            NSLog("[ZEUS] agent %@: routed turn", route.agent.name)
        }
        var result = TurnResult()
        let request = BrainRequest(
            turn: turn,
            transcript: route?.request ?? transcript,
            screenshots: requestShots,
            axSummary: axSummary,
            activeTab: activeTab,
            history: restricted ? [] : history,
            systemPrompt: system,
            deep: deep,
            carriesDrawImage: sight.sendsImages,
            screenReason: screenReason,
            // Page text in the words, a screen reading in the instructions, or an agent's private memory: none of it
            // goes to a CLI that keeps its tools.
            carriesScreenContent: pageText || !awareness.promptPrefix.isEmpty || carriesAgentMemory,
            isolated: restricted
        )
        turnObserver?(TurnObservation(request: request, preferAppClaude: sight.sendsImages, shots: shots))

        var parser = ZeusTagStreamParser()
        var splitter = SentenceSplitter()
        var spoken = ""
        var pointed = false
        var startedSpeaking = false
        var actionTasks: [Task<String?, Never>] = []
        // QA7 round 10: a degraded fallback brain leaked invented bracket tags, raw terminal
        // control codes and a hallucinated continuation of the conversation straight into speech
        // (see `ResponseSanitizer`'s own doc comment). Once a hallucinated turn is found, every
        // later chunk of this same reply is the model talking to itself, not to Tony.
        var haltedForHallucination = false
        let releasedAt = turnReleasedAt ?? .now
        turnReleasedAt = nil
        var timingFirstToken: Int?
        func msSinceRelease() -> Int {
            let d = ContinuousClock.now - releasedAt
            return max(0, Int(d.components.seconds) * 1000 + Int(d.components.attoseconds / 1_000_000_000_000_000))
        }
        let personaSentenceLimit = PersonaReplyClamp.maxSentences(transcript: transcript, personality: ZeusPersonality.current())
        var spokenSentenceCount = 0
        var haltedForPersonaLimit = false
        var blockedByRestriction = false
        var winnerID: String?
        var drawBegun = false
        var actionStarted = false
        var fillerGate = TurnFillerGate()

        func handle(_ output: ZeusTagStreamParser.Output) {
            switch output {
            case .tag(.point(let target?)):
                if let point = globalPoint(x: target.x, y: target.y, screen: target.screen, in: shots) {
                    buddy.point(to: point, label: Self.pointLabel(target.label, fallback: "right here"))
                    pointed = true
                }
            case .tag(.highlight(let area)):
                if let ring = PresentPointMapping.screenRect(x: area.x, y: area.y, width: area.width, height: area.height,
                                                             screen: area.screen, in: shots) {
                    buddy.point(to: CGPoint(x: ring.midX, y: ring.midY),
                                label: Self.pointLabel(area.label, fallback: "this area"), ring: ring)
                    pointed = true
                }
            case .tag(.action(let action)):
                actionStarted = true
                if restricted {
                    // Refused at the boundary: nothing is run, and the reply says so.
                    blockedByRestriction = true
                    VoiceLog.log("action", "tag \(action.kind) refused (command-line control off)")
                    break
                }
                // Runs alongside the spoken reply; a failure is said once the reply is done.
                result.actions.append(String(describing: action))
                VoiceLog.log("action", "tag \(action.kind)")
                AvatarStatus.shared.flash(Self.avatarState(for: action.kind), for: 3)
                let task: Task<String?, Never>
                switch action.kind {
                case .macDrive:
                    let plan = DrivePlan.parse(action.payload)
                    task = Task { @MainActor in
                        guard let plan else { return "That plan didn't make sense, so I left it." }
                        return await DriveController.shared.perform(plan, screenshots: shots)
                    }
                case .browserAgent:
                    // Runs on its own, step by step, with its notch card; it speaks the result.
                    let goal = action.payload["goal"]?.stringValue ?? ""
                    task = Task { @MainActor in
                        let runner = BrowserAgentRunner.shared
                        guard !runner.isRunning else { return "I'm already working on a web task. Say stop or press Esc to end it first." }
                        Task { @MainActor in _ = await runner.start(goal: goal, speak: speak, fromModel: true, personWords: said) }
                        return nil
                    }
                case .terminalAgent, .terminalOpen, .terminalRun, .research:
                    // Terminal sessions, shell commands (approval card when risky) and research reports.
                    let command = CodeCommand(action)
                    task = Task { @MainActor in
                        guard let command else { return "I couldn't tell what to run, so I left it." }
                        let outcome = await CodeActions.shared.perform(command, speak: speak, fromModel: true)
                        return outcome.ok ? nil : outcome.message
                    }
                case .macWalkthrough:
                    let tour = Walkthrough.parse(action.payload)
                    task = Task { @MainActor in
                        guard let tour else { return "I couldn't put that tour together." }
                        let share = ExplainWalkthroughCaptureShare.admit(self.walkthroughCaptureOffer(title: tour.title, shots: shots))
                        WalkthroughController.shared.start(tour, screenshots: share.localCaptureAllowed ? shots : [])
                        return nil
                    }
                case .presentCard:
                    let beats = PresentCard.parse(action.payload)?.beats() ?? []
                    if !beats.isEmpty { pointed = true }
                    task = Task { @MainActor in
                        guard !beats.isEmpty else { return nil }
                        if let plan = PresentStepsDraw.plan(lines: beats.map(\.bolt)) {
                            self.showPresentSteps(plan, spoken: beats.map(\.spoken), speak: speak)
                            return nil
                        }
                        let first = beats[0]
                        let anchor = NSEvent.mouseLocation
                        let ring = CGRect(x: anchor.x - 28, y: anchor.y - 18, width: 56, height: 36)
                        self.buddy.point(to: anchor, label: first.bolt, ring: ring)
                        if speak {
                            for (index, beat) in beats.enumerated() {
                                let isLast = index == beats.count - 1
                                self.speaker.speak(Self.voiced(beat.spoken), onStart: { [weak self] in
                                    self?.buddy.showCaption(beat.bolt)
                                    if isLast {
                                        self?.buddy.hideCaption(after: PostTaskStatusClear.dismissSeconds)
                                    }
                                })
                            }
                        } else {
                            self.buddy.hideCaption(after: PostTaskStatusClear.dismissSeconds)
                        }
                        return nil
                    }
                default:
                    task = Task { [chrome] in await chrome.perform(action, personWords: said) }
                }
                actionTasks.append(task)
                if !awaitActions {
                    Task { [weak self] in
                        if let problem = await task.value { self?.sayActionProblem(problem) }
                    }
                }
            case .tag(.point(nil)):
                break
            case .tag(.draw(let draw)):
                guard drawing, !drawBegun, let shot = shots.first,
                      TalkSightPolicy.drawAllowed(winner: winnerID, request: request,
                                                  supportsNoSessionPersistence: supportsNoSessionPersistence(),
                                                  drawInstructions: ZeusPrompt.drawInstructions()) else { break }
                drawBegun = true
                drawActive = presenter.begin(draw, shot: shot, token: drawToken)
                VoiceLog.log("draw", "marks=\(draw.marks.count)")
                // Sentences already handed out will not get another start. Show their marks now.
                for index in TalkDrawReveal.catchUp(spokenSentences: spokenSentenceCount) {
                    presenter.reveal(sentence: index, token: drawToken)
                }
            case .text(let text):
                guard !haltedForHallucination, !haltedForPersonaLimit else { break }
                var sanitizedDelta = ResponseSanitizer.stripArtifacts(text)
                // Checked against the full `spoken + sanitizedDelta` string so a hallucinated
                // "\nUser:"/"\nTony:" marker split across two streamed chunks is still caught.
                let priorLength = spoken.count
                let candidate = spoken + sanitizedDelta
                if let cut = ResponseSanitizer.hallucinatedTurnStart(in: candidate) {
                    let cutOffset = candidate.distance(from: candidate.startIndex, to: cut)
                    let deltaCutOffset = max(0, min(sanitizedDelta.count, cutOffset - priorLength))
                    let deltaCutIndex = sanitizedDelta.index(sanitizedDelta.startIndex, offsetBy: deltaCutOffset)
                    sanitizedDelta = String(sanitizedDelta[..<deltaCutIndex])
                    haltedForHallucination = true
                }
                guard !sanitizedDelta.isEmpty else { break }
                spoken += sanitizedDelta
                for sentence in splitter.feed(sanitizedDelta) {
                    guard spokenSentenceCount < personaSentenceLimit else {
                        haltedForPersonaLimit = true
                        break
                    }
                    spokenSentenceCount += 1
                    if !startedSpeaking, !pointed { buddy.idle() }
                    startedSpeaking = true
                    VoiceAnswerLatency.noteFirstSentence()
                    if spokenSentenceCount == 1 {
                        VoiceLatency.shared.mark(.firstSentence)
                        VoiceLog.log("timing", "release->firstToken ms=\(timingFirstToken ?? -1), ->firstSentence ms=\(msSinceRelease()) (audio starts speech_start_ms later, see speaker line)")
                    }
                    if speak {
                        let index = spokenSentenceCount - 1
                        let reveal = revealCallback(index, token: drawBegun ? drawToken : nil)
                        if !speakModelLine(sentence, turn: turn, onStart: reveal) { break }
                    } else if let index = TalkDrawReveal.sentenceReady(index: spokenSentenceCount - 1, speak: false, drawingReady: drawBegun) {
                        presenter.reveal(sentence: index, token: drawToken)
                    }
                    buddy.showCaption(Self.captionTail(spoken))
                }
            }
        }

        do {
            let started = Date()
            var replayed = false
            if let replay {
                VoiceLog.log("route", "brain speculative \(replay.id)")
                winnerID = replaySawScreen ? replay.id : nil
                do {
                    VoiceLatency.shared.mark(.requestSent)
                    try await Self.consume(replay.events, engine: { replay.id }, started: started) { delta in
                        if timingFirstToken == nil {
                            timingFirstToken = msSinceRelease()
                            VoiceLatency.shared.setBrain(engine: replay.id, model: Self.modelLabel(replay.id))
                            VoiceLatency.shared.mark(.firstToken)
                        }
                        parser.feed(delta).forEach(handle)
                    }
                    replayed = true
                } catch where spoken.isEmpty && !Task.isCancelled && !(error is CancellationError) {
                    // The speculative run failed before saying anything: answer from a fresh race instead.
                    VoiceLog.logContent("route", error.localizedDescription, prefix: "speculative \(replay.id) failed; racing; detail ")
                }
            }
            if !replayed {
                // The task's privacy rule and provider choice decide the candidates before any
                // provider (and so any request) is created; a private task never sees a cloud engine.
                let taskKind = RouterTask.classify(transcript)
                let candidates = engineCandidatesOverride?() ?? RouterSettings.shared.brainEngineCandidates(
                    task: taskKind, hasAnthropicKey: AnthropicAPIProvider.hasKey, claude: brain, preferAppClaude: sight.sendsImages)
                // A CLI that may not take this turn is left out, not raced and failed.
                let routed = await CLIEngineProvider.allowed(BrainLatencyBook.shared.ordered(candidates, id: \.id), for: request)
                let ordered = routed.kept, refused = routed.refused
                try Task.checkCancellation()
                guard !ordered.isEmpty else {
                    VoiceLog.log("route", "brain (none)")
                    // Say why the only engines were left out, not that none answered.
                    throw refused ?? ClaudeCLIProvider.ProviderError.failed(
                        taskKind == .privateLocal ? "no local AI is available for a private request" : "no AI answered")
                }
                // Every fast engine starts at once; the first to stream text speaks and the rest stop.
                let engines = ordered.map(\.engine)
                let fastSet = Set(FastTier.fastRace(order: engines, ollamaWarm: RouterSettings.shared.ollamaHTTPReachable))
                var raced = ordered.filter { fastSet.contains($0.engine) }
                if raced.isEmpty { raced = Array(ordered.prefix(2)) } // only slow engines installed: still race, never sequential
                let racedIDs = Set(raced.map(\.id))
                let extraFallback = ordered.filter { !racedIDs.contains($0.id) }
                // `zeus --deep` keeps its long first-text allowance; a spoken turn gets 8 s.
                let budget: TimeInterval = deep ? 45 : Double(FastTier.firstTextBudgetMs) / 1000
                let deepReason = deep || restricted ? nil : DeepTrigger.reason(for: transcript, task: taskKind)
                let deepTier = FastTier.deepEngine(order: engines).flatMap { engine in
                    ordered.first { $0.engine == engine }.map { FastRaceRun.Tier(id: $0.id, provider: $0.provider) }
                }
                VoiceLog.log("route", "brain race \(raced.map(\.id).joined(separator: " + "))\(deepReason != nil && deepTier != nil ? ", deep behind: \(deepTier?.id ?? "")" : "")")
                // A turn that carries screenshots races only the engine that can see them; text-only engines wait and
                // answer (without the screen, and saying so) only if the image engine fails or times out.
                let groups = TalkSightPolicy.raceGroups(ids: raced.map(\.id), carriesImages: request.carriesDrawImage)
                let primary = raced.filter { groups.primary.contains($0.id) }
                let fallback = raced.filter { groups.fallback.contains($0.id) }
                let keepsDeep = TalkSightPolicy.keepsDeepTier(deepID: deepTier?.id, carriesImages: request.carriesDrawImage)
                func makeRace(_ tiers: [(engine: BrainEngineID, id: String, provider: BrainProvider)], _ turnRequest: BrainRequest,
                              deepTier: FastRaceRun.Tier?, deepReason: DeepTrigger.Reason?, firstTextBudget: TimeInterval? = nil) -> FastRaceRun {
                    FastRaceRun(
                    tiers: tiers.map { FastRaceRun.Tier(id: $0.id, provider: $0.provider) },
                    request: turnRequest.with(deep: deep, firstTextBudget: firstTextBudget ?? budget),
                    deepTier: deepTier, deepReason: deepReason,
                    callbacks: FastRaceRun.Callbacks(
                        filler: { [weak self] in
                            guard speak, let self, self.currentTurn == turn, fillerGate.take() else { return }
                            let line = AckLines.filler(personality: ZeusPersonality.current())
                            VoiceLog.log("timing", "filler at \(msSinceRelease()) ms, nothing streamed yet")
                            if drawing, let visual = ThinkingDraw.plan(line: line) {
                                self.showExplainPlan(visual, speak: SettingsStore.shared.bool("voice.speakReplies"))
                                self.say(line)
                                self.buddy.showCaption(visual.boltCaption(at: 0))
                            } else {
                                self.say(line)
                            }
                        },
                        tierFailed: { id, text in
                            if let engine = RouterEngine(rawValue: id) {
                                if RouterSettings.isQuotaError(text) || RouterSettings.isSignInError(text) {
                                    RouterSettings.shared.markExhausted(engine)
                                }
                                // A silent 8 s is not a reason to park an engine for 10 minutes: it only ranks last.
                            }
                            BrainLatencyBook.shared.recordFailure(id)
                            VoiceLog.logContent("route", text, prefix: "\(id) failed; detail ")
                        },
                        firstText: { id, ms in
                            winnerID = id
                            timingFirstToken = msSinceRelease()
                            VoiceLatency.shared.setBrain(engine: id, model: Self.modelLabel(id))
                            VoiceLatency.shared.mark(.firstToken)
                            VoiceLog.log("brain", "engine=\(id) first_token_ms=\(ms) images=\(request.screenshots.count)")
                            BrainLatencyBook.shared.record(id, firstTokenMs: Double(ms))
                        },
                        deliverDeep: { [weak self] text in
                            self?.deliverDeepAnswer(text, transcript: transcript, speak: speak,
                                                    fromScreen: request.carriesScreenContent)
                        }))
                }
                var race = makeRace(primary, request, deepTier: keepsDeep ? deepTier : nil, deepReason: keepsDeep ? deepReason : nil)
                fastRace = race
                VoiceLatency.shared.mark(.requestSent)
                do {
                    try await race.run { delta in parser.feed(delta).forEach(handle) }
                } catch where !fallback.isEmpty && !Task.isCancelled && !(error is CancellationError)
                    && TalkSightPolicy.fallbackAllowed(spokeAnything: !spoken.isEmpty, actionStarted: actionStarted) {
                    // The image engine failed before saying anything: the text engines answer, and say they cannot see.
                    VoiceLog.log("route", "image engine failed; racing text engines \(fallback.map(\.id).joined(separator: " + "))")
                    let blindPrompt = TalkSightPolicy.withoutDrawInstructions(request.systemPrompt,
                                                                              drawInstructions: ZeusPrompt.drawInstructions())
                    let blind = request.with(screenshots: [], systemPrompt: blindPrompt, screenReason: .imageEngineFailed,
                                             carriesDrawImage: false)
                    // Marks or a pointer the image engine began are taken back before the text engine answers.
                    if drawBegun { presenter.clear(); drawBegun = false; drawActive = false }
                    if pointed { buddy.idle(); pointed = false }
                    // Nothing from the image race reached the parser's output, so its half-read tag is dropped.
                    parser = ZeusTagStreamParser()
                    race = makeRace(fallback, blind, deepTier: nil, deepReason: nil)
                    fastRace = race
                    do {
                        try await race.run { delta in parser.feed(delta).forEach(handle) }
                    } catch where !extraFallback.isEmpty && !Task.isCancelled && !(error is CancellationError)
                        && TalkSightPolicy.fallbackAllowed(spokeAnything: !spoken.isEmpty, actionStarted: actionStarted) {
                        VoiceLog.log("route", "fast engines failed; falling back to \(extraFallback.map(\.id).joined(separator: " + "))")
                        parser = ZeusTagStreamParser()
                        race = makeRace(extraFallback, blind, deepTier: nil, deepReason: nil, firstTextBudget: max(budget, 20))
                        fastRace = race
                        try await race.run { delta in parser.feed(delta).forEach(handle) }
                    }
                } catch where !extraFallback.isEmpty && !Task.isCancelled && !(error is CancellationError)
                    && TalkSightPolicy.fallbackAllowed(spokeAnything: !spoken.isEmpty, actionStarted: actionStarted) {
                    // All fast-tier engines failed before saying anything: try remaining installed CLIs/local models.
                    VoiceLog.log("route", "fast engines failed; falling back to \(extraFallback.map(\.id).joined(separator: " + "))")
                    let fallbackRequest: BrainRequest
                    if request.carriesDrawImage {
                        let blindPrompt = TalkSightPolicy.withoutDrawInstructions(request.systemPrompt,
                                                                                  drawInstructions: ZeusPrompt.drawInstructions())
                        fallbackRequest = request.with(screenshots: [], systemPrompt: blindPrompt, screenReason: .imageEngineFailed,
                                                       carriesDrawImage: false)
                    } else {
                        fallbackRequest = request
                    }
                    if drawBegun { presenter.clear(); drawBegun = false; drawActive = false }
                    if pointed { buddy.idle(); pointed = false }
                    parser = ZeusTagStreamParser()
                    race = makeRace(extraFallback, fallbackRequest, deepTier: nil, deepReason: nil, firstTextBudget: max(budget, 20))
                    fastRace = race
                    try await race.run { delta in parser.feed(delta).forEach(handle) }
                }
                VoiceLog.log("brain", "engine=\(race.winnerID ?? "?") done_ms=\(max(0, Int(Date().timeIntervalSince(started) * 1000)))")
            }
            parser.finish().forEach(handle)
            if let rest = splitter.flush() {
                let index = spokenSentenceCount
                spokenSentenceCount += 1
                if speak {
                    let reveal = revealCallback(index, token: drawBegun ? drawToken : nil)
                    _ = speakModelLine(rest, turn: turn, onStart: reveal)
                } else if let ready = TalkDrawReveal.sentenceReady(index: index, speak: false, drawingReady: drawBegun) {
                    presenter.reveal(sentence: ready, token: drawToken)
                }
            }
            buddy.showCaption(Self.captionTail(spoken))
            buddy.hideCaption()
            // No Screen Recording: one log line and one plain notice per launch, never a permission prompt mid-turn.
            let sightLine = owesSightNotice ? sightNotice.take(permissionGranted: false) : nil
            if sightLine != nil {
                VoiceLog.log("screen", "Screen Recording is off, so Zeus cannot see the screen; owner told once this launch")
                NSLog("[ZEUS] screen sight: Screen Recording permission is off (told the owner once this launch)")
            }
            if !pointed { buddy.idle() }
            if let notice = sightLine {
                notch.topBar?.show(.permission("Screen Recording is off for Zeus.", pane: "Privacy_ScreenCapture"))
                let speakNotice = speak && SettingsStore.shared.bool("voice.speakReplies")
                if let visual = ScreenSightDraw.from(message: notice) {
                    showExplainPlan(visual, speak: speakNotice)
                    if speakNotice { speaker.speak(notice) } else { buddy.showCaption(notice); buddy.hideCaption() }
                    buddy.showCaption(visual.boltCaption(at: 0))
                } else if speakNotice {
                    speaker.speak(notice)
                } else {
                    buddy.showCaption(notice)
                    buddy.hideCaption()
                }
            }
            if !result.actions.isEmpty { AvatarStatus.shared.flash(.done, for: 2) }
            // Defense in depth: a tag or control code split oddly across streamed chunks could
            // dodge the per-chunk pass above; run it once more now that the full reply is in hand.
            let personality = ZeusPersonality.current()
            let answer = PersonaReplyClamp.clamp(ResponseSanitizer.sanitize(spoken), transcript: transcript, personality: personality)
            if answer.isEmpty { VoiceLog.log("spoken", "(nothing)") } else { VoiceLog.logContent("spoken", answer) }
            scheduleFinishChime(for: turn, speak: speak && SettingsStore.shared.bool("voice.speakReplies"))
            lastAnswerAt = Date()
            if let route, !answer.isEmpty {
                var memory = agentStore.memory(for: route.agent)
                memory.remember("Asked: \(route.request.prefix(160)) / Answered: \(answer.prefix(200))")
                try? agentStore.save(memory, for: route.agent)
            }
            if !answer.isEmpty { remember(transcript, answer, fromScreen: request.carriesScreenContent) }
        } catch {
            guard !Task.isCancelled, !(error is CancellationError) else { return TurnResult(cancelled: true) }
            buddy.idle()
            let message = Self.spokenError(error)
            VoiceLog.logContent("error", error.localizedDescription, prefix: "brain: ")
            ZeusSound.play(.voiceError)
            AvatarStatus.shared.flash(.error, for: 3)
            result.error = message
            if let visual = AnswerFailDraw.from(message: message) {
                showExplainPlan(visual, speak: speak)
                if speak { say(message) } else { buddy.showCaption(message); buddy.hideCaption() }
                buddy.showCaption(visual.boltCaption(at: 0))
            } else if let visual = ClaudeToolDraw.from(line: message) {
                showExplainPlan(visual, speak: speak)
                if speak { say(message) } else { buddy.showCaption(message); buddy.hideCaption() }
                buddy.showCaption(visual.boltCaption(at: 0))
            } else if speak {
                say(message)
            } else {
                buddy.showCaption(message)
                buddy.hideCaption()
            }
        }
        result.spoken = PersonaReplyClamp.clamp(ResponseSanitizer.sanitize(spoken), transcript: transcript,
                                                 personality: ZeusPersonality.current())
        VoiceLatency.shared.finishWhenQuiet { [weak self] in self?.speaker.isSpeaking ?? false }
        if drawBegun { hideDrawingWhenAnswerEnds(token: drawToken) }
        if blockedByRestriction {
            // Said and captioned once (the flag is per turn), and the delivered answer says nothing ran.
            let note = Self.blockedActionNote
            sayControlOff(note, speak: speak)
            result.spoken = result.spoken.isEmpty ? note : result.spoken + " " + note
            result.problems.append(note)
        }
        if awaitActions {
            for task in actionTasks {
                if let problem = await task.value { result.problems.append(problem) }
            }
        }
        return result
    }

    /// What the speaker runs when sentence `index` starts to play: show that sentence's marks.
    private func revealCallback(_ index: Int, token: UUID?) -> (@MainActor () -> Void)? {
        guard let token else { return nil }
        let presenter = presenter
        return { presenter.reveal(sentence: index, token: token) }
    }

    /// The marks go a few seconds after the last line has played (the presenter owns the delay).
    private func hideDrawingWhenAnswerEnds(token: UUID) {
        guard speaker.isSpeaking else { presenter.answerFinished(token: token); return }
        Task { @MainActor [weak self] in
            while let self, self.speaker.isSpeaking { try? await Task.sleep(for: .milliseconds(80)) }
            self?.presenter.answerFinished(token: token)
        }
    }

    /// Frontmost app and the local time, so "what time is it" and "this app" need no tools.
    /// The frontmost app, the time and, with `controls`, a fresh snapshot of the front window's
    /// controls with refs a drive plan can aim at.
    static func context(controls: Bool = false, includeFrames: Bool = false) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "EEEE d MMMM yyyy, HH:mm zzz"
        let app = NSWorkspace.shared.frontmostApplication?.localizedName ?? "unknown"
        let line = "\(app). Local time: \(formatter.string(from: Date())) (\(TimeZone.current.identifier))."
        guard controls, let snapshot = AXSnapshotter.shared.capture(budget: 0.2) else { return line }
        return line + "\n" + snapshot.render(limit: 40, includeFrames: includeFrames)
    }

    private func globalPoint(x: Int, y: Int, screen: Int?, in shots: [ScreenShot]) -> CGPoint? {
        PresentPointMapping.screenPoint(x: x, y: y, screen: screen, in: shots)
    }

    /// Draw-on-screen consent plus an already-granted capture. The adapter does not prompt.
    /// A turn that is not a showcase plan gets no reading. Words stay empty when consent is off.
    private func explainOverlayPlacement(for transcript: String) async -> ExplainOverlayPlacement? {
        guard ExplainShowcase.plan(for: transcript) != nil else { return nil }
        let consent = ExplainDrawOnScreenConsent(
            settingOn: drawConsent(),
            utteranceAsked: ExplainOverlayCapture.askedToDraw(transcript))
        let reading: ExplainDisplayReading?
        if ExplainOverlayCapture.shouldCapture(consent: consent, screenRecordingGranted: screenPermission()) {
            reading = await ExplainCaptureAdapter.reading()
        } else {
            reading = nil
        }
        return ExplainOverlayCapture.place(request: transcript, reading: reading, consent: consent)
    }

    /// A spoken "point at" or "show me" tries instant local Accessibility and OCR matching first.
    /// A bare secret is always refused locally and never sent to any model.
    /// When local labels miss (for example an icon, chart, or semantic element) and Zeus can see the screen,
    /// returns nil so the vision brain answers with live screenshots and exact coordinates.
    private func pointSpokenAsk(_ transcript: String, speak: Bool) async -> TurnResult? {
        guard SpokenPointingAsk.blocksModel(transcript) else { return nil }
        if SpokenPointingAsk.held(transcript) == SpokenPointingAsk.secret {
            return presentHeld(transcript, speak: speak)
        }
        var sawLabels = false
        if let guide = accessibilityGuide(for: transcript, sawLabels: &sawLabels) {
            return presentPoint(spoken: guide.show.spoken, bolt: guide.show.bolt, ring: guide.ring,
                                transcript: transcript, speak: speak)
        }
        if SpokenPointingAsk.isAsk(transcript) {
            let found = await ScreenTextFinder.frontDisplay()
            if !found.isEmpty { sawLabels = true }
            let boxes = found.map { SpokenPointingAsk.ScreenTextBox(id: $0.id, text: $0.text) }
            if let show = SpokenPointingAsk.screenTextGuide(in: transcript, boxes: boxes),
               let ring = found.first(where: { $0.id == show.targetID })?.frame,
               ring.width > 0, ring.height > 0 {
                return presentPoint(spoken: show.spoken, bolt: show.bolt, ring: ring,
                                    transcript: transcript, speak: speak)
            }
        }
        if PointingRingFallback.usesPointerRing(utterance: transcript, matched: false) {
            return presentPoint(spoken: PointingRingFallback.spoken, bolt: PointingRingFallback.bolt,
                                ring: pointerRing(), transcript: transcript, speak: speak)
        }
        // Let the vision brain see the actual screen rather than circling the user's arbitrary cursor.
        if seeScreenConsent(), screenPermission(), !CLIAccess.turnRestricted {
            return nil
        }
        if PointingVisibleMiss.drawsAnyway(isPointAsk: SpokenPointingAsk.isAsk(transcript), sawLabels: sawLabels) {
            return presentPoint(spoken: PointingVisibleMiss.spoken, bolt: PointingVisibleMiss.bolt,
                                ring: pointerRing(), transcript: transcript, speak: speak)
        }
        return presentHeld(transcript, speak: speak)
    }

    private func pointerRing() -> CGRect {
        let anchor = NSEvent.mouseLocation
        return CGRect(x: anchor.x - 28, y: anchor.y - 28, width: 56, height: 56)
    }

    private func accessibilityGuide(for transcript: String, sawLabels: inout Bool) -> (show: SpokenPointingAsk.Show, ring: CGRect)? {
        let snapshot = AXSnapshotter.shared.latest ?? AXSnapshotter.shared.capture(budget: 0.8)
        if let snapshot, !snapshot.elements.isEmpty { sawLabels = true }
        if let found = guide(in: snapshot, transcript: transcript) { return found }
        guard AXSnapshotter.shared.latest != nil else { return nil }
        let fresh = AXSnapshotter.shared.capture(budget: 0.8)
        if let fresh, !fresh.elements.isEmpty { sawLabels = true }
        return guide(in: fresh, transcript: transcript)
    }

    private func guide(in snapshot: AXSnapshot?, transcript: String) -> (show: SpokenPointingAsk.Show, ring: CGRect)? {
        guard let snapshot else { return nil }
        var candidates: [PointingProposalCandidate] = []
        var frames: [String: CGRect] = [:]
        var number = 1
        for element in snapshot.elements {
            guard number <= 99 else { break }
            guard let label = element.label?.trimmingCharacters(in: .whitespacesAndNewlines), !label.isEmpty,
                  !element.isSecure, element.frame.width > 0, element.frame.height > 0 else { continue }
            let id = "t\(number)"
            candidates.append(PointingProposalCandidate(id: id, isSecure: false, label: label))
            frames[id] = element.frame
            number += 1
        }
        guard let show = SpokenPointingAsk.show(in: transcript, candidates: candidates),
              let frame = frames[show.targetID],
              let screen = axFrameOnScreen(frame), screen.width > 0, screen.height > 0 else { return nil }
        return (show, screen)
    }

    private func presentPoint(spoken: String, bolt: String, ring: CGRect, transcript: String, speak: Bool) -> TurnResult {
        let center = CGPoint(x: ring.midX, y: ring.midY)
        buddy.point(to: center, label: bolt, ring: ring)
        let shown = PointingHighlight.show(ring: ring, label: bolt)
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(8))
            PointingHighlight.clear(generation: shown)
        }
        if speak { say(spoken) } else {
            buddy.showCaption(spoken)
            buddy.hideCaption()
        }
        remember(transcript, spoken, fromScreen: true)
        return TurnResult(spoken: spoken)
    }

    private func presentHeld(_ transcript: String, speak: Bool) -> TurnResult? {
        guard let held = SpokenPointingAsk.held(transcript) else { return nil }
        if let visual = PointSecretDraw.from(line: held.spoken) {
            showExplainPlan(visual, speak: speak)
            if speak { say(held.spoken) }
            buddy.showCaption(visual.boltCaption(at: 0))
        } else {
            if speak { say(held.spoken) }
            buddy.showCaption(held.bolt)
            buddy.hideCaption()
        }
        remember(transcript, held.spoken)
        return TurnResult(spoken: held.spoken)
    }

    private func axFrameOnScreen(_ frame: CGRect) -> CGRect? {
        let displays: [DisplayMap] = NSScreen.screens.compactMap { screen in
            guard let id = screen.displayID else { return nil }
            return DisplayMap(id: Int(id), frame: screen.frame, scale: Double(screen.backingScaleFactor))
        }
        guard !displays.isEmpty else { return nil }
        let mainID = NSScreen.screens.first?.displayID.map { Int($0) }
        let mapper = ScreenCoordinateMapper(displays: displays, mainDisplayID: mainID)
        return mapper.convert(frame, from: .ax, to: .screen, context: MapContext())
    }

    /// The fuller answer from the background deep engine, after the quick one. It always shows in the notch caption;
    /// it is spoken only while the owner is still in the conversation (hands-free window, or within
    /// `FastTier.conversationWindowSeconds` of the quick answer) and not already talking again.
    private func deliverDeepAnswer(_ text: String, transcript: String, speak: Bool, fromScreen: Bool) {
        var parser = ZeusTagStreamParser()
        var plain = ""
        for output in parser.feed(text) + parser.finish() {
            if case .text(let piece) = output { plain += piece }
        }
        let clean = ResponseSanitizer.sanitize(ResponseSanitizer.stripArtifacts(plain))
        guard !clean.isEmpty else { return }
        var splitter = SentenceSplitter()
        var sentences = splitter.feed(clean)
        if let rest = splitter.flush() { sentences.append(rest) }
        let inWindow = wakeConversationActive || (lastAnswerAt.map { Date().timeIntervalSince($0) < FastTier.conversationWindowSeconds } ?? false)
        let speakIt = speak && inWindow && !listening
        VoiceLog.log("timing", "deep answer ready, spoken=\(speakIt)")
        VoiceLog.logContent("spoken", clean, prefix: "deep: ")
        buddy.showCaption("Here is the fuller answer. " + Self.captionTail(clean))
        buddy.hideCaption()
        if let visual = FullerAnswerDraw.plan(sentence: sentences.first ?? "") {
            showExplainPlan(visual, speak: speakIt)
            buddy.showCaption(visual.boltCaption(at: 0))
        }
        if speakIt, SettingsStore.shared.bool("voice.speakReplies") {
            speaker.speak("Here is the fuller answer.")
            for sentence in sentences.prefix(4) { speaker.speak(Self.voiced(sentence)) }
        }
        history.append(Exchange(user: "(fuller answer to: \(transcript.prefix(80)))", assistant: String(clean.prefix(400)),
                                fromScreen: fromScreen))
        if history.count > 10 { history.removeFirst(history.count - 10) }
    }

    /// A timer just finished. The notch already showed it. This draws it under the pointer.
    func timerFinished() {
        let line = TimerFinishedDraw.line
        if let visual = TimerFinishedDraw.from(line: line) {
            showExplainPlan(visual, speak: true)
            say(line)
            buddy.showCaption(visual.boltCaption(at: 0))
        } else {
            say(line)
        }
    }

    /// Model text reaches the speaker only while this turn is still the current one.
    @discardableResult
    private func speakModelLine(_ sentence: String, turn: UUID, onStart: (@MainActor () -> Void)?) -> Bool {
        guard case .speak(let line) = VoicePipelineSeam.admitToSpeech(
            text: sentence,
            turn: turn,
            currentTurn: currentTurn,
            cancelled: Task.isCancelled
        ) else { return false }
        guard SettingsStore.shared.bool("voice.speakReplies") else { onStart?(); return true }
        speaker.speak(Self.voiced(line), onStart: onStart)
        return true
    }

    /// Speaks and captions a short message of ZEUS's own (errors, "Approved.").
    func say(_ text: String) {
        VoiceLog.logContent("spoken", text)
        if SettingsStore.shared.bool("voice.speakReplies") {
            seams.duckBegin()
            speaker.speak(Self.voiced(text))
            Task { @MainActor [weak self] in
                guard let self else { return }
                while self.speaker.isSpeaking { try? await Task.sleep(for: .milliseconds(80)) }
                self.seams.duckEnd()
            }
        }
        buddy.showCaption(text)
        buddy.hideCaption()
    }

    /// What the voice is handed: no ominous trailing hedge, and no ellipsis in an Ultron reply.
    static func voiced(_ text: String) -> String {
        UltronSpeechText.prepared(PersonaCompliance.stripOminousHedges(text), personality: ZeusPersonality.current())
    }

    /// The words drawn beside a point. At most three short lines. A line that is too long stays off.
    static func pointLabel(_ raw: String?, fallback: String) -> String {
        guard let raw, let text = PointerGuideCaptionSplit.boltText(raw) else { return fallback }
        return text
    }

    /// The last ~240 characters of the reply, cut at a word boundary.
    static func captionTail(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > 240 else { return trimmed }
        let tail = trimmed.suffix(240)
        return "…" + (tail.drop { !$0.isWhitespace }).trimmingCharacters(in: .whitespaces)
    }

    /// The recogniser sometimes re-hears "Zeus" in its final pass as "Siri", "Zoos" or "Juice",
    /// leaving it at the front of the request ("Siri open calculator"). Drop leading echoes of the
    /// wake phrase so the fast path sees "open calculator".
    nonisolated static func dropWakeEchoes(_ request: String) -> String {
        let echoes: Set<String> = ["hey", "hi", "ok", "okay", "zeus", "zoos", "seuss", "zues", "zus", "juice", "siri", "sirius", "sues"]
        var words = request.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        while let first = words.first,
              echoes.contains(first.lowercased().trimmingCharacters(in: .punctuationCharacters)), words.count > 1 {
            words.removeFirst()
        }
        // The recogniser's final pass can repeat a word where partial and final overlap
        // ("open open calculator"): collapse immediate repeats.
        var collapsed: [String] = []
        for word in words where collapsed.last?.lowercased() != word.lowercased() { collapsed.append(word) }
        return collapsed.joined(separator: " ")
    }

    private static func consume(_ events: AsyncThrowingStream<BrainEvent, Error>, engine: @escaping () -> String,
                                started: Date, onDelta: (String) -> Void) async throws {
        var logged = false
        for try await event in events {
            if Task.isCancelled { throw CancellationError() }
            if case .textDelta(let delta) = event {
                if !logged {
                    logged = true
                    let ms = max(0, Int(Date().timeIntervalSince(started) * 1000))
                    VoiceLog.log("brain", "engine=\(engine()) first_token_ms=\(ms)")
                    BrainLatencyBook.shared.record(engine(), firstTokenMs: Double(ms))
                }
                onDelta(delta)
            }
        }
        let done = max(0, Int(Date().timeIntervalSince(started) * 1000))
        VoiceLog.log("brain", "engine=\(engine()) done_ms=\(done)")
    }

    /// One line for when every engine failed: quota if that's what they all said, otherwise the most actionable reason.
    nonisolated static func allEnginesFailed(_ errors: [String]) -> String {
        if !errors.isEmpty, errors.allSatisfy({ RouterSettings.isQuotaError($0) || RouterSettings.isSignInError($0) }) {
            return "usage limit: every AI I can reach is out of quota or signed out"
        }
        if let timeout = errors.first(where: {
            let low = $0.lowercased()
            return low.contains("in time") || low.contains("timed out") || low.contains("timeout")
        }) {
            return timeout
        }
        if let auth = errors.first(where: { RouterSettings.isSignInError($0) }) {
            return auth
        }
        if let network = errors.first(where: {
            let low = $0.lowercased()
            return low.contains("network") || low.contains("offline") || low.contains("connect")
        }) {
            return network
        }
        return errors.last(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) ?? "no AI answered"
    }

    /// The model behind an engine id, for the latency line.
    static func modelLabel(_ id: String) -> String {
        switch id {
        case "anthropic-api": ModelCap.httpModel(.anthropic, tier: .fast) ?? "-"
        case "openai": ModelCap.httpModel(.openAI, tier: .fast) ?? "-"
        case "claude": (ModelCap.model(for: .claude, tier: .fast) ?? "default") + " cli"
        case "gemini": (ModelCap.model(for: .gemini, tier: .fast) ?? "default") + " cli"
        case "ollama": ModelCap.httpModel(.ollama, tier: .fast) ?? "-"
        default: "-"
        }
    }

    /// One sentence, at most 10 words (persona rule, item 5, QA7). Never reads the raw error text
    /// aloud -- it stays in voice.log via the caller's own `VoiceLog.log` -- except the
    /// "can't find the claude" case, whose own text is already a short, clear instruction and is
    /// still passed through `AckLines.clamp` as a safety net.
    static func spokenError(_ error: Error) -> String {
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorTimedOut {
            return "No AI answered in time; try again."
        }
        let text = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        let lowered = text.lowercased()
        if RouterSettings.isQuotaError(text) {
            return "Every AI is out of quota; instant commands still work."
        }
        // Says which sign-in settings Zeus used, so it is kept whole.
        if lowered.contains("sign-in settings") { return text }
        if lowered.contains("login") || lowered.contains("auth") || lowered.contains("401") {
            return "That AI isn't signed in; check Settings."
        }
        if lowered.contains("in time") || lowered.contains("timed out") || lowered.contains("timeout") {
            return "No AI answered in time; try again."
        }
        if lowered.contains("no local ai") {
            return "No local AI is ready; check Settings."
        }
        if lowered.contains("overloaded") || lowered.contains("http 500") || lowered.contains("http 502")
            || lowered.contains("http 503") || lowered.contains("http 504") || lowered.contains("http 529") {
            return "The AI service is busy; try again in a moment."
        }
        if lowered.contains("can't find the claude") { return AckLines.clamp(text) ?? text }
        if lowered.contains("with its tools off") { return text }
        if lowered.contains("network") || lowered.contains("offline") || lowered.contains("connect") {
            return "I couldn't reach Claude; check your connection."
        }
        return "The AI failed; try again."
    }

    static func avatarState(for kind: ZeusAction.Kind) -> AvatarState {
        switch kind {
        case .browserClick, .browserClickIndex, .browserSelect: .clicking
        case .browserType, .browserTypeIndex: .typing
        case .browserRead, .browserOpen, .panelOpen: .browsing
        case .browserScroll, .browserBack, .browserForward, .browserSwitchTab, .browserCloseTab, .browserExtract: .browsing
        case .delegateChrome, .delegateDust: .agent
        case .macDrive: .clicking
        case .macWalkthrough, .presentCard, .visualizeLesson: .browsing
        case .browserAgent: .agent
        case .terminalAgent, .terminalOpen, .terminalRun: .typing
        case .research: .browsing
        }
    }
}
