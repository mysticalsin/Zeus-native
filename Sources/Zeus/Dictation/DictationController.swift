import AppKit
import AVFoundation
import Observation
import Speech
import ZeusCore
import ZeusWhisperKit

/// Dictation settings, kept apart from the voice assistant's so each has its own key.
@MainActor
@Observable
final class DictationSettings {
    static let shared = DictationSettings()
    /// The language row speaks the language, the key, and the engine. It does not start dictation.
    static var speakSetup: () -> Void = {}
    private let defaults: UserDefaults

    var enabled: Bool { didSet { defaults.set(enabled, forKey: "dictation.enabled") } }
    var language: DictationLanguage { didSet { defaults.set(language.title, forKey: "dictation.language") } }
    /// nil means no dictation key.
    var key: Shortcut? {
        didSet {
            defaults.set(Shortcut.stored(key), forKey: ShortcutStore.dictationKey)
            if key == Preferences.shared.pushToTalk && behavior == .pressToToggle {
                behavior = .holdToSpeak
            }
        }
    }
    /// Hold/release is the default. Toggle is available only when dictation has its own key.
    var behavior: DictationBehavior {
        didSet {
            if behavior == .pressToToggle && key == Preferences.shared.pushToTalk {
                behavior = .holdToSpeak
            }
            defaults.set(behavior.rawValue, forKey: "dictation.behavior")
        }
    }
    var availableBehaviors: [DictationBehavior] {
        DictationBehavior.choices(sharedWithTalkKey: key == Preferences.shared.pushToTalk)
    }
    var selectedBehavior: DictationBehavior {
        availableBehaviors.contains(behavior) ? behavior : .holdToSpeak
    }
    /// Switch to a mode that lists the frontmost app. Off by default: AI modes use your Claude plan.
    var autoSwitch: Bool { didSet { defaults.set(autoSwitch, forKey: "dictation.autoSwitch") } }
    var restoreClipboard: Bool { didSet { defaults.set(restoreClipboard, forKey: "dictation.restoreClipboard") } }
    var sounds: Bool { didSet { defaults.set(sounds, forKey: "dictation.sounds") } }
    /// The start and stop sound. Airy (a short warm blip, rising then falling) unless chosen otherwise.
    var cueStyle: DictationCueStyle { didSet { defaults.set(cueStyle.rawValue, forKey: "dictation.cueStyle") } }
    /// Volume of that sound, 0 to 100.
    var cueVolume: Int { didSet { defaults.set(cueVolume, forKey: "dictation.cueVolume") } }
    /// Pause Music or Spotify while you dictate, then carry on.
    var pauseMedia: Bool { didSet { defaults.set(pauseMedia, forKey: "dictation.pauseMedia") } }
    /// 0 keeps history forever.
    var keepDays: Int { didSet { defaults.set(keepDays, forKey: "dictation.keepDays") } }
    /// Speech engine for dictation and voice turns. WhisperKit (large-v3 turbo on Neural Engine)
    /// by default; whisper.cpp or Apple fills in until the model is on this Mac.
    var engine: TranscriptionEngineKind { didSet { defaults.set(engine.rawValue, forKey: "dictation.engine") } }
    /// Voice turns (talk key, the hands-free turn after "Hey Zeus") also run through `engine`.
    /// On by default so Whisper handles both dictation and spoken commands.
    var engineForVoice: Bool { didSet { defaults.set(engineForVoice, forKey: "dictation.engineForVoice") } }
    /// Type the text key by key instead of pasting, everywhere.
    var alwaysType: Bool { didSet { defaults.set(alwaysType, forKey: "dictation.alwaysType") } }
    /// Apps that ignore ⌘V (remote desktops, VMs) get typed text.
    var typedApps: [String] { didSet { defaults.set(typedApps, forKey: "dictation.typedApps") } }
    /// Core Audio UID of the chosen microphone; nil follows the system input.
    var microphoneUID: String? { didSet { defaults.set(microphoneUID, forKey: "dictation.microphone") } }
    /// Show the text in a card to correct before it goes in (Return inserts, Esc cancels).
    var previewBeforeInsert: Bool { didSet { defaults.set(previewBeforeInsert, forKey: "dictation.preview") } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        enabled = defaults.object(forKey: "dictation.enabled") as? Bool ?? true
        language = DictationLanguage(persistedValue: defaults.string(forKey: "dictation.language"))
        let resolvedKey = ShortcutStore.loadDictation(defaults)
        key = resolvedKey
        let savedBehavior = defaults.string(forKey: "dictation.behavior")
            .flatMap(DictationBehavior.init(rawValue:)) ?? .holdToSpeak
        behavior = resolvedKey == Preferences.shared.pushToTalk ? .holdToSpeak : savedBehavior
        autoSwitch = defaults.object(forKey: "dictation.autoSwitch") as? Bool ?? false
        restoreClipboard = defaults.object(forKey: "dictation.restoreClipboard") as? Bool ?? true
        sounds = defaults.object(forKey: "dictation.sounds") as? Bool ?? true
        cueStyle = DictationCueStyle(saved: defaults.string(forKey: "dictation.cueStyle"))
        cueVolume = DictationCueSynth.clampedVolume(defaults.object(forKey: "dictation.cueVolume") as? Int ?? DictationCueSynth.defaultVolume)
        pauseMedia = defaults.object(forKey: "dictation.pauseMedia") as? Bool ?? true
        keepDays = defaults.object(forKey: "dictation.keepDays") as? Int ?? 30
        engine = defaults.string(forKey: "dictation.engine").flatMap(TranscriptionEngineKind.init(rawValue:)) ?? .whisperKit
        engineForVoice = defaults.object(forKey: "dictation.engineForVoice") as? Bool ?? true
        alwaysType = defaults.bool(forKey: "dictation.alwaysType")
        typedApps = defaults.stringArray(forKey: "dictation.typedApps") ?? KeystrokeTyping.defaultBundleIDs
        microphoneUID = defaults.string(forKey: "dictation.microphone")
        // Auto-insert by default (P0 item C, QA7, Tony 3 Nov 23:58: "it should insert by
        // default"): releasing the key types straight into the focused field. The preview card
        // (Return inserts, Esc cancels) stays available as an opt-in setting.
        previewBeforeInsert = defaults.object(forKey: "dictation.preview") as? Bool ?? false
    }
}

/// Which speech session and controller turn may still write live words to the notch.
/// Queued updates are checked when they run, so a cancel or a newer turn drops them.
@MainActor
final class DictationTurnOwnership {
    private(set) var generation: UInt64 = 0
    private var active: (speechSessionID: Int, generation: UInt64)?

    func beginTurn() -> UInt64 {
        generation &+= 1
        active = nil
        return generation
    }

    func bind(speechSessionID: Int, generation turn: UInt64) {
        guard turn == generation else { return }
        active = (speechSessionID, turn)
    }

    func invalidate() {
        generation &+= 1
        active = nil
    }

    /// True while `turn` is the current one: not cancelled, not replaced.
    func owns(generation turn: UInt64) -> Bool { turn == generation }

    /// Stops live words for `turn` once it is current. The generation is NOT bumped: the turn
    /// still owns its own finish (history, status, delivery) until it is cancelled or replaced.
    func retire(generation turn: UInt64) {
        if turn == generation { active = nil }
    }

    /// The speech session this turn opened, while that turn is still current.
    func speechSession(for turn: UInt64) -> Int? {
        guard let active, active.generation == turn, turn == generation else { return nil }
        return active.speechSessionID
    }

    func accepts(sessionID: Int, generation turn: UInt64) -> Bool {
        DictationPartialUpdateGate.accepts(
            queuedSpeechSessionID: sessionID, queuedControllerGeneration: turn,
            activeSpeechSessionID: active?.speechSessionID, activeControllerGeneration: active?.generation,
            currentControllerGeneration: generation)
    }

    /// Called off the main thread by the speech callback. `enqueue` hops to the main actor.
    nonisolated func route(sessionID: Int, generation turn: UInt64, text: String,
                           enqueue: (@escaping @MainActor @Sendable () -> Void) -> Void,
                           write: @escaping @MainActor @Sendable (String) -> Void) {
        enqueue { [self] in
            if accepts(sessionID: sessionID, generation: turn) { write(text) }
        }
    }
}

/// Everything one dictation turn needs after the key is released, captured once when the turn
/// begins. A later `begin()` rewrites the controller's shared `mode`/`targetApp`/`selection`;
/// this copy never changes.
struct DictationTurnContext {
    let generation: UInt64
    var mode: DictationMode
    let targetApp: NSRunningApplication?
    var selection: String?
    let useLocal: Bool
    let engine: (any TranscriptionEngine)?
    let insertionField: DictationInsertionTracker.Field?
    var windowTitle: String? = nil
    var browserURL: String? = nil
    var recordedSamples: Bool = true
}

/// What happens after release, with ownership checked after every await. A cancelled or
/// replaced turn returns `.superseded` before it touches history, status, toasts or the target.
/// `DictationController.finish()` runs exactly this; tests drive it with synthetic closures.
@MainActor
struct DictationFinishFlow {
    enum Result: Equatable {
        case superseded, empty, discarded
        case delivered(TextInserter.Outcome)
    }

    struct Heard {
        var text: String
        var engine: TranscriptionEngineKind
        var samples: [Float]
        /// Said with the result when the chosen engine failed and Apple took over.
        var note: String?
        /// Actionable diagnosis when `text` is empty (starved mic, muted input, timeout, engine error).
        var diagnosis: STTEmptyTranscriptDiagnosis?

        init(text: String, engine: TranscriptionEngineKind, samples: [Float],
             note: String? = nil, diagnosis: STTEmptyTranscriptDiagnosis? = nil) {
            self.text = text
            self.engine = engine
            self.samples = samples
            self.note = note
            self.diagnosis = diagnosis
        }
    }

    var isCurrent: () -> Bool
    var transcribe: () async -> Heard
    /// Live words stop for this turn; the turn itself stays the owner.
    var closePartials: () -> Void
    var process: (String) async -> String
    /// nil skips the preview card; a nil answer from the card discards the text.
    var review: ((String) async -> String?)?
    var deliver: (String) async -> TextInserter.Outcome
    var onEmpty: () -> Void
    var onDiscarded: () -> Void
    var onDelivered: (_ raw: String, _ text: String, _ outcome: TextInserter.Outcome, _ heard: Heard) -> Void

    func run() async -> Result {
        guard isCurrent() else { return .superseded }
        let heard = await transcribe()
        guard isCurrent() else { return .superseded }
        closePartials()
        let raw = heard.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else {
            onEmpty()
            return .empty
        }
        var text = await process(raw)
        guard isCurrent() else { return .superseded }
        if let review {
            let reviewed = await review(text)
            guard isCurrent() else { return .superseded }
            guard let reviewed else {
                onDiscarded()
                return .discarded
            }
            text = reviewed
        }
        let outcome = await deliver(text)
        guard isCurrent() else { return .superseded }
        onDelivered(raw, text, outcome, heard)
        return .delivered(outcome)
    }
}

/// The end of a debug `dictate-file` turn: feed, focus the target, finish. Ownership is checked
/// after the feed and after the focus delay, so a stale inject never finishes a newer turn.
@MainActor
struct DictationInjectCompletion {
    var isCurrent: () -> Bool
    var sleep: (Int) async -> Void
    var feed: () async throws -> Bool
    var activate: () -> Void
    var finish: () -> Void

    /// True when this inject still owned the turn and asked it to finish.
    func run() async throws -> Bool {
        let fed = try await feed()
        guard fed, isCurrent() else { return false }
        activate()
        await sleep(120)
        guard isCurrent() else { return false }
        finish()
        return true
    }
}

/// Resumes the review continuation exactly once: first of the card's answer and the timeout.
private final class ReviewAnswerGate: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<String?, Never>?

    init(_ continuation: CheckedContinuation<String?, Never>) { self.continuation = continuation }

    /// True only for the call that actually resumed the continuation.
    @discardableResult
    func resolve(_ answer: String?) -> Bool {
        let pending = lock.withLock { () -> CheckedContinuation<String?, Never>? in
            defer { continuation = nil }
            return continuation
        }
        pending?.resume(returning: answer)
        return pending != nil
    }
}

/// Hold the dictation key, speak, release: the words land in whatever app is in front.
/// Double-tap for hands-free; Escape cancels. Speech runs on the Mac (Apple on-device
/// recognition); an AI mode then rewrites the text with your existing Claude plan.
@MainActor
final class DictationController {
    private let topBar: TopBarModel
    private let settings = DictationSettings.shared
    private let speech = SpeechInput()
    /// What a begin and a finish do against the microphone, permissions, engines and media. Tests swap these so
    /// nothing real is opened, downloaded or paused.
    struct Seams {
        struct Access { var speech: Bool, microphone: Bool, language: Bool, onDevice: Bool }
        var access: ((SpeechInput, DictationSettings) -> Access)?
        var readyEngine: (() -> (any TranscriptionEngine)?)?
        var speechStart: (SpeechInput, UInt64) throws -> Int = { try $0.start(controllerGeneration: $1) }
        var speechStop: (SpeechInput, Bool, Int?) async -> String = { input, wait, session in
            await input.stop(ownedSession: session, waitForFinal: wait)
        }
        var pauseMedia: ((TopBarModel) -> NowPlayingSource?)?
    }
    var seams = Seams()
    private let ownership = DictationTurnOwnership()
    private let hotkey = HotkeyMonitor()
    private let store: DictationStore
    private let persistenceQueue = DispatchQueue(label: "app.zeus.dictation.store", qos: .utility)
    private var escapeMonitor: Any?
    private var localEscapeMonitor: Any?
    private var startedAt = Date()
    private var targetApp: NSRunningApplication?
    private var selection: String?
    private var mode = DictationMode.builtIns[0]
    /// The running turn's immutable copy of mode, target, selection and engine.
    private var turnContext: DictationTurnContext?
    /// Speech-trace generation for the open Murmur turn. A newer begin invalidates a late deliver.
    private var speechTraceGeneration = 0
    /// The chosen engine hears this turn (ready and chosen); Apple otherwise.
    private var useLocal = false
    /// The source dictation paused, so the same one is resumed afterwards and never another.
    private var pausedMedia: NowPlayingSource?
    /// Every dictation job (live turn, file, history re-run) as one state; `topBar.dictationPhase` only mirrors it.
    private(set) var flow: DictationFlow.State = .idle {
        didSet {
            topBar.dictationPhase = flow.phase
            // Whatever ended the listening turn (the key, Escape, a failed start), the key machine forgets it.
            if oldValue.isListening, !flow.isListening { hotkey.turnEnded() }
        }
    }
    /// The local model's download and load: one state, mirrored into `SpeechEngineStatus` for the views.
    private var modelState = ModelPreparation.State.idle
    private var modelTask: Task<Void, Never>?
    private var lastModelToken: UInt64 = 0
    let parakeet = ParakeetEngine()
    let parakeetUltra = ParakeetEngine(.parakeetUltra)
    let cohereTranscribe2Nano = CohereLocalEngine(.cohereTranscribe2Nano)
    let cohereTranscribe2 = CohereLocalEngine(.cohereTranscribe2)
    let whisperKit = WhisperKitEngine()
    let whisper = WhisperCppEngine()
    let appleAnalyzer = AppleAnalyzerEngine()
    let apple = AppleSpeechEngine()
    let fasterWhisper = FasterWhisperEngine()
    let elevenLabs = ElevenLabsScribeEngine()
    let openAI = OpenAITranscribeEngine()
    let gemini = GeminiTranscribeEngine()
    let cohereCloud = CohereCloudEngine()
    private lazy var router = TranscriptionRouter(engines: TranscriptionEngineKind.allCases.map { engine($0) })
    /// The chosen engine for this turn, when it is ready.
    private var turnEngine: (any TranscriptionEngine)?
    /// The live session of a streaming engine (ElevenLabs) for this turn.
    private var turnStream: (any TranscriptionStream)?
    /// Active Apple on-device file recognition task, cancelled on `cancel()` or replacement.
    private var appleFileTask: OffMainAudioCallbacks.SpeechRecognitionHandle?
    private let insertionTracker = DictationInsertionTracker()

    /// Every engine ZEUS offers, by kind.
    func engine(_ kind: TranscriptionEngineKind) -> any TranscriptionEngine {
        switch kind {
        case .parakeet: parakeet
        case .parakeetUltra: parakeetUltra
        case .cohereTranscribe2Nano: cohereTranscribe2Nano
        case .cohereTranscribe2: cohereTranscribe2
        case .whisperKit: whisperKit
        case .whisper: whisper
        case .appleAnalyzer: appleAnalyzer
        case .apple: apple
        case .fasterWhisper: fasterWhisper
        case .elevenLabs: elevenLabs
        case .openAI: openAI
        case .gemini: gemini
        case .cohereCloud: cohereCloud
        }
    }

    /// Cheap, synchronous readiness for the moment a key goes down. SpeechAnalyzer's state comes
    /// from the last check (Settings and launch refresh it); everything else is a file or key check.
    func isReadyNow(_ kind: TranscriptionEngineKind) -> Bool {
        switch kind {
        case .parakeet: parakeet.isDownloaded
        case .parakeetUltra: parakeetUltra.isDownloaded
        case .cohereTranscribe2Nano: cohereTranscribe2Nano.isDownloaded
        case .cohereTranscribe2: cohereTranscribe2.isDownloaded
        case .whisperKit: whisperKit.isDownloaded
        case .whisper: whisper.isDownloaded
        case .appleAnalyzer: SpeechEngineBoard.shared.states[.appleAnalyzer] == .ready
        case .fasterWhisper: fasterWhisper.isDownloaded
        case .elevenLabs, .openAI, .gemini, .cohereCloud: CloudKeys.has(kind)
        case .apple: false
        }
    }

    /// The chosen speech engine when it is ready now, falling back across ready local engines
    /// in `EngineSelection.fallbackOrder` when the chosen local model is not downloaded yet; nil means Apple live.
    /// Cloud engines never auto-fallback to another cloud.
    var readyEngine: (any TranscriptionEngine)? {
        if settings.engine == .apple { return nil }
        if isReadyNow(settings.engine) { return engine(settings.engine) }
        guard !settings.engine.isCloud else { return nil }
        for fallback in EngineSelection.fallbackOrder where fallback != .apple && fallback != settings.engine {
            if isReadyNow(fallback) { return engine(fallback) }
        }
        return nil
    }

    /// Cached vocabulary so key-down never reads vocabulary.json 3x synchronously on MainActor.
    private var cachedVocabulary: Vocabulary?
    /// Background selected-text fallback probe for Chrome/Electron/VS Code during a listening turn.
    private var selectionProbeTask: Task<Void, Never>?

    private func loadCachedVocabulary() -> Vocabulary {
        if let cachedVocabulary { return cachedVocabulary }
        let loaded = store.vocabulary()
        cachedVocabulary = loaded
        return loaded
    }

    /// The person's vocabulary with the built-in names (Zeus, Jev, Claude, Codex, Murmure…).
    private var fullVocabulary: Vocabulary { DictationVocabularyPrompt.merged(loadCachedVocabulary()) }
    private var hints: [String] { DictationVocabularyPrompt.terms(loadCachedVocabulary()) }
    /// Rewrites text for AI modes. Injected so tests and snapshots never call a model.
    var rewrite: (String) async throws -> String = { $0 }

    init(topBar: TopBarModel, store: DictationStore) {
        self.topBar = topBar
        self.store = store
        speech.sttPathName = STTFlushLines.murmurTap
    }

    func start() {
        DictationHub.shared.controller = self
        watchForLock()
        RecorderPill.shared.attach(topBar)
        // Pruning only follows a clean read: a corrupt history file is set aside, never pruned around.
        if reloadModesAndHistory() { store.prune(olderThanDays: settings.keepDays) }
        nextAudioPrune = Date().addingTimeInterval(Self.audioPruneInterval)
        hotkey.keyProvider = { [weak self] in
            guard let self, self.settings.enabled, let key = self.settings.key else { return nil }
            return key
        }
        hotkey.directPressProvider = { [weak self] in self?.settings.selectedBehavior == .pressToToggle }
        hotkey.role = .dictation
        hotkey.onPress = { [weak self] in self?.handleDictationKeyPress() ?? false }
        hotkey.onRelease = { [weak self] in self?.handleDictationKeyRelease() }
        // A cancel reaches only a listening turn: a job that is transcribing or rewriting is not the key's to drop.
        hotkey.onCancel = { [weak self] in
            guard let self, self.flow.isListening else { return }
            self.cancel()
        }
        hotkey.onListenAccessMissing = { [weak self] in
            if let cue = KeyAccessNotice.cue(granted: false) {
                self?.topBar.show(.permission(cue.text, pane: cue.pane))
            }
        }
        hotkey.start()
        DictationCuePlayer.prepare()
        MurmurHoldPlayer.shared.preload()
        InstalledTalkCuePlayer.shared.preload()
        speech.onLevel = { [weak self] level in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.topBar.pushDictationLevel(level) } }
        }
        let ownership = ownership
        speech.onIdentifiedPartial = { [weak self] sessionID, generation, text in
            ownership.route(sessionID: sessionID, generation: generation, text: text,
                            enqueue: { work in DispatchQueue.main.async { MainActor.assumeIsolated(work) } },
                            write: { text in self?.topBar.dictationPartial = text })
        }
        topBar.transcribeFile = { [weak self] url in self?.transcribe(file: url) }
        topBar.chooseFileToTranscribe = { [weak self] in self?.chooseFile() }
        topBar.insertText = { text in Task { _ = await TextInserter.insert(text) } }
        // Load an already-downloaded Parakeet model early. WhisperKit prewarms on first explicit turn
        // so startup never triggers Argmax tokenizer network fetches.
        if settings.engine == .parakeet, parakeet.isDownloaded { prepareModel(announce: false, explicit: false) }
        if settings.engine == .parakeetUltra, parakeetUltra.isDownloaded { Task { try? await parakeetUltra.prepare(progress: nil) } }
        if settings.engine == .cohereTranscribe2Nano, cohereTranscribe2Nano.isDownloaded { cohereTranscribe2Nano.prewarm() }
        if settings.engine == .cohereTranscribe2, cohereTranscribe2.isDownloaded { cohereTranscribe2.prewarm() }
        Task { await SpeechEngineBoard.shared.refresh() }
    }

    private var effectiveBehavior: DictationBehavior {
        settings.selectedBehavior
    }

    /// Whether the press took: a begin that left the flow listening did, and so did a finish.
    private func handleDictationKeyPress() -> Bool {
        switch effectiveBehavior.actionOnPress(isDictating: flow.isListening) {
        case .begin:
            begin(pageCue: MurmurHoldCue.playsPageCue(effectiveBehavior))
            if !flow.isListening { endClassicHold() }
            return flow.isListening
        case .finish:
            finish()
            endClassicHold()
            return true
        }
    }

    private func handleDictationKeyRelease() {
        if effectiveBehavior.finishesOnRelease {
            holdReleaseShift = hotkey.dictationReleaseShift
            finish()
            endClassicHold()
        }
    }

    /// Downloads (first time) and loads Parakeet in the background. `explicit` is a click on Download;
    /// a key press or launch passes false, so a failed download is not retried on every dictation.
    func prepareModel(announce: Bool = true, explicit: Bool = true) {
        lastModelToken &+= 1
        modelEvent(.startRequested(token: lastModelToken, trigger: explicit ? .explicit : .automatic,
                                   downloaded: parakeet.isDownloaded, announce: announce))
    }

    /// Stops a Parakeet download or load that is running; the state returns to idle.
    func cancelModelPreparation() { modelEvent(.cancelRequested) }

    private func modelEvent(_ event: ModelPreparation.Event) {
        let (next, effects) = ModelPreparation.reduce(modelState, event)
        guard next != modelState || !effects.isEmpty else { return }
        modelState = next
        // Settings and onboarding read SpeechEngineStatus; it only mirrors the state.
        let status = SpeechEngineStatus.shared
        status.progress = ModelPreparation.progress(of: next)
        status.problem = ModelPreparation.problem(of: next)
        if case .ready = next { status.refresh(parakeet) }
        for effect in effects { perform(effect) }
    }

    private func perform(_ effect: ModelPreparation.Effect) {
        switch effect {
        case .startWork(let token, _):
            modelTask = Task { @MainActor [weak self] in
                guard let self else { return }
                do {
                    try await parakeet.prepare { fraction in
                        DispatchQueue.main.async { MainActor.assumeIsolated { self.modelEvent(.progress(token: token, fraction: fraction)) } }
                    }
                    modelEvent(.succeeded(token: token))
                    await SpeechEngineBoard.shared.refresh()
                } catch {
                    modelEvent(.failed(token: token, message: error.localizedDescription))
                }
            }
        case .cancelWork:
            modelTask?.cancel()
            modelTask = nil
            parakeet.cancelPreparation()
        case .announce(.downloading):
            topBar.show(.dictation("Downloading Parakeet, Apple speech meanwhile"))
        case .announce(.ready):
            topBar.show(.dictation("Parakeet is ready"))
        case .announce(.failed(let message)):
            // The live Settings card reads the board's message, so the reason stays on screen.
            SpeechEngineBoard.shared.message = "Parakeet download failed: \(message)"
            topBar.show(.dictation("Parakeet download failed, using Apple speech"))
        }
    }

    /// Returns false when a history file was unreadable (it was moved aside and a notice shown).
    @discardableResult
    func reloadModesAndHistory() -> Bool {
        cachedVocabulary = nil
        let store = self.store
        topBar.dictationModes = store.modes()
        let load = persistenceQueue.sync { store.loadHistory(limit: 500) }
        topBar.dictationHistory = load.records
        guard !load.isClean else { return true }
        let count = load.problems.count
        topBar.show(.dictation(count == 1
            ? "A dictation history file was damaged. Saved as .corrupt, nothing deleted"
            : "\(count) dictation history files were damaged. Saved as .corrupt, nothing deleted"))
        return false
    }

    /// Mode files live here as JSON, one per mode; edit or add files and ZEUS picks them up.
    var modesFolder: URL { store.root.appendingPathComponent("modes", isDirectory: true) }

    var topBarModel: TopBarModel { topBar }
    var captureHandlerInstalledForTesting: Bool { speech.onCaptureFailure != nil }
    /// Test seam: the speech input reports a capture failure the way its audio thread does.
    func deliverCaptureFailureForTesting(session: Int, origin: UInt64, failure: SpeechInput.CaptureFailure) {
        speech.onCaptureFailure?(session, origin, failure)
    }

    /// Saves a custom mode (or an edit of a built-in one) as its JSON file.
    func saveMode(_ mode: DictationMode) {
        do { try store.save(mode) } catch {
            topBar.show(.dictation("Couldn't save the mode"))
        }
        reloadModesAndHistory()
    }

    /// Removes a custom mode's file. A built-in mode comes back as its original.
    func deleteMode(key: String) {
        store.deleteMode(key: key)
        if topBar.selectedModeKey == key { topBar.selectedModeKey = "voice" }
        reloadModesAndHistory()
    }

    var vocabulary: Vocabulary {
        get { loadCachedVocabulary() }
        set {
            cachedVocabulary = newValue
            do { try store.save(newValue) } catch {
                topBar.show(.dictation("Couldn't save the vocabulary"))
            }
        }
    }

    // MARK: Microphone dictation

    /// Runs one event through `DictationFlow`, performs its effects, and says whether anything changed.
    @discardableResult
    private func apply(_ event: DictationFlow.Event) -> Bool {
        let before = flow
        let (next, effects) = DictationFlow.reduce(before, event)
        let sound = DictationCueRule.cue(for: event, before: before)
        flow = next
        if next.isListening != before.isListening {
            listeningLimit?.cancel()
            listeningLimit = next.isListening ? Task { [weak self, seconds = maxListeningSeconds] in
                try? await Task.sleep(for: .seconds(seconds))
                guard !Task.isCancelled else { return }
                self?.stopUnattended()
            } : nil
        }
        for effect in effects {
            switch effect {
            case .invalidateTurn:
                ownership.invalidate()
                insertionTracker.invalidate()
            case .releaseCapture:
                releaseCapture()
            case .busy:
                topBar.show(.dictation("Finish the current dictation first"))
            }
        }
        // After the effects, so a cancel blip plays once the microphone is already released.
        if let sound { cue(sound) }
        return next != before || !effects.isEmpty
    }

    /// Everything a running turn holds: the Escape monitor, the preview card, the recorder, the streaming
    /// session and the paused media.
    private func releaseCapture() {
        selectionProbeTask?.cancel()
        selectionProbeTask = nil
        removeEscape()
        // A cancelled turn must not leave its preview card waiting on screen.
        Self.dismissPreviewCard()
        speech.onCaptureFailure = nil
        speech.cancel()
        speech.onSamples = nil
        turnStream?.cancel()
        turnStream = nil
        InstalledTalkCuePlayer.shared.stopAmbient()
        resumeMedia()
        topBar.dictationPartial = ""
        topBar.dictationHasSelection = false
    }

    /// Page cues are Crystal and the other Settings sounds. A Command hold plays the shaped
    /// Classic files from the moment listening starts (`beginCapture`), at the page-cue level,
    /// with the quiet ambient bed while listening.
    private var classicHoldCue = false
    /// True after the start file has actually begun, so a refused start does not play the stop file alone.
    private var classicStartPlayed = false
    /// Set only by a hold-to-speak release, for the finish that follows it in the same call.
    /// Nil means this finish is not that release, so a later Shift does not press Return.
    private var holdReleaseShift: Bool?
    /// The Return decision of one finish, so a later paste of that same turn does not read the keys again.
    private var releaseReturn = (generation: UInt64(0), press: false)

    private func endClassicHold() {
        InstalledTalkCuePlayer.shared.stopAmbient()
        classicHoldCue = false
        classicStartPlayed = false
    }

    /// One gate for the classic edges and the ambient bed: dictation sounds, sound feedback, meeting, output mute.
    private func murmurAudible() -> MurmurHoldCue.Audibility {
        MurmurHoldCue.Audibility(
            dictationSounds: settings.sounds,
            soundsOn: ExtraPreferences.shared.soundsOn,
            meeting: MeetingState.active,
            outputMuted: topBar.outputMuted)
    }

    private func beginMurmurBed() {
        let audible = murmurAudible()
        guard MurmurHoldCue.playsAmbient(behavior: effectiveBehavior, listening: flow.isListening, audible: audible) else { return }
        InstalledTalkCuePlayer.shared.startAmbient(volume: Float(MurmurHoldCue.ambientUnit(cuePercent: settings.cueVolume)))
    }

    func begin(pageCue: Bool = true) {
        guard flow.canStartJob else { return }
        classicHoldCue = !pageCue
        classicStartPlayed = false
        ExplanationAudioArbitration.yieldToNewCapture()
        fallbackNote = nil
        let real = seams.access?(speech, settings)
        let speechAllowed = real?.speech ?? (SFSpeechRecognizer.authorizationStatus() == .authorized)
        let languageAvailable = real?.language ?? speech.configure(localeIdentifier: settings.language.localeIdentifier)
        if let override = seams.readyEngine { turnEngine = override() } else { turnEngine = readyEngine }
        // Key down: prewarm the active local/cloud speech model so weights and TLS are hot before release.
        (turnEngine as? ParakeetEngine)?.prewarm()
        (turnEngine as? CohereLocalEngine)?.prewarm()
        (turnEngine as? CohereCloudEngine)?.prewarm()
        (turnEngine as? WhisperKitEngine)?.prewarm()
        let local = turnEngine != nil
        // A local model only needs the microphone; Apple also needs Speech Recognition.
        let microphoneAllowed = real?.microphone ?? (AVCaptureDevice.authorizationStatus(for: .audio) == .authorized)
        // Apple recognition only runs on this Mac: a language without on-device support fails
        // closed (or is skipped when a local engine listens) instead of reaching Apple's servers.
        let appleOnDevice = speechAllowed && languageAvailable && (real?.onDevice ?? speech.supportsOnDevice)
        guard microphoneAllowed, appleOnDevice || local else {
            let reason: String
            if !microphoneAllowed {
                reason = local
                    ? "Allow Microphone access in System Settings > Privacy & Security > Microphone first."
                    : "Allow Microphone and Speech Recognition in Zeus setup first."
            } else if !speechAllowed {
                reason = "Allow Microphone and Speech Recognition in Zeus setup first."
            } else if languageAvailable {
                reason = "On-device speech recognition isn't available for this language. Nothing was recorded. Choose another language or a local engine."
            } else {
                reason = "Apple Speech is unavailable for the selected language on this Mac."
            }
            apply(.startFailed(reason: reason))
            endClassicHold()
            if seams.access == nil {
                if local {
                    let micAccess = VoicePermissions.microphoneOnlyAccess
                    if micAccess == .needsPrompt {
                        topBar.show(.dictation("Allow microphone access to dictate"))
                        Task { @MainActor in _ = await VoicePermissions.ensureMicrophoneOnly() }
                        return
                    }
                    if let cue = micAccess.deniedCue, let pane = micAccess.deniedPane {
                        topBar.show(.permission(cue, pane: pane))
                        return
                    }
                } else if !microphoneAllowed || !speechAllowed {
                    let voiceAccess = VoicePermissions.access
                    if voiceAccess == .needsPrompt {
                        topBar.show(.dictation("Allow microphone and speech access to dictate"))
                        Task { @MainActor in _ = await VoicePermissions.ensure(explicit: true) }
                        return
                    }
                    if let cue = voiceAccess.deniedCue, let pane = voiceAccess.deniedPane {
                        topBar.show(.permission(cue, pane: pane))
                        return
                    }
                }
            }
            topBar.show(.dictation(microphoneAllowed ? "Speech recognition is unavailable" : "Dictation needs the microphone"))
            return
        }
        if seams.readyEngine == nil, settings.engine == .parakeet, !parakeet.isDownloaded { prepareModel(explicit: false) }
        if appleOnDevice, seams.access == nil { speech.prewarmIfAuthorized() }
        // Apple runs alongside a local model for the live words in the notch. The audio is
        // always kept so the dictation can be reprocessed later with another engine.
        speech.recognizes = appleOnDevice
        speech.recordsSamples = true
        speech.deviceUID = settings.microphoneUID
        speech.onCaptureFailure = { [weak self] session, origin, failure in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.handleCaptureFailure(session: session, origin: origin, failure: failure) }
            }
        }
        useLocal = local
        targetApp = NSWorkspace.shared.frontmostApplication
        let insertionField = insertionTracker.beginTurn()
        mode = DictationMode.resolve(topBar.dictationModes, selectedKey: topBar.selectedModeKey,
                                     frontmostBundleID: targetApp?.bundleIdentifier, autoSwitch: settings.autoSwitch)
        if mode.usesAI { ClaudeRewriter.prewarmIfNeeded() }
        let windowCtx = TextInserter.activeWindowContext(for: targetApp)
        selection = mode.useSelectedText ? TextInserter.selectedText() : nil
        let turnHints = hints
        speech.contextualStrings = turnHints
        turnStream?.cancel()
        turnStream = (turnEngine as? any StreamingTranscriptionEngine)?.openStream(hints: turnHints, language: settings.language.localeIdentifier)
        if let stream = turnStream {
            speech.onSamples = { samples in stream.send(samples) }
        } else {
            speech.onSamples = nil
        }
        let turnGeneration = ownership.beginTurn()
        do {
            // The start cue sounds first: on key down, before the microphone warms up.
            speechTraceGeneration = speech.noteKeyDown(path: .murmurTap)
            let sessionID = try DictationCueRule.beginCapture(cue: { cue($0) }) {
                try seams.speechStart(speech, turnGeneration)
            }
            ownership.bind(speechSessionID: sessionID, generation: turnGeneration)
            turnContext = DictationTurnContext(
                generation: turnGeneration,
                mode: mode,
                targetApp: targetApp,
                selection: selection,
                useLocal: local,
                engine: turnEngine,
                insertionField: insertionField,
                windowTitle: windowCtx.windowTitle,
                browserURL: windowCtx.browserURL
            )
        } catch {
            speech.noteDelivered(generation: speechTraceGeneration)
            speech.onCaptureFailure = nil
            ownership.invalidate()
            insertionTracker.invalidate()
            turnStream?.cancel()
            turnStream = nil
            apply(.startFailed(reason: error.localizedDescription))
            endClassicHold()
            topBar.show(.dictation("Dictation could not start"))
            return
        }
        startedAt = Date()
        RecorderPill.markStarted(startedAt)
        topBar.dictationModeName = mode.name
        topBar.dictationModeSymbol = mode.symbol
        topBar.dictationHasSelection = (selection != nil)
        topBar.dictationPartial = ""
        apply(.micOpened(turn: turnGeneration))
        // Only in Edit Selection mode: if AX didn't expose the selection (Chrome, Electron, VS Code),
        // probe via a guarded transient Cmd+C while the person speaks. Code and Agent Prompt modes
        // use read-only AX selection only so VS Code never copies unselected lines and Terminal never beeps.
        selectionProbeTask?.cancel()
        selectionProbeTask = nil
        if mode.key == "edit", mode.useSelectedText, selection == nil, seams.access == nil {
            selectionProbeTask = Task { @MainActor [weak self] in
                guard let self else { return }
                let probed = await TextInserter.selectedTextWithFallback()
                guard !Task.isCancelled, self.ownership.owns(generation: turnGeneration),
                      let probed, !probed.isEmpty else { return }
                self.selection = probed
                if var ctx = self.turnContext, ctx.generation == turnGeneration {
                    ctx.selection = probed
                    self.turnContext = ctx
                }
                self.topBar.dictationHasSelection = true
            }
        }
        if classicHoldCue && classicStartPlayed { beginMurmurBed() }
        if let pause = seams.pauseMedia { pausedMedia = pause(topBar) }
        else if settings.pauseMedia { pausedMedia = topBar.pauseForDictation() }
        removeEscape()
        localEscapeMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.keyCode == 53 else { return event }
            let active = MainActor.assumeIsolated { self?.topBar.isDictating == true }
            guard active else { return event }
            MainActor.assumeIsolated { self?.cancel() }
            return nil
        }
        guard AccessibilityGate.trusted else { return }
        escapeMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.keyCode == 53 else { return }
            MainActor.assumeIsolated { self?.cancel() }
        }
    }

    /// Debug/E2E only (PLAN-QA7 P0 item J, "quiet hours"): while a real hold-to-dictate turn is
    /// already listening (key held via `begin()`), feeds a WAV file's audio into the exact same
    /// recorder/recognizer `finish()` reads from, instead of the live microphone -- so a
    /// quiet-hours run proves dictation, self-correction and auto-insert end to end without ever
    /// playing the phrase through the real speakers.
    func injectDictationFile(_ url: URL) async -> String {
        if topBar.isDictating { cancel() }
        for _ in 0..<60 {
            if flow == .idle { break }
            try? await Task.sleep(for: .milliseconds(50))
        }
        fallbackNote = nil
        let savedLocale = settings.language.localeIdentifier
        _ = speech.configure(localeIdentifier: "en-US")
        useLocal = false
        turnEngine = nil
        turnStream?.cancel()
        turnStream = nil
        speech.onSamples = nil
        speech.recognizes = true
        speech.recordsSamples = false
        targetApp = NSWorkspace.shared.frontmostApplication
        let insertionField = insertionTracker.beginTurn()
        mode = DictationMode.resolve(topBar.dictationModes, selectedKey: topBar.selectedModeKey,
                                     frontmostBundleID: targetApp?.bundleIdentifier, autoSwitch: settings.autoSwitch)
        selection = mode.useSelectedText ? TextInserter.selectedText() : nil
        speech.contextualStrings = hints
        let turnGeneration = ownership.beginTurn()
        // The file path must keep this generation. Zero never flushes stt-latency or stt-failure.
        speechTraceGeneration = DictateFileTrace.keep(speech.noteKeyDown(path: .murmurTap))
        let context = DictationTurnContext(generation: turnGeneration, mode: mode, targetApp: targetApp,
                                           selection: selection, useLocal: false, engine: nil,
                                           insertionField: insertionField, recordedSamples: false)
        let sessionID: Int
        do {
            sessionID = try speech.startInjectOnly(controllerGeneration: turnGeneration)
            ownership.bind(speechSessionID: sessionID, generation: turnGeneration)
            turnContext = context
        } catch {
            flushSpeechTrace()
            ownership.invalidate()
            insertionTracker.invalidate()
            _ = speech.configure(localeIdentifier: savedLocale)
            return "ERROR \(error.localizedDescription)"
        }
        startedAt = Date()
        RecorderPill.markStarted(startedAt)
        topBar.dictationModeName = mode.name
        topBar.dictationModeSymbol = mode.symbol
        topBar.dictationPartial = ""
        apply(.micOpened(turn: turnGeneration))
        guard flow.isListening else {
            flushSpeechTrace()
            _ = speech.configure(localeIdentifier: savedLocale)
            return "ERROR not listening (hold the dictation key first)"
        }
        let historyCountBefore = topBar.dictationHistory.count
        do {
            // Inject-only E2E/debug always ends here. Hands-free (latch) mode keeps the mic open
            // after key-up, so `finishesOnRelease` is false and left the turn stuck or half-heard.
            // A cancelled or replaced inject must not focus the target or finish a newer turn.
            let completion = DictationInjectCompletion(
                isCurrent: { [ownership] in ownership.owns(generation: context.generation) },
                sleep: { try? await Task.sleep(for: .milliseconds($0)) },
                feed: { [speech] in try await speech.injectFile(url: url, expectedSession: sessionID) },
                activate: { context.targetApp?.activate() },
                finish: { [weak self] in self?.finish() })
            guard try await completion.run() else {
                flushSpeechTrace()
                return "ERROR dictate-file superseded"
            }
            loop: for _ in 0..<240 {
                guard ownership.owns(generation: context.generation) else { break loop }
                switch flow {
                case .done, .failed, .idle: break loop
                default: try? await Task.sleep(for: .milliseconds(50))
                }
            }
            // Restoring the locale cancels the speech session: never do that to a newer turn's.
            guard ownership.owns(generation: context.generation) else { return "ERROR dictate-file superseded" }
            _ = speech.configure(localeIdentifier: savedLocale)
            let failure: String? = if case .failed(let message) = flow { message } else { nil }
            let history = topBar.dictationHistory.map {
                DictationFileInject.TurnSnapshot(inserted: $0.inserted, resultText: $0.result)
            }
            var field = TextInserter.focusedFieldText()
            var reply = DictationFileInject.replyAfterInject(historyCountBefore: historyCountBefore,
                                                             history: history,
                                                             failureMessage: failure,
                                                             fieldText: field)
            if reply == "ERROR paste not verified",
               let turn = DictationFileInject.turnFromInject(historyCountBefore: historyCountBefore, history: history),
               turn.inserted {
                context.targetApp?.activate()
                try? await Task.sleep(for: .milliseconds(200))
                guard ownership.owns(generation: context.generation) else { return "ERROR dictate-file superseded" }
                let again = releaseReturn.generation == context.generation
                    ? releaseReturn.press
                    : context.mode.autoSend
                _ = await deliver(turn.resultText, context: context, allowClipboardFallback: false, pressReturn: again)
                try? await Task.sleep(for: .milliseconds(400))
                guard ownership.owns(generation: context.generation) else { return "ERROR dictate-file superseded" }
                field = TextInserter.focusedFieldText()
                reply = DictationFileInject.replyAfterInject(historyCountBefore: historyCountBefore,
                                                             history: history,
                                                             failureMessage: failure,
                                                             fieldText: field)
            }
            return reply
        } catch {
            if ownership.owns(generation: context.generation) {
                flushSpeechTrace()
                _ = speech.configure(localeIdentifier: savedLocale)
            }
            return "ERROR \(error.localizedDescription)"
        }
    }

    /// Flushes stt-latency and stt-failure for the open dictate-file turn. A second call is a no-op.
    private func flushSpeechTrace() {
        let generation = speechTraceGeneration
        guard generation > 0 else { return }
        speech.noteDelivered(generation: generation)
    }

    /// A forgotten hands-free dictation ends itself after this long.
    var maxListeningSeconds: TimeInterval = 30 * 60
    private var listeningLimit: Task<Void, Never>?
    private var lockObservers: [NSObjectProtocol] = []

    /// The Mac locked, is going to sleep, or another user took the screen.
    func sessionDidLock() { stopUnattended() }

    /// Nobody is at the keyboard: keep the words, close the microphone, and never press Return.
    private func stopUnattended() {
        guard flow.isListening else { return }
        holdReleaseShift = nil
        finish(unattended: true)
        if flow.isListening { cancel() }
    }

    private func watchForLock() {
        guard lockObservers.isEmpty else { return }
        let stop: @Sendable (Notification) -> Void = { [weak self] _ in
            MainActor.assumeIsolated { self?.sessionDidLock() }
        }
        lockObservers.append(DistributedNotificationCenter.default().addObserver(
            forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main, using: stop))
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            lockObservers.append(NSWorkspace.shared.notificationCenter.addObserver(
                forName: name, object: nil, queue: .main, using: stop))
        }
    }

    func cancel() {
        appleFileTask?.cancel()
        appleFileTask = nil
        guard flow.isActive else { return }
        apply(.cancelRequested)
        endClassicHold()
        topBar.show(.dictation("Dictation cancelled"))
        pruneStoredAudioIfDue()
    }

    /// The microphone kept changing and capture gave up under a listening turn: end it and say why.
    /// Only the turn that opened this speech session may be ended; a late callback is dropped.
    func handleCaptureFailure(session: Int, origin: UInt64, failure: SpeechInput.CaptureFailure) {
        guard flow.isListening, ownership.accepts(sessionID: session, generation: origin) else { return }
        VoiceLog.log("listen", "dictation capture failed (\(failure)): the turn ended")
        apply(.cancelRequested)
        endClassicHold()
        topBar.show(.hint(CaptureFailureHint.text(for: failure)))
        pruneStoredAudioIfDue()
    }

    /// Test seam: opens a listening turn on `session` without the microphone. Returns the turn.
    func beginListeningForTesting(session: Int) -> UInt64 {
        let turn = ownership.beginTurn()
        ownership.bind(speechSessionID: session, generation: turn)
        apply(.micOpened(turn: turn))
        return turn
    }

    func finish(unattended: Bool = false) {
        let shiftAtRelease = holdReleaseShift
        holdReleaseShift = nil
        guard flow.isListening else { return }
        selectionProbeTask?.cancel()
        selectionProbeTask = nil
        topBar.dictationHasSelection = false
        // Everything below reads this turn's context, never the shared vars a replacement rewrites.
        guard let context = turnContext, ownership.owns(generation: context.generation) else { return }
        let pressReturn = !unattended && DictationPushToTalkReturn.pressesReturn(
            autoSend: context.mode.autoSend,
            holdRelease: shiftAtRelease != nil,
            shiftAtRelease: shiftAtRelease ?? false)
        releaseReturn = (context.generation, pressReturn)
        removeEscape()
        apply(.finishRequested)
        endClassicHold()
        let wallSeconds = Date().timeIntervalSince(startedAt)
        let audioMs = Int(wallSeconds * 1000)
        let released = Date()
        let generation = context.generation
        let speechSession = ownership.speechSession(for: generation)
        let traceGeneration = speechTraceGeneration
        let stream = turnStream
        // These values belong to this finish flow, never to a later controller turn.
        var correctionRequested = false
        var deliveryMessage: String?
        var emptyDiagnosis: STTEmptyTranscriptDiagnosis?
        var transcribeMs = 0
        // The speed log: release until the words are on their way into the app (ZeusCore.DictationLatency).
        let engineName = context.engine?.kind.rawValue ?? TranscriptionEngineKind.apple.rawValue
        let logTextReady: @MainActor (String) -> Void = { insertion in
            let latency = DictationLatency(releaseToTextMs: DictationLatency.milliseconds(from: released, to: Date()),
                                           transcribeMs: transcribeMs, audioMs: audioMs, engine: engineName, insertion: insertion)
            NSLog("[ZEUS] %@", latency.logLine)
        }
        let isCurrent: () -> Bool = { [ownership] in ownership.owns(generation: generation) }
        let review: ((String) async -> String?)? = settings.previewBeforeInsert
            ? { [self] text in
                reviewTimedOut = false
                let title = correctionRequested ? "Replace entire previous dictation" : context.mode.name
                return await Self.reviewWithTimeout(text, modeName: title, onTimeout: { [self] in
                    // Nobody answered: keep the words on the clipboard instead of losing them.
                    reviewTimedOut = true
                    let kept = DictationPreviewCard.shared.currentText
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(kept.isEmpty ? text : kept, forType: .string)
                })
            }
            : nil
        let flow = DictationFinishFlow(
            isCurrent: isCurrent,
            transcribe: { [self] in
                let heard = await transcribeTurn(
                    context: context,
                    stream: stream,
                    traceGeneration: traceGeneration,
                    speechSession: speechSession,
                    wallSeconds: wallSeconds
                )
                emptyDiagnosis = heard.diagnosis
                transcribeMs = DictationLatency.milliseconds(from: released, to: Date())
                return heard
            },
            closePartials: { [self] in
                ownership.retire(generation: generation)
                resumeMedia()
            },
            process: { [self] raw in
                if let replacement = TextInsertionReceipt.correctionPayload(raw) {
                    correctionRequested = true
                    // Only a command actually spoken by the person may request replacement.
                    // AI mode rewriting cannot invent a destructive cross-turn command.
                    return TranscriptPolish.prepareForInsert(fullVocabulary.apply(to: replacement))
                }
                return await process(raw, mode: context.mode, selection: context.selection,
                                     appName: context.targetApp?.localizedName,
                                     windowTitle: context.windowTitle, browserURL: context.browserURL,
                                     turn: generation, source: .live,
                                     isCurrent: isCurrent)
            },
            review: review,
            deliver: { [self] text in
                if correctionRequested {
                    let result = await deliverCorrection(text, context: context, restoreAfterPreview: review != nil)
                    deliveryMessage = result.message
                    return result.outcome
                }
                return await deliver(text, context: context, allowClipboardFallback: true,
                                     pressReturn: pressReturn, onTextReady: logTextReady)
            },
            onEmpty: { [self] in
                let diagnosis = emptyDiagnosis ?? .noSpeech
                VoiceLog.log("dictation", "transcript empty (\(diagnosis))")
                apply(.failed(turn: generation, reason: diagnosis.userMessage))
                topBar.show(.dictation(diagnosis.shortNotchMessage))
                pruneStoredAudioIfDue()
            },
            onDiscarded: { [self] in
                insertionTracker.invalidate()
                apply(.dismissed(turn: generation))
                topBar.show(.dictation(reviewTimedOut ? "No answer in 5 minutes. Text copied, press ⌘V to paste" : "Dictation discarded"))
                reviewTimedOut = false
                pruneStoredAudioIfDue()
            },
            onDelivered: { [self] raw, text, outcome, heard in
                let record = DictationRecord(duration: audioMs, processingTime: Int(Date().timeIntervalSince(released) * 1000),
                                             modeKey: context.mode.key, modeName: context.mode.name, rawResult: raw, result: text,
                                             appBundleID: context.targetApp?.bundleIdentifier, appName: context.targetApp?.localizedName,
                                             inserted: outcome == .pasted, engine: heard.engine.rawValue)
                // Metadata only: dictated words never go to the diagnostic log.
                VoiceLog.log("dictation", "transcript \(raw.count) characters, \(record.wordCount) words")
                switch outcome {
                case .pasted: VoiceLog.log("dictation", "inserted \(record.wordCount) words")
                case .copiedOnly: VoiceLog.log("dictation", "clipboard, not inserted")
                case .unconfirmed: VoiceLog.log("dictation", "replacement attempted, acknowledgment unavailable")
                }
                topBar.dictationHistory.insert(record, at: 0)
                apply(.succeeded(turn: generation))
                let trusted = AccessibilityGate.trusted
                if trusted {
                    UserDefaults.standard.set(true, forKey: STTAccessibilityTrustPolicy.previouslyGrantedDefaultsKey)
                }
                let copiedMessage = STTAccessibilityTrustPolicy.copiedOnlyMessage(
                    accessibilityTrusted: trusted,
                    previouslyGranted: UserDefaults.standard.bool(forKey: STTAccessibilityTrustPolicy.previouslyGrantedDefaultsKey)
                )
                let written = deliveryMessage ?? (outcome == .pasted ? "\(record.wordCount) words written" : copiedMessage)
                let base = heard.note.map { "\($0) \(written)." } ?? written
                topBar.show(.dictation(base))
                // Persist meta.json, audio.wav, and periodic prune on a serial queue off MainActor
                // so back-to-back dictation stays instant and save/delete/playback never race.
                let store = self.store
                let samples = heard.samples
                let shouldPrune = Date() >= nextAudioPrune
                if shouldPrune { nextAudioPrune = Date().addingTimeInterval(Self.audioPruneInterval) }
                let keepDays = settings.keepDays
                persistenceQueue.async { [weak self] in
                    var saveFailed = false
                    do { try store.save(record) } catch { saveFailed = true }
                    if !samples.isEmpty {
                        do { try store.saveAudio(samples, for: record.id) } catch { saveFailed = true }
                    }
                    if shouldPrune { store.prune(olderThanDays: keepDays) }
                    if saveFailed {
                        Task { @MainActor [weak self] in
                            self?.topBar.show(.dictation("\(base) Couldn't save to history."))
                        }
                    }
                }
            })
        Task { @MainActor in _ = await flow.run() }
    }

    /// Said with the result when the chosen engine failed and Apple took over.
    private var fallbackNote: String?

    /// How long the "Check before writing" card may wait before the turn is discarded, so an
    /// unanswered card can never leave the phase stuck in `.transcribing`.
    private static let reviewTimeoutSeconds = 300
    /// Old audio is dropped again while the app stays open. A turn end checks this, and the
    /// gap stops a burst of turns from reading the whole history each time.
    private static let audioPruneInterval: TimeInterval = 15 * 60
    private var nextAudioPrune = Date.distantPast

    private func pruneStoredAudioIfDue(now: Date = Date()) {
        guard now >= nextAudioPrune else { return }
        nextAudioPrune = now.addingTimeInterval(Self.audioPruneInterval)
        let store = self.store
        let keepDays = settings.keepDays
        persistenceQueue.async { store.prune(olderThanDays: keepDays) }
    }
    /// Set when the last preview card timed out, so the toast says the text was copied.
    private var reviewTimedOut = false

    /// The preview card's answer, or nil (discard) when nobody answers in time; `onTimeout` runs first then.
    private static func reviewWithTimeout(_ text: String, modeName: String,
                                          onTimeout: @escaping @MainActor @Sendable () -> Void) async -> String? {
        await withCheckedContinuation { (continuation: CheckedContinuation<String?, Never>) in
            let gate = ReviewAnswerGate(continuation)
            let timer = Task { @MainActor in
                try? await Task.sleep(for: .seconds(reviewTimeoutSeconds))
                guard !Task.isCancelled else { return }
                // Timeout wins: close the card itself so its review task resolves and no stale
                // card is left to overlap a later review.
                if gate.resolve(nil) {
                    onTimeout()
                    dismissPreviewCard()
                }
            }
            Task { @MainActor in
                let answer = await DictationPreviewCard.shared.review(text, modeName: modeName)
                timer.cancel()
                gate.resolve(answer)
            }
        }
    }

    /// Closes a visible preview card through its own Cancel path, which resumes its review.
    private static func dismissPreviewCard() {
        // `NSApp` is only nil without a running app (tests, headless): nothing to dismiss then.
        for window in NSApp?.windows ?? [] {
            if let panel = window as? PreviewPanel, panel.isVisible { _ = panel.onKey(.cancel) }
        }
    }

    /// The chosen engine's text when it is in use, else Apple's live transcript. An engine error
    /// never loses the dictation: ready local engines or Apple rescue the turn, and empty turns
    /// report the true microphone or engine diagnosis.
    /// Runs for `context`'s turn only: once cancelled or replaced it touches no shared state.
    private func transcribeTurn(context: DictationTurnContext,
                                stream: (any TranscriptionStream)?,
                                traceGeneration: Int,
                                speechSession: Int?,
                                wallSeconds: TimeInterval = 0) async -> DictationFinishFlow.Heard {
        let isCurrent: () -> Bool = { [ownership] in ownership.owns(generation: context.generation) }
        // A ready local engine makes the final text, so release does not wait for Apple's second pass.
        // `speechSession` is the capture this finish opened. A newer dictation keeps its microphone.
        let live = await seams.speechStop(speech, !(context.useLocal && context.engine != nil), speechSession)
        guard isCurrent() else {
            speech.noteDelivered(generation: traceGeneration)
            return .init(text: "", engine: .apple, samples: [])
        }
        speech.onCaptureFailure = nil
        let samples = ownership.speechSession(for: context.generation).map { speech.takeSamples(owning: $0) } ?? []
        speech.onSamples = nil
        turnStream = nil

        let signal = STTAudioSignalReport.analyze(samples: samples)
        let integrity: STTCaptureIntegrity = context.recordedSamples
            ? STTCaptureIntegrityPolicy.assess(wallSeconds: wallSeconds, capturedSeconds: signal.durationSeconds)
            : .intact
        let truncatedNote: String? = if case .truncated = integrity { "Audio cut out partway through." } else { nil }
        let trimmedLive = live.trimmingCharacters(in: .whitespacesAndNewlines)

        // When capture recorded audio and starved or delivered only digital silence, report the
        // microphone diagnosis directly instead of wasting decode time on zeros.
        if context.recordedSamples, trimmedLive.isEmpty {
            if case .starved = integrity {
                stream?.cancel()
                speech.noteDelivered(generation: traceGeneration)
                return .init(text: "", engine: context.engine?.kind ?? .apple, samples: samples, diagnosis: .starvedCapture)
            }
            if signal.isDigitalSilence && signal.durationSeconds >= 0.2 {
                stream?.cancel()
                speech.noteDelivered(generation: traceGeneration)
                return .init(text: "", engine: context.engine?.kind ?? .apple, samples: samples, diagnosis: .digitalSilence)
            }
        }

        guard context.useLocal, let engine = context.engine, !samples.isEmpty else {
            stream?.cancel()
            let cloudNote = !context.useLocal && settings.engine.isCloud
                ? "\(settings.engine.title) needs its key, Apple took over." : nil
            let combinedNote = [cloudNote, truncatedNote].compactMap { $0 }.joined(separator: " ")
            let diagnosis: STTEmptyTranscriptDiagnosis? = trimmedLive.isEmpty && context.recordedSamples
                ? STTEmptyTranscriptDiagnosis.diagnose(integrity: integrity, signal: signal, engineError: nil)
                : nil
            speech.noteDelivered(generation: traceGeneration)
            return .init(text: live, engine: .apple, samples: samples,
                         note: combinedNote.isEmpty ? nil : combinedNote, diagnosis: diagnosis)
        }
        let (text, kind, engineNote, engineError) = await resolve(
            engine: engine,
            stream: stream,
            samples: samples,
            live: live,
            sourceText: context.mode.useSelectedText ? context.selection : nil,
            isCurrent: isCurrent
        )
        let trimmedText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let combinedNote = [engineNote, truncatedNote].compactMap { $0 }.joined(separator: " ")
        let diagnosis: STTEmptyTranscriptDiagnosis? = trimmedText.isEmpty
            ? STTEmptyTranscriptDiagnosis.diagnose(integrity: integrity, signal: signal, engineError: engineError)
            : nil
        speech.noteDelivered(generation: traceGeneration)
        return .init(text: text, engine: kind, samples: samples,
                     note: combinedNote.isEmpty ? nil : combinedNote, diagnosis: diagnosis)
    }

    /// Runs the chosen engine (or finishes its live stream), then applies the fallback decision.
    /// Returns the text, the engine that produced it, a takeover note, and any primary engine error.
    /// `isCurrent` is false once a dictation turn was cancelled or replaced: no stale toast then.
    private func resolve(engine: any TranscriptionEngine, stream: (any TranscriptionStream)?, samples: [Float],
                         live: String, sourceText: String? = nil,
                         isCurrent: () -> Bool = { true }) async -> (String, TranscriptionEngineKind, String?, String?) {
        let language = settings.language.localeIdentifier
        let outcome: DictationFallback.Outcome
        var primaryError: String?
        do {
            let text: String
            if let stream {
                text = try await stream.finish()
            } else if let geminiEngine = engine as? GeminiTranscribeEngine, let sourceText, !sourceText.isEmpty {
                text = try await geminiEngine.transcribe(samples: samples, hints: hints, language: language,
                                                         smartOverride: nil, diarize: false, sourceText: sourceText)
            } else {
                text = try await engine.transcribe(samples: samples, hints: hints, language: language)
            }
            outcome = .text(text)
        } catch {
            primaryError = error.localizedDescription
            outcome = .failed(error.localizedDescription)
            if isCurrent() { SpeechEngineBoard.shared.message = "\(engine.kind.title): \(error.localizedDescription)" }
        }
        switch DictationFallback.decide(chosen: engine.kind, outcome: outcome, live: live) {
        case .keep(let text):
            return (text, engine.kind, nil, nil)
        case .useLive(let text, let toast):
            if let toast, isCurrent() { topBar.show(.dictation(toast)) }
            return (text, .apple, toast.map { _ in "\(engine.kind.title) failed, Apple took over." }, nil)
        case .retranscribe(let toast):
            let readyLocals = Set(TranscriptionEngineKind.allCases.filter { !$0.isCloud && $0 != .apple && isReadyNow($0) })
            let appleAvailable = VoicePermissions.speech == .authorized && speech.supportsOnDevice
            let candidates = STTRecoveryFallbackPolicy.fallbackCandidates(
                after: engine.kind,
                readyLocalEngines: readyLocals,
                appleOnDeviceAvailable: appleAvailable
            )
            if !candidates.isEmpty, isCurrent() {
                let first = candidates[0]
                let recoveryToast = first == .apple ? toast : "\(engine.kind.title) failed, trying \(first.title)"
                topBar.show(.dictation(recoveryToast))
            }
            for candidate in candidates {
                guard isCurrent() else { return ("", engine.kind, nil, primaryError) }
                do {
                    let fallbackText = try await self.engine(candidate).transcribe(samples: samples, hints: hints, language: language)
                    let trimmed = fallbackText.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty {
                        let taker = candidate == .apple ? "Apple" : candidate.title
                        return (trimmed, candidate, "\(engine.kind.title) failed, \(taker) took over.", nil)
                    }
                } catch {
                    VoiceLog.log("dictation", "fallback \(candidate.rawValue) failed: \(error.localizedDescription)")
                }
            }
            return ("", engine.kind, nil, primaryError)
        case .nothing:
            return ("", engine.kind, nil, primaryError)
        }
    }

    /// Voice turns (talk key, hands-free) through the chosen engine, when "Use for voice commands
    /// too" is on and the engine is ready. nil keeps Apple's live recognition.
    var voiceEngine: (any TranscriptionEngine)? {
        settings.engineForVoice ? readyEngine : nil
    }

    /// Warms an already-downloaded local model or cloud TLS on talk key-down so weights are ready on release.
    func warmVoiceEngine(_ engine: (any TranscriptionEngine)?) {
        (engine as? ParakeetEngine)?.prewarm()
        (engine as? CohereLocalEngine)?.prewarm()
        (engine as? CohereCloudEngine)?.prewarm()
        (engine as? WhisperKitEngine)?.prewarm()
    }

    /// Opens a live streaming transcription session on talk key-down when the chosen engine supports streaming
    /// (Cohere Transcribe 2, Parakeet, ElevenLabs) so speech decodes while the user talks.
    func openVoiceStream(for engine: any TranscriptionEngine) -> (any TranscriptionStream)? {
        guard let streaming = engine as? any StreamingTranscriptionEngine else { return nil }
        let hints = DictationVocabularyPrompt.terms(fullVocabulary)
        return streaming.openStream(hints: hints, language: settings.language.localeIdentifier)
    }

    /// A voice turn's recording through `engine` (reusing its live stream when available), falling back to another ready engine or Apple's live words.
    func transcribeVoice(
        samples: [Float],
        live: String,
        with engine: any TranscriptionEngine,
        stream: (any TranscriptionStream)? = nil
    ) async -> String {
        guard !samples.isEmpty else {
            stream?.cancel()
            return live
        }
        let (text, _, _, _) = await resolve(engine: engine, stream: stream, samples: samples, live: live)
        return fullVocabulary.apply(to: TranscriptPolish.tidy(text))
    }

    /// Vocabulary fixes, snippet expansion, then the mode's AI rewrite if it has one. A failed rewrite keeps your words.
    private func process(_ raw: String, mode: DictationMode, selection: String?, appName: String?,
                         windowTitle: String? = nil, browserURL: String? = nil,
                         turn: UInt64, source: DictationFlow.Source,
                         isCurrent: () -> Bool = { true }, didEnterRewriting: () -> Void = {}) async -> String {
        // P0 item D, QA7: fix a self-correction ("no wait", "actually", "sorry", "scratch that"
        // ...) before anything else touches the text, so only the corrected version gets to AI
        // rewriting or insertion.
        var fixed = TranscriptPolish.prepareForInsert(fullVocabulary.apply(to: raw))
        if !TopBarStyle.isSnapshot, !StartupPolicy.current.isQA {
            let trimmedTrigger = fixed.trimmingCharacters(in: CharacterSet.punctuationCharacters.union(.whitespacesAndNewlines))
            if let expanded = SnippetStore.shared.expand(trigger: fixed)
                ?? (!trimmedTrigger.isEmpty ? SnippetStore.shared.expand(trigger: trimmedTrigger) : nil) {
                fixed = expanded
            }
        }
        guard mode.usesAI else { return fixed }
        guard isCurrent() else { return fixed }
        // The flow refuses when another job owns the phase: the words go in as they were heard.
        guard apply(.rewriteStarted(turn: turn, source: source)) else { return fixed }
        didEnterRewriting()
        let prompt = mode.buildPrompt(transcript: fixed, selectedText: selection,
                                      clipboard: mode.useClipboard ? NSPasteboard.general.string(forType: .string) : nil,
                                      appName: appName,
                                      windowTitle: windowTitle,
                                      browserURL: browserURL)
        do {
            let rewritten = try await rewrite(prompt).trimmingCharacters(in: .whitespacesAndNewlines)
            return rewritten.isEmpty ? fixed : rewritten
        } catch {
            if isCurrent() { topBar.show(.dictation("AI rewrite failed, pasted your words")) }
            return fixed
        }
    }

    /// What the delivery gate says right now for `context`'s turn: `.abort` once the turn was
    /// cancelled or replaced, else the target's live state (PID and bundle ID, fail closed).
    private func deliveryVerdict(for context: DictationTurnContext, allowClipboardFallback: Bool) -> TextInserter.DeliveryGate.Action {
        guard ownership.owns(generation: context.generation) else { return .abort }
        let target = context.targetApp.map { TextInserter.DeliveryGate.identity(of: $0) }
        return TextInserter.DeliveryGate.verdict(
            target: target, terminated: context.targetApp?.isTerminated ?? true,
            probe: TextInserter.DeliveryGate.live, allowClipboardFallback: allowClipboardFallback)
    }

    private func deliver(_ text: String, context: DictationTurnContext, allowClipboardFallback: Bool,
                         pressReturn: Bool, onTextReady: (@MainActor (String) -> Void)? = nil) async -> TextInserter.Outcome {
        // A new ordinary turn supersedes any older replacement receipt, even on clipboard fallback.
        insertionTracker.invalidate()
        // Hold Shift while releasing to press Return after pasting.
        // Paste where the person was, even if the notch took a click meanwhile.
        if let app = context.targetApp, app != NSWorkspace.shared.frontmostApplication {
            app.activate()
            // The preview card had focus: only type once the target app is truly in front.
            let back = await FrontmostHandoff.waitUntilFrontmost(
                target: app.bundleIdentifier, current: { NSWorkspace.shared.frontmostApplication?.bundleIdentifier },
                sleep: { try? await Task.sleep(for: .milliseconds(40)) })
            guard ownership.owns(generation: context.generation) else { return .copiedOnly }
            if !back {
                if allowClipboardFallback {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                }
                return .copiedOnly
            }
        }
        // Only a target that is still alive, frontmost and focused gets an automatic paste.
        // A warm run often misses that gate after the first ok. The field that already
        // holds text is still written. A writable focused field is the next try.
        // Clipboard-only stays inserted false.
        switch deliveryVerdict(for: context, allowClipboardFallback: allowClipboardFallback) {
        case .paste:
            break
        case .clipboardOnly:
            if writeWarmField(text, context: context, onTextReady: onTextReady) { return .pasted }
            if insertFocusedField(text, context: context, onTextReady: onTextReady) { return .pasted }
            if allowClipboardFallback {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
            }
            return .copiedOnly
        case .abort:
            return .copiedOnly
        }
        // `pressReturn` was decided on the push-to-talk release, or by the mode. The modifiers now are not it.
        let before = insertionTracker.prepareInsertion(in: context.insertionField)
        // The same verdict is asked again at every delayed paste, Return and typed piece.
        let check: TextInserter.DeliveryCheck = { [self] in
            let verdict = deliveryVerdict(for: context, allowClipboardFallback: allowClipboardFallback)
            if verdict == .paste, let field = context.insertionField, !insertionTracker.matchesFocus(field) {
                return allowClipboardFallback ? .clipboardOnly : .abort
            }
            return verdict
        }
        let outcome: TextInserter.Outcome
        if KeystrokeTyping.shouldType(bundleID: context.targetApp?.bundleIdentifier, alwaysType: settings.alwaysType, typedApps: settings.typedApps) {
            onTextReady?("type")
            outcome = await TextInserter.type(text, pressReturn: pressReturn, deliveryCheck: check)
        } else {
            outcome = await TextInserter.insert(text, pressReturn: pressReturn, restoreClipboard: settings.restoreClipboard,
                                                deliveryCheck: check, onPasteKey: { onTextReady?("paste") })
        }
        if outcome == .pasted, check() == .paste {
            // Acknowledge asynchronously so the 120 ms AX readback does not delay turn completion or back-to-back dictation.
            let targetField = context.insertionField
            Task { @MainActor [weak self] in
                guard let self else { return }
                await self.insertionTracker.acknowledge(text, before: before, target: targetField,
                                                        sendsReturn: pressReturn, isCurrent: { check() == .paste })
            }
        }
        if outcome != .pasted, writeWarmField(text, context: context, onTextReady: onTextReady) {
            return .pasted
        }
        if outcome != .pasted, insertFocusedField(text, context: context, onTextReady: onTextReady) {
            return .pasted
        }
        return outcome
    }

    /// Puts the words in the focused field, or the field this turn started in.
    /// A miss leaves the clipboard path to the caller and does not count as inserted.
    private func writeWarmField(_ text: String, context: DictationTurnContext,
                                onTextReady: (@MainActor (String) -> Void)?) -> Bool {
        guard ownership.owns(generation: context.generation) else { return false }
        guard WarmFieldWriter.write(text, captured: context.insertionField?.element,
                                    target: context.targetApp.map(TextInserter.DeliveryGate.identity(of:))) else { return false }
        if settings.restoreClipboard { TextInserter.restorePendingOriginal() }
        onTextReady?("field")
        return true
    }

    /// Writes into the turn's field, or the target app's focused one, when it can take text.
    private func insertFocusedField(_ text: String, context: DictationTurnContext,
                                    onTextReady: (@MainActor (String) -> Void)?) -> Bool {
        let field = TextInserter.fallbackField(captured: context.insertionField?.element,
                                               target: context.targetApp.map(TextInserter.DeliveryGate.identity(of:)))
        let choice = FocusedFieldWrite.choose(turnCurrent: ownership.owns(generation: context.generation),
                                              fieldWritable: field.map { AXFinder.isSettable($0, kAXValueAttribute) } ?? false)
        guard choice == .writeField, let field, TextInserter.writeField(text, into: field) else { return false }
        if settings.restoreClipboard { TextInserter.restorePendingOriginal() }
        onTextReady?("field")
        return true
    }

    /// A correction replaces the entire last acknowledged turn, never a guessed earlier word.
    /// Unsupported fields receive an explicit select-and-paste recovery instead of deletion.
    private func deliverCorrection(_ text: String, context: DictationTurnContext, restoreAfterPreview: Bool) async
        -> (outcome: TextInserter.Outcome, message: String) {
        let isCurrent = { [ownership] in ownership.owns(generation: context.generation) }
        guard isCurrent() else { return (.copiedOnly, "Correction cancelled") }
        // The optional preview can temporarily take focus. Restore only the original app; the
        // retained element and exact owned range still have to pass the replacement executor.
        if restoreAfterPreview, let app = context.targetApp, app != NSWorkspace.shared.frontmostApplication {
            app.activate()
            _ = await FrontmostHandoff.waitUntilFrontmost(
                target: app.bundleIdentifier, current: { NSWorkspace.shared.frontmostApplication?.bundleIdentifier },
                sleep: { try? await Task.sleep(for: .milliseconds(40)) })
        }
        guard isCurrent() else { return (.copiedOnly, "Correction cancelled") }
        let result = await insertionTracker.correct(text, target: context.insertionField, isCurrent: isCurrent)
        guard isCurrent() else { return (.copiedOnly, "Correction cancelled") }
        switch result {
        case .replaced:
            return (.pasted, "Replaced the entire previous dictation")
        case .unavailable:
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            return (.copiedOnly, "Couldn't verify the previous dictation. Replacement copied; select the entire previous dictation, then press ⌘V.")
        case .unconfirmed:
            return (.unconfirmed, "Correction could not be confirmed. Check the field before retrying; the replacement is in history.")
        case .superseded:
            return (.copiedOnly, "Correction cancelled")
        }
    }

    private func removeEscape() {
        if let escapeMonitor { NSEvent.removeMonitor(escapeMonitor) }
        escapeMonitor = nil
        if let localEscapeMonitor { NSEvent.removeMonitor(localEscapeMonitor) }
        localEscapeMonitor = nil
    }

    private func resumeMedia() {
        guard let source = pausedMedia else { return }
        pausedMedia = nil
        topBar.resumeAfterDictation(source)
    }

    /// Start, stop and cancel sounds (DictationCueRule says when). Played on the key press and release
    /// themselves, not after transcription, so they mark the moment the microphone opens and closes.
    /// A Command hold plays the shaped Classic file at that same moment and runs the ambient bed while listening.
    private func cue(_ phase: DictationCuePhase) {
        if phase != .start {
            InstalledTalkCuePlayer.shared.stopAmbient()
        }
        let decision = MurmurHoldCue.audible(MurmurHoldCue.play(
            phase: phase,
            classicFiles: classicHoldCue,
            dictationSounds: settings.sounds,
            soundsOn: ExtraPreferences.shared.soundsOn,
            meeting: MeetingState.active,
            muted: ZeusSound.isMutedForTesting || topBar.outputMuted,
            styleIsNone: settings.cueStyle == .none,
            volumePercent: settings.cueVolume
        ), startAlreadyPlayed: classicStartPlayed)
        switch decision {
        case .classic(let kind, let volume):
            let played = MurmurHoldPlayer.shared.play(kind, volumePercent: volume)
            if kind == .start, played { classicStartPlayed = true }
            if kind == .end { classicStartPlayed = false }
        case .page:
            DictationCuePlayer.play(phase)
        case .silent:
            break
        }
    }

    // MARK: History: reprocess and corrections

    /// Runs a past dictation again with another mode, and with another engine when its audio
    /// was kept. The history entry is replaced; nothing is pasted.
    @discardableResult
    func reprocess(_ id: String, modeKey: String, engine: TranscriptionEngineKind?) async -> DictationRecord? {
        let store = self.store
        guard let record = topBar.dictationHistory.first(where: { $0.id == id }) ?? persistenceQueue.sync(execute: { store.load(id: id) }),
              let newMode = topBar.dictationModes.first(where: { $0.key == modeKey }) else { return nil }
        // A live dictation owns the phase: never start or reset anything beside it.
        guard !topBar.isDictating else {
            topBar.show(.dictation("Finish the current dictation first"))
            return nil
        }
        let started = Date()
        // This call owns the phase only once the flow accepted its `.rewriting`, and only while no
        // dictation turn has begun since (every turn bumps the generation).
        let turn = ownership.beginTurn()
        var enteredRewriting = false
        var raw: String?
        if let engine, let samples = persistenceQueue.sync(execute: { store.audio(for: id) }) {
            raw = try? await router.transcribe(samples: samples, preferred: engine, hints: hints, language: settings.language.localeIdentifier).text
        }
        let isStillCurrent = { [ownership] in ownership.owns(generation: turn) }
        guard isStillCurrent(), !topBar.isDictating else { return nil }
        let text = await process(raw ?? record.rawResult, mode: newMode, selection: nil, appName: record.appName,
                                 turn: turn, source: .history,
                                 isCurrent: isStillCurrent,
                                 didEnterRewriting: { enteredRewriting = true })
        if enteredRewriting { apply(.dismissed(turn: turn)) }
        guard isStillCurrent() else { return nil }
        let updated = record.reprocessed(mode: newMode, rawResult: raw, result: text,
                                         engine: raw == nil ? nil : engine?.rawValue,
                                         processingTime: Int(Date().timeIntervalSince(started) * 1000))
        replace(updated)
        return updated
    }

    /// Saves a hand-corrected result and returns what the vocabulary could learn from it.
    func correct(_ id: String, to text: String) -> VocabularyCapture.Suggestion {
        guard var record = topBar.dictationHistory.first(where: { $0.id == id }) else { return .init(replacements: [], words: []) }
        let suggestion = VocabularyCapture.suggest(original: record.result, corrected: text)
        record.result = text
        replace(record)
        return suggestion
    }

    func learn(_ suggestion: VocabularyCapture.Suggestion) {
        let merged = VocabularyCapture.merge(suggestion, into: vocabulary)
        vocabulary = merged
        topBar.vocabularyDraft = merged.editableText
    }

    func hasAudio(_ id: String) -> Bool {
        let store = self.store
        return persistenceQueue.sync { store.hasAudio(for: id) }
    }

    func audioData(for id: String) -> Data? {
        let store = self.store
        return persistenceQueue.sync { store.readAudio(id: id) }
    }

    func deleteRecord(_ id: String) {
        topBar.dictationHistory.removeAll { $0.id == id }
        let store = self.store
        persistenceQueue.async { store.delete(id) }
    }

    private func replace(_ record: DictationRecord) {
        let store = self.store
        do { try persistenceQueue.sync { try store.save(record) } } catch {
            topBar.show(.dictation("Couldn't save the change to history"))
        }
        if let index = topBar.dictationHistory.firstIndex(where: { $0.id == record.id }) {
            topBar.dictationHistory[index] = record
        }
    }

    /// Makes a mode the default, by key or name ("email", "Email"). Unknown keys are ignored.
    func selectMode(_ key: String) {
        guard let match = topBar.dictationModes.first(where: { $0.key == key || $0.name.lowercased() == key.lowercased() }) else {
            topBar.show(.dictation("No mode called \(key)"))
            return
        }
        topBar.selectedModeKey = match.key
        topBar.show(.dictation("Mode: \(match.name)"))
    }

    /// Cycles to the next dictation mode, updating the live listening turn in place if one is active.
    func cycleActiveMode() {
        let modes = topBar.dictationModes
        guard !modes.isEmpty else { return }
        let currentKey = flow.isListening ? (turnContext?.mode.key ?? mode.key) : topBar.selectedModeKey
        let currentIndex = modes.firstIndex(where: { $0.key == currentKey }) ?? 0
        let next = modes[(currentIndex + 1) % modes.count]
        topBar.selectedModeKey = next.key
        if flow.isListening {
            mode = next
            turnContext?.mode = next
            if next.useSelectedText, selection == nil {
                let grabbed = TextInserter.selectedText()
                selection = grabbed
                turnContext?.selection = grabbed
            }
            topBar.dictationModeName = next.name
            topBar.dictationModeSymbol = next.symbol
            topBar.dictationHasSelection = next.useSelectedText && ((turnContext?.selection ?? selection)?.isEmpty == false)
            if next.usesAI { ClaudeRewriter.prewarmIfNeeded() }
        }
    }

    /// For links and shortcuts: start, or finish if already listening (hands-free style).
    func toggle() {
        if flow.isListening { finish() } else { begin() }
    }

    // MARK: File transcription

    private func chooseFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.audio, .movie]
        panel.allowsMultipleSelection = false
        NSApp.activate()
        if panel.runModal() == .OK, let url = panel.url { transcribe(file: url) }
    }

    func transcribe(file url: URL) {
        // A file never starts beside a live turn or another file: it would take the phase from a
        // microphone that is still recording.
        guard flow.canStartJob else {
            topBar.show(.dictation("Finish the current dictation first"))
            return
        }
        let turn = ownership.beginTurn()
        topBar.dictationModeName = "File"
        topBar.dictationModeSymbol = "doc.text"
        apply(.fileRequested(turn: turn))
        if let engine = readyEngine {
            transcribeLocally(file: url, with: engine, turn: turn)
            return
        }
        transcribeWithApple(file: url, turn: turn)
    }

    private func transcribeLocally(file url: URL, with engine: any TranscriptionEngine, turn: UInt64) {
        let started = Date()
        let vocabulary = fullVocabulary
        let hints = hints
        Task { @MainActor in
            let loaded = await Task.detached { Result { try AudioSamples.load(url) } }.value
            // Cancelled (or replaced) while the file was read: leave the phase and clipboard alone.
            guard flow.turn == turn else { return }
            let samples: [Float]
            switch loaded {
            case .success(let read): samples = read
            case .failure(let error):
                // Apple reads the file itself below; say why our reader could not.
                topBar.show(.dictation("Couldn't read the file here: \(error.localizedDescription)"))
                samples = []
            }
            let heard = try? await engine.transcribe(samples: samples, hints: hints, language: settings.language.localeIdentifier)
            guard flow.turn == turn else { return }
            guard let text = heard, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                transcribeWithApple(file: url, turn: turn)
                return
            }
            let fixed = vocabulary.apply(to: TranscriptPolish.tidy(text))
            let record = DictationRecord(duration: samples.count / 16, processingTime: Int(Date().timeIntervalSince(started) * 1000),
                                         modeKey: "file", modeName: url.lastPathComponent, rawResult: text, result: fixed,
                                         source: "file", engine: engine.kind.rawValue)
            var saved = true
            let store = self.store
            do { try persistenceQueue.sync { try store.save(record) } } catch { saved = false }
            topBar.dictationHistory.insert(record, at: 0)
            topBar.copyText(fixed)
            apply(.succeeded(turn: turn))
            topBar.show(.dictation(saved ? "File transcribed and copied" : "File transcribed and copied. Couldn't save to history."))
        }
    }

    /// Also the fallback when the local engine heard nothing: it keeps the same `turn`.
    private func transcribeWithApple(file url: URL, turn: UInt64) {
        let recognizer: SFSpeechRecognizer? = if let id = settings.language.localeIdentifier {
            SFSpeechRecognizer(locale: Locale(identifier: id))
        } else {
            SpeechInput.resolveAutomaticRecognizer()
        }
        guard let recognizer, recognizer.isAvailable else {
            apply(.failed(turn: turn, reason: "Speech recognition is unavailable for the selected language."))
            topBar.show(.dictation("Speech recognition is unavailable for the selected language"))
            return
        }
        guard recognizer.supportsOnDeviceRecognition else {
            apply(.failed(turn: turn, reason: "On-device speech recognition isn't available for this language, so the file was not sent to Apple."))
            topBar.show(.dictation("On-device recognition unavailable for this language"))
            return
        }
        let request = SFSpeechURLRecognitionRequest(url: url)
        request.addsPunctuation = true
        request.contextualStrings = hints
        request.requiresOnDeviceRecognition = true
        let started = Date()
        let vocabulary = fullVocabulary
        appleFileTask?.cancel()
        appleFileTask = OffMainAudioCallbacks.recognizeFinal(recognizer, request: request) { [weak self] text, message in
            guard let self else { return }
            if self.flow.turn == turn { self.appleFileTask = nil }
            guard self.flow.turn == turn else { return }
            guard !text.isEmpty else {
                self.apply(.failed(turn: turn, reason: message ?? "No speech found in the file."))
                self.topBar.show(.dictation("No speech found in the file"))
                return
            }
            let fixed = vocabulary.apply(to: text)
            let record = DictationRecord(duration: 0, processingTime: Int(Date().timeIntervalSince(started) * 1000),
                                         modeKey: "file", modeName: url.lastPathComponent, rawResult: text, result: fixed,
                                         source: "file", engine: TranscriptionEngineKind.apple.rawValue)
            var saved = true
            let store = self.store
            do { try self.persistenceQueue.sync { try store.save(record) } } catch { saved = false }
            self.topBar.dictationHistory.insert(record, at: 0)
            self.topBar.copyText(fixed)
            self.apply(.succeeded(turn: turn))
            self.topBar.show(.dictation(saved ? "File transcribed and copied" : "File transcribed and copied. Couldn't save to history."))
        }
    }

    // MARK: Pure STT for `zeus stt` CLI & MCP (returns transcript only, never pastes or mutates clipboard)

    /// Per-engine token for in-flight CLI downloads so late progress callbacks can never write stale progress after completion/failure.
    private var activeCLIDownloads: [TranscriptionEngineKind: UUID] = [:]

    /// Synchronous set of STT engines currently ready on this Mac (Apple on-device is always included).
    var readyEngineKinds: Set<TranscriptionEngineKind> {
        var ready: Set<TranscriptionEngineKind> = [.apple]
        for kind in TranscriptionEngineKind.allCases where kind != .apple && isReadyNow(kind) {
            ready.insert(kind)
        }
        return ready
    }

    func resolveCLIEngine(requested: TranscriptionEngineKind?) -> CLISTTEngineResolution.Decision {
        CLISTTEngineResolution.resolve(
            requested: requested,
            preferred: settings.engine,
            ready: readyEngineKinds,
            appleAnalyzerSupported: AppleAnalyzerEngine.isSupportedOS
        )
    }

    /// Downloads/prepares a downloadable local STT engine on explicit `zeus stt download` request.
    func prepareEngineForCLI(_ kind: TranscriptionEngineKind) async -> Result<String, ZeusMessageError> {
        if kind == .apple {
            return .failure(ZeusMessageError("Apple on-device is built into macOS and does not need a download."))
        }
        if kind.isCloud {
            return .failure(ZeusMessageError("\(kind.title) is a cloud engine and needs an API key in Settings, not a download."))
        }
        if kind == .appleAnalyzer && !AppleAnalyzerEngine.isSupportedOS {
            return .failure(ZeusMessageError("\(kind.title) requires macOS 26 or later."))
        }
        if kind == .whisper && WhisperCppEngine.binary == nil {
            return .failure(ZeusMessageError("whisper.cpp is not installed. Run: brew install whisper-cpp"))
        }
        if isReadyNow(kind) {
            return .success("\(kind.title) is already downloaded and ready.")
        }
        let board = SpeechEngineBoard.shared

        // Parakeet coordinates through ModelPreparation / SpeechEngineStatus so Settings and CLI never race.
        if kind == .parakeet {
            if SpeechEngineStatus.shared.progress != nil || board.progress[.parakeet] != nil || activeCLIDownloads[.parakeet] != nil {
                return .failure(ZeusMessageError("\(kind.title) is already downloading. Wait for it to finish."))
            }
            prepareModel(announce: false, explicit: true)
            if let task = modelTask {
                await task.value
            }
            await board.refresh()
            if isReadyNow(.parakeet) {
                SpeechEngineStatus.shared.problem = nil
                board.message = "\(kind.title) is ready."
                return .success("\(kind.title) is downloaded and ready.")
            }
            let reason = ModelPreparation.problem(of: modelState)
                ?? SpeechEngineStatus.shared.problem
                ?? "\(kind.title) download did not finish."
            return .failure(ZeusMessageError(reason))
        }

        if board.progress[kind] != nil || activeCLIDownloads[kind] != nil {
            return .failure(ZeusMessageError("\(kind.title) is already downloading. Wait for it to finish."))
        }
        let downloadToken = UUID()
        activeCLIDownloads[kind] = downloadToken
        board.progress[kind] = 0
        defer {
            if activeCLIDownloads[kind] == downloadToken {
                activeCLIDownloads[kind] = nil
                board.progress[kind] = nil
            }
        }
        let target = engine(kind)
        do {
            try await target.prepare { [weak self] fraction in
                let clamped = min(max(fraction, 0), 1)
                Task { @MainActor [weak self] in
                    guard let self, self.activeCLIDownloads[kind] == downloadToken else { return }
                    SpeechEngineBoard.shared.progress[kind] = clamped
                }
            }
            await board.refresh()
            guard isReadyNow(kind) else {
                return .failure(ZeusMessageError("\(kind.title) finished preparing, but its model files are still not ready."))
            }
            board.message = kind == .whisperKit ? "Whisper turbo is ready." : "\(kind.title) is ready."
            return .success("\(kind.title) is downloaded and ready.")
        } catch is CancellationError {
            return .failure(ZeusMessageError("\(kind.title) download was cancelled."))
        } catch {
            return .failure(ZeusMessageError(error.localizedDescription))
        }
    }

    func transcribeSamplesForCLI(
        _ samples: [Float],
        requestedEngine: TranscriptionEngineKind? = nil,
        language: String? = nil,
        smartOverride: Bool? = nil,
        diarize: Bool = false
    ) async -> Result<(text: String, engine: String, fallbackFrom: String?), ZeusMessageError> {
        guard !samples.isEmpty else { return .failure(ZeusMessageError("No audio samples captured.")) }
        let resolved = resolveCLIEngine(requested: requestedEngine)
        switch resolved {
        case .unavailable(_, let reason):
            return .failure(ZeusMessageError(reason))
        case .run(let kind, let fallbackFrom):
            return await transcribeSamplesWithResolvedEngine(
                samples,
                kind: kind,
                fallbackFrom: fallbackFrom,
                language: language,
                smartOverride: smartOverride,
                diarize: diarize
            )
        }
    }

    private func transcribeSamplesWithResolvedEngine(
        _ samples: [Float],
        kind: TranscriptionEngineKind,
        fallbackFrom: TranscriptionEngineKind?,
        language: String?,
        smartOverride: Bool?,
        diarize: Bool
    ) async -> Result<(text: String, engine: String, fallbackFrom: String?), ZeusMessageError> {
        let resolvedLang = language ?? settings.language.localeIdentifier
        let chosenHints = hints
        let vocab = fullVocabulary

        if kind == .gemini {
            guard CloudKeys.has(.gemini) else {
                return .failure(ZeusMessageError("Gemini 3.5 Transcribe needs a Gemini API key saved in Settings > Voice."))
            }
            do {
                let raw = try await gemini.transcribe(
                    samples: samples,
                    hints: chosenHints,
                    language: resolvedLang,
                    smartOverride: smartOverride,
                    diarize: diarize
                )
                let cleaned = vocab.apply(to: TranscriptPolish.tidy(raw)).trimmingCharacters(in: .whitespacesAndNewlines)
                return cleaned.isEmpty
                    ? .failure(ZeusMessageError("No speech detected."))
                    : .success((cleaned, kind.rawValue, fallbackFrom?.rawValue))
            } catch {
                return .failure(ZeusMessageError(error.localizedDescription))
            }
        }

        if kind != .apple {
            guard isReadyNow(kind) else {
                return .failure(ZeusMessageError(CLISTTEngineResolution.notReadyMessage(
                    for: kind,
                    appleAnalyzerSupported: AppleAnalyzerEngine.isSupportedOS
                )))
            }
            do {
                let raw = try await engine(kind).transcribe(samples: samples, hints: chosenHints, language: resolvedLang)
                let cleaned = vocab.apply(to: TranscriptPolish.tidy(raw)).trimmingCharacters(in: .whitespacesAndNewlines)
                return cleaned.isEmpty
                    ? .failure(ZeusMessageError("No speech detected."))
                    : .success((cleaned, kind.rawValue, fallbackFrom?.rawValue))
            } catch {
                return .failure(ZeusMessageError(error.localizedDescription))
            }
        }

        // Apple on-device recognizer via a temporary WAV file (avoids clipboard/auto-paste side effects).
        let prepared = STTAudioPreparation.prepare(samples)
        guard prepared.hasUsableSignal else {
            return .failure(ZeusMessageError("No speech detected (audio was silent)."))
        }
        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("zeus-stt-\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: tempURL) }
        do {
            try PCM16.wav(prepared.samples).write(to: tempURL)
        } catch {
            return .failure(ZeusMessageError("Could not stage temporary WAV for Apple on-device STT: \(error.localizedDescription)"))
        }
        return await transcribeFileWithAppleForCLI(url: tempURL, language: resolvedLang, fallbackFrom: fallbackFrom)
    }

    func transcribeFileForCLI(
        url: URL,
        requestedEngine: TranscriptionEngineKind? = nil,
        language: String? = nil,
        smartOverride: Bool? = nil,
        diarize: Bool = false
    ) async -> Result<(text: String, engine: String, fallbackFrom: String?), ZeusMessageError> {
        guard FileManager.default.fileExists(atPath: url.path) else {
            return .failure(ZeusMessageError("Audio file not found: \(url.path)"))
        }
        let resolvedLang = language ?? settings.language.localeIdentifier
        switch resolveCLIEngine(requested: requestedEngine) {
        case .unavailable(_, let reason):
            return .failure(ZeusMessageError(reason))
        case .run(let kind, let fallbackFrom):
            if kind == .apple {
                return await transcribeFileWithAppleForCLI(url: url, language: resolvedLang, fallbackFrom: fallbackFrom)
            }
            let loaded = await Task.detached { Result { try AudioSamples.load(url) } }.value
            switch loaded {
            case .success(let samples):
                return await transcribeSamplesWithResolvedEngine(
                    samples,
                    kind: kind,
                    fallbackFrom: fallbackFrom,
                    language: resolvedLang,
                    smartOverride: smartOverride,
                    diarize: diarize
                )
            case .failure(let error):
                return .failure(ZeusMessageError("Could not decode audio file: \(error.localizedDescription)"))
            }
        }
    }

    private func transcribeFileWithAppleForCLI(
        url: URL,
        language: String?,
        fallbackFrom: TranscriptionEngineKind? = nil
    ) async -> Result<(text: String, engine: String, fallbackFrom: String?), ZeusMessageError> {
        guard VoicePermissions.speech == .authorized else {
            return .failure(ZeusMessageError("Speech Recognition access is required for Apple on-device STT. Enable it in System Settings > Privacy & Security > Speech Recognition, or download a local model with 'zeus stt download whisperkit'."))
        }
        let recognizer: SFSpeechRecognizer? = if let id = language {
            SFSpeechRecognizer(locale: Locale(identifier: id))
        } else {
            SpeechInput.resolveAutomaticRecognizer()
        }
        let localeName = recognizer?.locale.identifier ?? language ?? Locale.current.identifier
        guard let recognizer, recognizer.isAvailable else {
            return .failure(ZeusMessageError("Apple speech recognition is unavailable for \(localeName)."))
        }
        guard recognizer.supportsOnDeviceRecognition else {
            return .failure(ZeusMessageError("Apple on-device speech recognition is unavailable for \(localeName)."))
        }
        let request = SFSpeechURLRecognitionRequest(url: url)
        request.addsPunctuation = true
        request.contextualStrings = hints
        request.requiresOnDeviceRecognition = true
        let vocab = fullVocabulary
        let origin = fallbackFrom?.rawValue
        return await withCheckedContinuation { continuation in
            OffMainAudioCallbacks.recognizeFinal(recognizer, request: request) { text, message in
                let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.isEmpty {
                    continuation.resume(returning: .failure(ZeusMessageError(message ?? "No speech found in the audio.")))
                } else {
                    continuation.resume(returning: .success((vocab.apply(to: trimmed), TranscriptionEngineKind.apple.rawValue, origin)))
                }
            }
        }
    }
}
