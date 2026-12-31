import AVFoundation
import Foundation
import ZeusCore

/// What a talk turn needs from the voice: speak a line, tell the turn when its audio starts, stop.
@MainActor
protocol LineSpeaking: AnyObject {
    var isSpeaking: Bool { get }
    var engineDescription: String { get }
    func speak(_ text: String, onStart: (@MainActor () -> Void)?)
    func stop()
    /// A new input turn. Stop or duck follows `Speaker.bargeInChoice`. Fakes stop.
    func bargeInFromUser()
    /// Menu stop. Ends this generation and does not open another. Fakes stop.
    func cancelSpeechCues()
    /// Display tick. Reads the player clock; it does not start a wall timer.
    func sampleSpeechCues() -> CueFrame
    /// Arms phrase cues for whatever sentences this explain will speak.
    func armExplainCues(_ lines: [ExplainLine])
    /// Schedules a visual cue on the speech clock. Fakes reject it; `Speaker` keeps the cue.
    func scheduleCue(at time: SpeechCueTime, id: String, duration: Double, persistence: SpeechCuePersistence, kind: SpeechCueKind) -> SpeechCueReceipt
    func onPhraseBoundary(_ boundary: PhraseBoundary) -> CueFrame
    func pauseSpeechCues()
    func resumeSpeechCues()
    func seekSpeechCues(to mediaTime: Double) -> CueFrame
    /// True when drawings must follow `sampleSpeechCues` instead of a wall clock.
    var drivesSpeechClock: Bool { get }
    /// Recent speaker level on the same 0...1 scale as the microphone.
    var outputLevel: Double { get }
}

extension LineSpeaking {
    func speak(_ text: String) { speak(text, onStart: nil) }

    func scheduleCue(at time: SpeechCueTime, id: String, duration: Double, persistence: SpeechCuePersistence, kind: SpeechCueKind) -> SpeechCueReceipt {
        .rejected(id, "no cue clock")
    }

    /// `scheduleCue(at:)` with the proposed 400 ms reveal.
    func scheduleCue(at time: SpeechCueTime, id: String) -> SpeechCueReceipt {
        scheduleCue(at: time, id: id, duration: SpeechCueMotion.proposedStroke, persistence: .turn, kind: .reveal)
    }

    func onPhraseBoundary(_ boundary: PhraseBoundary) -> CueFrame { .idle }
    func bargeInFromUser() { stop() }
    func cancelSpeechCues() { stop() }
    func sampleSpeechCues() -> CueFrame { .idle }
    func armExplainCues(_ lines: [ExplainLine]) {}
    func pauseSpeechCues() {}
    func resumeSpeechCues() {}
    func seekSpeechCues(to mediaTime: Double) -> CueFrame { .idle }
    var drivesSpeechClock: Bool { false }
    var outputLevel: Double { 0 }
}

/// Speaks reply sentences. `UltronEngineRouter` picks the engine (ElevenLabs, OpenAI, Kokoro, then the
/// deepest Mac voice) with a logged reason, and every engine's audio, the Mac voice included, runs
/// through the Ultron effect chain (`UltronAudioChain`). Each sentence is scheduled for playback as soon
/// as its first audio arrives, so the next sentence is requested while the previous one plays.
@MainActor
final class Speaker: SentenceSpeaking, LineSpeaking {
    /// Echo's polish replaces this. The identity default leaves samples unchanged.
    var speechOutput: any SpeechOutputProcessing = IdentitySpeechOutput()
    nonisolated(unsafe) static var urlSession: URLSession = .shared
    /// One warm HTTP/2 session per TTS provider: the connection the key-down warm-up opens is the one the
    /// first sentence reuses.
    nonisolated(unsafe) static var elevenLabsSession: URLSession = TTSHTTP.makeSession()
    nonisolated(unsafe) static var openAISession: URLSession = TTSHTTP.makeSession()
    nonisolated(unsafe) static var geminiSession: URLSession = TTSHTTP.makeSession()
    nonisolated(unsafe) static var googleCloudSession: URLSession = TTSHTTP.makeSession()

    struct Played: Equatable {
        var engine: UltronEngine
        var voice: String
        var reason: String
        var firstAudioMs: Int?
    }

    private let synthesizer = AVSpeechSynthesizer()
    private let voice: AVSpeechSynthesisVoice?
    private let chain = UltronAudioChain()
    /// Phrase clock for visual cues. Siblings call `scheduleCue(at:)` and `onPhraseBoundary`.
    let speechCues = SpeechCueSession()
    /// Stop is the default. Duck keeps the player running at `SpeechBargeInDecision.duckFraction`.
    var bargeInChoice: BargeInPolicy = .stop
    private var spokenPhraseCount = 0
    private var queue: [(text: String, onStart: (@MainActor () -> Void)?, epoch: Int)] = []
    /// Fires when the line now being spoken starts to play; cleared after it fires, so it runs once per line.
    private var lineOnStart: (@MainActor () -> Void)?
    /// How many buffers the chain had been given when the line now being spoken began: its own audio plays after them.
    private var lineBase = 0
    /// Test seam: stands in for every voice engine, so no audio is made. Nil in the app.
    /// Where the chain counts queued and played buffers (the tests stand in for an engine through it).
    var playbackLedger: PlaybackLedger { chain.ledger }
    /// How many times the shared output engine has been started (the tests check a key press starts none).
    var outputEngineStarts: Int { chain.engineStarts }
    var attemptOverride: (@MainActor (String) async -> String?)?
    private var pump: Task<Void, Never>?
    private var pumpToken: UUID?
    /// Bumped by `stop()`. A line captured under an older epoch must not schedule audio after it.
    private var speakEpoch = 0
    /// The epoch of the line now inside `speakLine`.
    private var lineEpoch = 0
    private var directGeminiTask: Task<String?, Never>?
    private var systemRendering = false
    private var systemContinuation: AsyncStream<SystemVoiceRender.Box>.Continuation?
    private var systemRenderID: UInt64 = 0
    private var prewarmed: UltronEngine?
    /// When the audio for the line now playing was first ready. Speech-start is measured to this.
    private var audioReadyAt: Date?
    /// The ElevenLabs model for the answer in flight. One model speaks the whole answer.
    private var answerPin = AnswerModelPin()
    private var answerHadAudio = false
    /// Studio was rejected by ElevenLabs on this launch: later answers use the fast model without trying it.
    private var studioUnsupported = false
    private(set) var lastElevenModel: String?
    private var lastElevenStatus: Int?
    private var systemVoices: [String: AVSpeechSynthesisVoice?] = [:]
    nonisolated(unsafe) private var talkKeyObserver: NSObjectProtocol?

    /// Apple's own default speaking rate: the premium voices are tuned for it.
    nonisolated static let systemRate = AVSpeechUtteranceDefaultSpeechRate

    /// Posted when the talk key goes down. The first one warms the engine the next reply will use.
    nonisolated static let talkKeyPressed = Notification.Name("app.zeus.voice.talkKeyPressed")

    init(languageCode: String) {
        voice = Self.bestVoice(for: languageCode)
        chain.onMediaClock = { [weak self] playhead, audible in
            guard let self else { return }
            _ = self.speechCues.ingest(playhead: playhead, audibleThrough: audible, generation: self.speechCues.generation)
        }
        chain.onDeviceChange = { [weak self] in
            guard let self else { return }
            _ = self.speechCues.noteDeviceChange()
        }
        talkKeyObserver = NotificationCenter.default.addObserver(forName: Self.talkKeyPressed, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.prewarm() }
        }
        let fallback = voice.map { "\($0.name) \(Self.qualityName($0.quality))" } ?? "none found"
        NSLog("[ZEUS] voice: ready engines=%@ fallback=system %@", VoiceSettings.shared.routeDecisions().map(\.engine.logName).joined(separator: ","), fallback)
    }

    deinit {
        if let talkKeyObserver {
            NotificationCenter.default.removeObserver(talkKeyObserver)
        }
    }

    nonisolated static func qualityName(_ quality: AVSpeechSynthesisVoiceQuality) -> String {
        switch quality {
        case .premium: "premium"
        case .enhanced: "enhanced"
        default: "default"
        }
    }

    var systemVoiceName: String { voice?.name ?? "default" }

    var isSpeaking: Bool {
        ProviderSentencePump.isSpeaking(synthesizer: synthesizer.isSpeaking, pump: pump != nil || directGeminiTask != nil, chainPlaying: chain.isPlaying, systemRendering: systemRendering, providerPlaying: ProviderPlaybackGate.shared.isPlaying)
    }

    var engineDescription: String {
        let first = VoiceSettings.shared.routeDecisions().first
        let name = first == nil || first?.engine == .system ? "Mac voice \(systemVoiceName)" : first!.engine.label
        return Self.describe(engine: name, effectOn: UltronVoiceEffect.enabled())
    }

    /// The route line shown in Settings. It names the Ultron effect only when the effect is on, so a
    /// clean take C voice is not described as processed.
    nonisolated static func describe(engine: String, effectOn: Bool) -> String {
        effectOn ? "\(engine) with the Ultron effect" : engine
    }

    // MARK: Entry points

    /// `onStart` runs once, on the main actor, when this line's audio starts, before the next line begins.
    func speak(_ text: String, onStart: (@MainActor () -> Void)? = nil) {
        let epoch = speakEpoch
        guard case .proceed(let line) = VoicePathSeam.admitTTS(text: text, ownedEpoch: epoch, activeEpoch: epoch, cancelled: false) else { return }
        ExplanationAudioArbitration.yieldToNewCapture()
        // A muted self-test must not leave the live reply silent.
        chain.muted = false
        queue.append((line, onStart, epoch))
        guard pump == nil else { return }
        let token = UUID()
        pumpToken = token
        pump = Task { [weak self] in
            while let self, !Task.isCancelled {
                if ProviderSentencePump.canDequeue(queueEmpty: self.queue.isEmpty, providerPlaying: ProviderPlaybackGate.shared.isPlaying) {
                    let line = self.queue.removeFirst()
                    guard VoicePathSeam.ttsMayCommit(ownedEpoch: line.epoch, activeEpoch: self.speakEpoch, cancelled: Task.isCancelled) else { continue }
                    let played = await self.speakLine(line.text, epoch: line.epoch, onStart: line.onStart)
                    if played == nil, self.mayCommitAudio() { _ = self.speechCues.useStaticFallback() }
                } else if ProviderSentencePump.holds(chainPlaying: self.chain.isPlaying, systemRendering: self.systemRendering, providerPlaying: ProviderPlaybackGate.shared.isPlaying) {
                    try? await Task.sleep(for: .milliseconds(40))
                } else {
                    break
                }
            }
            if let self, self.pumpToken == token { self.pump = nil; self.pumpToken = nil; self.endAnswer() }
        }
    }

    private func endAnswer() {
        _ = speechCues.closeOpenChunk(atFrame: chain.cueFrameIndex, sampleRate: chain.outputSampleRate)
        answerPin.reset()
        answerHadAudio = false
    }

    func speak(sentenceStream: AsyncStream<String>) async -> SpeakOutcome {
        ExplanationAudioArbitration.yieldToNewCapture()
        defer { endAnswer() }
        let began = Date()
        let streamEpoch = speakEpoch
        var first: Played?
        var count = 0
        speakSentences: for await sentence in sentenceStream {
            switch VoicePathSeam.admitTTS(text: sentence, ownedEpoch: streamEpoch, activeEpoch: speakEpoch, cancelled: Task.isCancelled) {
            case .proceed(let text):
                while ProviderPlaybackGate.shared.isPlaying, VoicePathSeam.ttsMayCommit(ownedEpoch: streamEpoch, activeEpoch: speakEpoch, cancelled: Task.isCancelled) {
                    try? await Task.sleep(for: .milliseconds(40))
                }
                guard VoicePathSeam.ttsMayCommit(ownedEpoch: streamEpoch, activeEpoch: speakEpoch, cancelled: Task.isCancelled) else { break speakSentences }
                let played = await speakLine(text, began: count == 0 ? began : Date(), epoch: streamEpoch)
                if first == nil { first = played }
                count += 1
            case .drop(.empty):
                continue
            case .drop:
                break speakSentences
            }
        }
        while ProviderSentencePump.holds(chainPlaying: chain.isPlaying, systemRendering: systemRendering, providerPlaying: ProviderPlaybackGate.shared.isPlaying),
              VoicePathSeam.ttsMayCommit(ownedEpoch: streamEpoch, activeEpoch: speakEpoch, cancelled: Task.isCancelled) {
            try? await Task.sleep(for: .milliseconds(40))
        }
        return SpeakOutcome(engine: first?.engine.logName ?? "none", voice: first?.voice ?? "", reason: first?.reason ?? "nothing was spoken",
                            firstAudioMs: first?.firstAudioMs, sentences: count)
    }

    /// Warms the engine the next reply will use. Called on every talk-key press, never at launch. Cloud voices
    /// re-open their connection (throttled in `TTSHTTP`); local engines warm once. Never starts audio output.
    func prewarm() {
        let settings = VoiceSettings.shared
        guard let decision = settings.routeDecisions().first else { return }
        switch decision.engine {
        case .elevenLabs:
            Task.detached { await TTSHTTP.warmElevenLabs() }
        case .openAI:
            Task.detached { await TTSHTTP.warmOpenAI() }
        case .gemini:
            Task.detached { await TTSHTTP.warmGemini() }
        case .googleCloud:
            Task.detached { await TTSHTTP.warmGoogleCloud() }
        case .kokoro:
            guard prewarmed != decision.engine else { return }
            let (name, speed) = (settings.kokoroVoice, settings.kokoroSpeed)
            Task { await KokoroWorkerSession.shared.prewarm(voice: name, speed: speed) }
        default:
            break
        }
        // The output engine is not started here: opening playback at key-down pulls a Bluetooth headset
        // out of its listening profile just as capture opens. `UltronAudioChain.schedule` starts it when
        // the first audio is ready.
        if prewarmed != decision.engine {
            prewarmed = decision.engine
            VoiceLog.log("prewarm", "engine=\(decision.engine.logName) reason=\(decision.reason)")
        }
    }

    func stop() {
        haltAudio()
        _ = speechCues.bargeIn(policy: .stop)
        endAnswer()
    }

    func bargeInFromUser() {
        speechCues.reducedMotion = Motion.reduced
        let decision = SpeechBargeInDecision.decide(bargeInChoice)
        if decision.stopsPlayback {
            stop()
            return
        }
        // Stop queued follow-up sentences from scheduling and releasing ducking while keeping
        // the already-scheduled buffer fading smoothly at ducked volume.
        speakEpoch += 1
        queue.removeAll()
        chain.abandonLine()
        PluginVoiceBridge.cancelSpeaking()
        pump?.cancel()
        pump = nil
        pumpToken = nil
        directGeminiTask?.cancel()
        directGeminiTask = nil
        systemContinuation?.finish()
        systemContinuation = nil
        systemRendering = false
        if let fraction = decision.duckFraction {
            chain.duckPlayback(fraction: fraction)
        }
        _ = speechCues.closeOpenChunk(atFrame: chain.cueFrameIndex, sampleRate: chain.outputSampleRate)
        chain.invalidateMediaClock()
        spokenPhraseCount = 0
        _ = speechCues.bargeIn(policy: .duck)
        endAnswer()
    }

    func cancelSpeechCues() {
        haltAudio()
        _ = speechCues.cancel()
        endAnswer()
    }

    func sampleSpeechCues() -> CueFrame {
        speechCues.outputLatency = chain.outputLatencySeconds()
        speechCues.reducedMotion = Motion.reduced
        return speechCues.ingest(playhead: chain.mediaPlayheadSeconds(), audibleThrough: chain.cueAudibleSeconds,
                                  generation: speechCues.generation)
    }

    func armExplainCues(_ lines: [ExplainLine]) {
        _ = speechCues.armExplain(lines)
    }

    private func haltAudio() {
        speakEpoch += 1
        _ = speechCues.closeOpenChunk(atFrame: chain.cueFrameIndex, sampleRate: chain.outputSampleRate)
        queue.removeAll()
        // Cancel the in-flight provider utterance before the pump task resumes and plays it.
        PluginVoiceBridge.cancelSpeaking()
        pump?.cancel()
        pump = nil
        pumpToken = nil
        directGeminiTask?.cancel()
        directGeminiTask = nil
        chain.stop()
        synthesizer.stopSpeaking(at: .immediate)
        systemContinuation?.finish()
        systemContinuation = nil
        PluginAudioPlay.stop()
        systemRendering = false
        spokenPhraseCount = 0
    }

    @discardableResult
    func scheduleCue(at time: SpeechCueTime, id: String, duration: Double, persistence: SpeechCuePersistence, kind: SpeechCueKind) -> SpeechCueReceipt {
        speechCues.scheduleCue(at: time, id: id, duration: duration, persistence: persistence, kind: kind)
    }

    @discardableResult
    func onPhraseBoundary(_ boundary: PhraseBoundary) -> CueFrame {
        speechCues.onPhraseBoundary(boundary)
    }

    func pauseSpeechCues() {
        if let playhead = chain.mediaPlayheadSeconds() {
            _ = speechCues.ingest(playhead: playhead, audibleThrough: chain.cueAudibleSeconds, generation: speechCues.generation)
        }
        chain.pausePlayback()
        _ = speechCues.pause()
    }

    func resumeSpeechCues() {
        _ = speechCues.resume()
        chain.resumePlayback()
    }

    @discardableResult
    func seekSpeechCues(to mediaTime: Double) -> CueFrame {
        speechCues.clock.setAudibleThrough(chain.cueAudibleSeconds)
        let frame = speechCues.seek(to: mediaTime)
        if chain.seekPlayback(to: mediaTime) {
            _ = speechCues.noteDeviceChange()
        }
        return frame
    }

    var drivesSpeechClock: Bool { true }
    var outputLevel: Double { chain.outputLevel }

    // MARK: Choosing and playing

    /// Tries each engine in router order until one produces audio. Returns nil only when nothing could speak.
    private func speakLine(_ text: String, began: Date = Date(), epoch: Int? = nil, onStart: (@MainActor () -> Void)? = nil) async -> Played? {
        lineEpoch = epoch ?? speakEpoch
        guard mayCommitAudio() else { return nil }
        let settings = VoiceSettings.shared
        lineOnStart = onStart
        // No path should leave a line open; this keeps one that did from swallowing the next.
        chain.endLine()
        lineBase = chain.ledger.scheduled
        defer { lineOnStart = nil }
        if let attemptOverride {
            guard let voiceName = await attemptOverride(text) else { return nil }
            return played(.system, voice: voiceName, reason: "test override", began: began, settings: settings)
        }
        let personaVoice = PersonaSpeakRoute.resolvedVoiceID(for: PersonaCatalog.current())
        let steps = Self.personaSteps(settings)
        let routeReason = settings.engineAuto ? "auto" : "chosen in Settings"
        VoiceLog.log("speak", PersonaSpeakRoute.logLine(voiceID: personaVoice, steps: steps))
        var attemptedKokoroVoices: Set<String> = []
        for step in steps {
            if !mayCommitAudio() { return nil }
            audioReadyAt = nil
            switch step {
            case .synthetic:
                if settings.kokoroReady, !settings.isProviderPaused(.kokoro) {
                    let voice = settings.kokoroVoice.isEmpty ? UltronCloudVoice.kokoroVoice : settings.kokoroVoice
                    let speed = settings.kokoroSpeed
                    attemptedKokoroVoices.insert(voice)
                    if await speakKokoro(text, voice: voice, speed: speed, began: began) {
                        settings.clearProviderPause(.kokoro)
                        return played(.kokoro, voice: personaVoice, reason: "zeus.synthetic local voice", began: began, settings: settings)
                    }
                    let hasDistinctKokoroFallback = steps.contains(.kokoro) && settings.kokoroVoice != voice
                    if !hasDistinctKokoroFallback, countsAsFailure() { settings.noteProviderFailure(.kokoro, reason: KokoroWorker.modelFilesPresent() ? .offline : .missingModel) }
                } else if !steps.contains(.kokoro), let voiceName = await speakSystem(text) {
                    return played(.system, voice: personaVoice, reason: "zeus.synthetic local voice (\(voiceName))", began: began, settings: settings)
                }
            case .kokoro:
                let voice = settings.kokoroVoice
                guard settings.kokoroReady, !settings.isProviderPaused(.kokoro),
                      !attemptedKokoroVoices.contains(voice) else { continue }
                attemptedKokoroVoices.insert(voice)
                guard await speakKokoro(text, voice: voice, speed: settings.kokoroSpeed, began: began) else {
                    if countsAsFailure() { settings.noteProviderFailure(.kokoro, reason: KokoroWorker.modelFilesPresent() ? .offline : .missingModel) }
                    continue
                }
                settings.clearProviderPause(.kokoro)
                return played(.kokoro, voice: voice, reason: "Kokoro", began: began, settings: settings)
            case .mac:
                guard let voiceName = await speakSystem(text) else { continue }
                return played(.system, voice: voiceName, reason: "Mac voice offline fallback", began: began, settings: settings)
            case .chatterbox:
                guard await speakChatterbox(text, began: began) else { continue }
                return played(.chatterbox, voice: "reference", reason: "chosen in Settings", began: began, settings: settings)
            case .elevenLabs:
                if VoiceProviderE2E.isEnabled() {
                    switch await PluginVoiceBridge.speak(text) {
                    case .spoken(let engine, let voice, let reason, let firstAudioMs):
                        armLineStart()
                        if let firstAudioMs { settings.recordFirstAudio(engine, ms: firstAudioMs) }
                        logSpoken(engine: engine, voice: voice, reason: reason, firstAudioMs: firstAudioMs)
                        return Played(engine: engine, voice: voice, reason: reason, firstAudioMs: firstAudioMs)
                    case .localFallback:
                        continue
                    case .passthrough:
                        break
                    }
                }
                if let voiceName = await attempt(.elevenLabs, text, settings: settings, began: began) {
                    return played(.elevenLabs, voice: voiceName, reason: routeReason, began: began, settings: settings)
                }
            case .googleCloud:
                if VoiceProviderE2E.isEnabled() {
                    switch await PluginVoiceBridge.speak(text) {
                    case .spoken(let engine, let voice, let reason, let firstAudioMs):
                        armLineStart()
                        if let firstAudioMs { settings.recordFirstAudio(engine, ms: firstAudioMs) }
                        logSpoken(engine: engine, voice: voice, reason: reason, firstAudioMs: firstAudioMs)
                        return Played(engine: engine, voice: voice, reason: reason, firstAudioMs: firstAudioMs)
                    case .localFallback:
                        continue
                    case .passthrough:
                        break
                    }
                }
                if let voiceName = await attempt(.googleCloud, text, settings: settings, began: began) {
                    return played(.googleCloud, voice: voiceName, reason: routeReason, began: began, settings: settings)
                }
            case .openAI:
                guard let voiceName = await attempt(.openAI, text, settings: settings, began: began) else { continue }
                return played(.openAI, voice: voiceName, reason: "chosen in Settings", began: began, settings: settings)
            case .gemini:
                guard let voiceName = await attempt(.gemini, text, settings: settings, began: began) else { continue }
                return played(.gemini, voice: voiceName, reason: routeReason, began: began, settings: settings)
            }
        }
        return nil
    }

    private static func personaSteps(_ settings: VoiceSettings) -> [PersonaSpeakStep] {
        let choice: PersonaSpeakChoice
        if settings.engineAuto {
            choice = .automatic
        } else {
            switch settings.ttsProvider {
            case .elevenLabs: choice = .elevenLabs
            case .openAICompatible: choice = .openAI
            case .gemini: choice = .gemini
            case .googleCloud: choice = .googleCloud
            case .kokoro: choice = .kokoro
            case .chatterbox: choice = .chatterbox
            }
        }
        let keys = PersonaSpeakKeys(
            elevenLabs: ElevenLabsVoice.hasRoute && !settings.isProviderPaused(.elevenLabs),
            openAI: settings.openAIKeySaved && !settings.openAIRetired() && !settings.isProviderPaused(.openAICompatible),
            gemini: settings.geminiKeySaved && !settings.isProviderPaused(.gemini),
            googleCloud: settings.googleCloudKeySaved && !settings.isProviderPaused(.googleCloud),
            kokoroReady: settings.kokoroReady && !settings.isProviderPaused(.kokoro))
        return PersonaSpeakRoute.chain(choice: choice, keys: keys, providerFailed: false)
    }

    private func played(_ engine: UltronEngine, voice: String, reason: String, began: Date, settings: VoiceSettings) -> Played {
        armLineStart()
        let ms = audioReadyAt.map { Int($0.timeIntervalSince(began) * 1000) }
        if let ms { settings.recordFirstAudio(engine, ms: ms) }
        logSpoken(engine: engine, voice: voice, reason: reason, firstAudioMs: ms)
        return Played(engine: engine, voice: voice, reason: reason, firstAudioMs: ms)
    }

    /// One engine, one sentence. The voice name on success, nil when this engine could not speak it.
    private func attempt(_ engine: UltronEngine, _ text: String, settings: VoiceSettings, began: Date) async -> String? {
        if let attemptOverride { return await attemptOverride(text) }
        VoiceLatency.shared.mark(.ttsRequest)
        switch engine {
        case .elevenLabs:
            if let id = await speakElevenLabs(text, began: began) {
                settings.clearProviderPause(.elevenLabs)
                return id
            }
            if countsAsFailure(), !settings.isProviderPaused(.elevenLabs) { settings.noteProviderFailure(.elevenLabs, reason: .other("no audio")) }
            return nil
        case .openAI:
            if let voice = await speakOpenAI(text, began: began) {
                settings.clearProviderPause(.openAICompatible)
                return voice
            }
            if countsAsFailure() { settings.noteProviderFailure(.openAICompatible, reason: .offline) }
            return nil
        case .gemini:
            if let voice = await speakGemini(text, began: began) {
                settings.clearProviderPause(.gemini)
                return voice
            }
            if countsAsFailure(), !settings.isProviderPaused(.gemini) { settings.noteProviderFailure(.gemini, reason: .offline) }
            return nil
        case .googleCloud:
            if let voice = await speakGoogleCloud(text, began: began) {
                settings.clearProviderPause(.googleCloud)
                return voice
            }
            if countsAsFailure(), !settings.isProviderPaused(.googleCloud) { settings.noteProviderFailure(.googleCloud, reason: .offline) }
            return nil
        case .kokoro:
            if await speakKokoro(text, voice: settings.kokoroVoice, speed: settings.kokoroSpeed, began: began) {
                settings.clearProviderPause(.kokoro)
                return settings.kokoroVoice
            }
            if countsAsFailure() { settings.noteProviderFailure(.kokoro, reason: KokoroWorker.modelFilesPresent() ? .offline : .missingModel) }
            return nil
        case .chatterbox:
            if await speakChatterbox(text, began: began) {
                settings.clearProviderPause(.chatterbox)
                return "reference"
            }
            if countsAsFailure() { settings.noteProviderFailure(.chatterbox, reason: .missingModel) }
            return nil
        case .system:
            return await speakSystem(text)
        }
    }

    /// A line that produced nothing counts against its engine only when nobody interrupted it.
    private func countsAsFailure() -> Bool {
        SpeechAttemptPolicy.shouldRecordFailure(producedAudio: false, cancelled: !mayCommitAudio())
    }

    /// Audio that finished rendering after stop, or for an older speak epoch, is not scheduled.
    private func mayCommitAudio() -> Bool {
        SpeechAttemptPolicy.mayPlay(cancelled: !VoicePathSeam.ttsMayCommit(ownedEpoch: lineEpoch, activeEpoch: speakEpoch, cancelled: Task.isCancelled))
    }

    /// The line's start callback runs when its audio plays. Engines queue a line behind the earlier one (the
    /// next sentence is requested while this one plays), so that is when everything queued before it has played.
    private func armLineStart() {
        guard let start = lineOnStart else { return }
        lineOnStart = nil
        chain.ledger.whenPlayed(upTo: lineBase, run: start)
    }

    func markAudioReady() {
        armLineStart()
        if audioReadyAt == nil { audioReadyAt = Date() }
        VoiceLatency.shared.mark(.firstAudio)
        spokenPhraseCount += 1
        speechCues.reducedMotion = Motion.reduced
        let phraseID = speechCues.takeLivePhraseID(fallback: spokenPhraseCount)
        _ = speechCues.openChunk(phraseID: phraseID, atFrame: chain.cueFrameIndex, sampleRate: chain.outputSampleRate)
        let playhead = chain.mediaPlayheadSeconds()
        _ = onPhraseBoundary(PhraseBoundary(
            phraseID: phraseID,
            edge: .start,
            mediaTime: playhead,
            quality: .boundaryCallback
        ))
    }

    /// One `engine=... voice=... reason=...` line in voice.log for the reply that is actually spoken.
    private func logSpoken(engine: UltronEngine, voice: String, reason: String, firstAudioMs: Int?) {
        let ready = audioReadyAt
        audioReadyAt = nil
        var line = UltronVoicePlan.logLine(engine: engine.logName, voice: voice) + " effect=\(Int(UltronEffectParameters.percent(fromIntensity: UltronVoiceEffect.intensity)))%"
            + " reason=\(reason)"
        if let ms = firstAudioMs { line += " first_audio_ms=\(ms)" }
        if let ms = VoiceAnswerLatency.consumeSpeechStartMs(speechBegan: ready) { line += " speech_start_ms=\(ms)" }
        VoiceLog.log("speak", line)
        let model: String? = switch engine {
        case .elevenLabs: lastElevenModel
        case .openAI: OpenAITTSVoice.config()?.model
        case .gemini: GeminiTTSVoice.config()?.model
        case .googleCloud: "google-cloud-tts"
        default: nil
        }
        VoiceLatency.shared.setSpeech(engine: engine.logName, voice: voice, model: model, reason: reason,
                                      effectPercent: Int(UltronEffectParameters.percent(fromIntensity: UltronVoiceEffect.intensity)))
    }

    // MARK: Engines

    /// One model speaks the whole answer. The model is fixed at the answer's first sentence; if Studio is
    /// refused before any audio of the answer has played, the whole answer uses the fast model instead.
    private func speakElevenLabs(_ text: String, began: Date) async -> String? {
        let model = answerPin.resolve(quality: VoiceSettings.shared.elevenQuality, studioUnsupported: studioUnsupported)
        lastElevenStatus = nil
        var result = await speakElevenLabs(text, began: began, model: model)
        // No second try when ElevenLabs is paused (bad key, no credits) or the first-audio deadline passed.
        if result == nil, model == ElevenLabsQuality.studioModel, !Task.isCancelled,
           ElevenLabsFailsafe.shouldRetryOnFastModel(
               paused: VoiceSettings.shared.isProviderPaused(.elevenLabs),
               remaining: ElevenLabsFailsafe.firstAudioRemaining(began: began, now: Date()), answerHadAudio: answerHadAudio) {
            if let status = lastElevenStatus, AnswerModelPin.isModelRejection(status: status) { studioUnsupported = true }
            answerPin.fallBackToFast()
            VoiceLog.log("voice", "studio model not available; this answer uses \(ElevenLabsQuality.fastModel)")
            result = await speakElevenLabs(text, began: began, model: ElevenLabsQuality.fastModel)
        }
        if result != nil {
            answerHadAudio = true
            lastElevenModel = answerPin.model ?? model
        }
        return result
    }

    /// Headers and first audio together must arrive before `began + firstAudioTimeout`. A timer cancels the
    /// route's task at that moment, which also cancels its URLSession request, so nothing keeps streaming
    /// (or billing) after the same sentence moves on to Kokoro. Past the deadline no other route is tried.
    private func speakElevenLabs(_ text: String, began: Date, model: String) async -> String? {
        for route in ElevenLabsVoice.loadRoutes() {
            guard let remaining = ElevenLabsFailsafe.firstAudioRemaining(began: began, now: Date()),
                  ElevenLabsFailsafe.shouldTryNextRoute(remaining: remaining) else { return nil }
            let feeder = PCMStreamFeeder(chain: chain) { [weak self] in self?.markAudioReady() }
            feeder.process = { [weak self] samples, rate in self?.speechOutput.process(samples, sampleRate: rate) ?? samples }
            let attempt = Task { await self.streamElevenLabs(route, text: text, began: began, model: model, feeder: feeder) }
            let timer = Task {
                try? await Task.sleep(for: .seconds(remaining))
                if !Task.isCancelled, !feeder.receivedAny { attempt.cancel() }
            }
            let voice = await withTaskCancellationHandler { await attempt.value } onCancel: { attempt.cancel() }
            timer.cancel()
            if let voice { return voice }
            if Task.isCancelled { return nil }
        }
        return nil
    }

    /// Reads HTTP response bytes completely off the main actor, coalescing 50 ms PCM chunks before hopping back.
    private nonisolated static func collectPCMStream(
        session: URLSession,
        request: URLRequest,
        chunkBytes: Int,
        began: Date?,
        deadline: Date?,
        onChunk: @escaping @Sendable (Data) async -> Bool
    ) async -> (status: Int, errorBody: Data, timedOutBeforeFirstAudio: Bool, threw: Bool) {
        do {
            let (bytes, response) = try await session.bytes(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 200
            if status != 200 {
                var body = Data()
                for try await byte in bytes {
                    body.append(byte)
                    if body.count > 8_192 { break }
                }
                return (status, body, false, false)
            }
            var chunk = Data()
            chunk.reserveCapacity(chunkBytes)
            var deliveredAny = false
            for try await byte in bytes {
                if Task.isCancelled { return (status, Data(), false, false) }
                if !deliveredAny {
                    if let began, !ElevenLabsFailsafe.shouldPushPartialChunk(remaining: ElevenLabsFailsafe.firstAudioRemaining(began: began, now: Date())) {
                        return (status, Data(), true, false)
                    }
                    if let deadline, Date() > deadline {
                        return (status, Data(), true, false)
                    }
                }
                chunk.append(byte)
                if chunk.count >= chunkBytes {
                    let payload = chunk
                    chunk.removeAll(keepingCapacity: true)
                    deliveredAny = true
                    if !(await onChunk(payload)) { return (status, Data(), false, false) }
                }
            }
            if !chunk.isEmpty, !Task.isCancelled {
                deliveredAny = true
                _ = await onChunk(chunk)
            }
            return (status, Data(), false, false)
        } catch {
            return (0, Data(), false, true)
        }
    }

    private nonisolated static func fetchOpenAIAudio(session: URLSession, request: URLRequest) async -> Data? {
        guard let (data, response) = try? await session.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200, !data.isEmpty else { return nil }
        return data
    }

    /// One ElevenLabs route. Nil when it produced no audio: refused, unreachable, cancelled or past the deadline.
    private func streamElevenLabs(_ route: ElevenLabsVoice, text: String, began: Date, model: String, feeder: PCMStreamFeeder) async -> String? {
        let request = route.request(for: text, model: model)
        let session = Self.elevenLabsSession
        let chunkBytes = Self.pcmChunkBytes
        let result = await Self.collectPCMStream(session: session, request: request, chunkBytes: chunkBytes, began: began, deadline: nil) { [weak self] chunk in
            await MainActor.run {
                guard let self, self.mayCommitAudio() else { feeder.discard(); return false }
                feeder.push(chunk)
                return true
            }
        }
        if result.status != 0, result.status != 200 {
            lastElevenStatus = result.status
            if ElevenLabsVoice.isKeyRejection(result.status) {
                VoiceSettings.shared.noteElevenLabsKeyRejected(status: result.status, body: result.errorBody)
            }
            return nil
        }
        if result.timedOutBeforeFirstAudio {
            // Too late: a fragment is not a reply. Drop it so Kokoro speaks the whole sentence.
            feeder.discard()
            return nil
        }
        if mayCommitAudio() {
            feeder.finish()
        } else {
            feeder.discard()
        }
        return feeder.scheduledAny ? Self.routeVoice(route) : nil
    }

    /// 50 ms of 24 kHz 16-bit mono PCM: small enough to start fast, with a one-buffer look-ahead for the tail fade.
    private static let pcmChunkBytes = 2_400

    private static func routeVoice(_ route: ElevenLabsVoice) -> String {
        let id = ElevenLabsVoice.savedVoiceID() ?? route.voiceID ?? ElevenLabsVoice.defaultVoiceID
        return "\(route.engineName):\(id)"
    }

    private func speakOpenAI(_ text: String, began: Date) async -> String? {
        guard let prepared = OpenAITTSVoice.streamingRequest(text) else { return nil }
        let deadline = began.addingTimeInterval(VoiceTTSChain.firstAudioTimeout)
        let feeder = PCMStreamFeeder(chain: chain) { [weak self] in self?.markAudioReady() }
        feeder.process = { [weak self] samples, rate in self?.speechOutput.process(samples, sampleRate: rate) ?? samples }
        let session = Self.openAISession
        let chunkBytes = Self.pcmChunkBytes
        let attempt = Task { () -> String? in
            if prepared.rawPCM {
                let result = await Self.collectPCMStream(session: session, request: prepared.request, chunkBytes: chunkBytes, began: nil, deadline: deadline) { [weak self] chunk in
                    await MainActor.run {
                        guard let self, self.mayCommitAudio() else { feeder.discard(); return false }
                        feeder.push(chunk)
                        return true
                    }
                }
                guard result.status == 200, !result.timedOutBeforeFirstAudio, !result.threw else {
                    feeder.discard()
                    return nil
                }
                if mayCommitAudio() {
                    feeder.finish()
                } else {
                    feeder.discard()
                }
                return feeder.scheduledAny ? prepared.voice : nil
            }
            guard let body = await Self.fetchOpenAIAudio(session: session, request: prepared.request) else { return nil }
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("zeus-openai-tts-\(UUID().uuidString).wav")
            guard (try? body.write(to: url)) != nil else { return nil }
            guard mayCommitAudio() else { try? FileManager.default.removeItem(at: url); return nil }
            guard chain.scheduleFile(url) else { return nil }
            markAudioReady()
            return prepared.voice
        }
        let timer = Task {
            try? await Task.sleep(for: .seconds(VoiceTTSChain.firstAudioTimeout))
            if !feeder.receivedAny { attempt.cancel() }
        }
        let voice = await withTaskCancellationHandler {
            await attempt.value
        } onCancel: {
            attempt.cancel()
            timer.cancel()
        }
        timer.cancel()
        return voice
    }

    /// Reads Gemini 3.8 TTS Interactions API SSE (`stream: true`) completely off the main actor,
    /// pushing decoded 24 kHz PCM chunks as they arrive and falling back to unary JSON if the server responds non-SSE.
    private nonisolated static func collectGeminiAudioStream(
        session: URLSession,
        request: URLRequest,
        deadline: Date,
        onChunk: @escaping @Sendable (Data) async -> Bool
    ) async -> (status: Int, deliveredAny: Bool, timedOutBeforeFirstAudio: Bool, threw: Bool) {
        var deliveredAny = false
        var pendingByte: UInt8?
        let maxSSELineBytes = 4 * 1024 * 1024
        let maxUnaryBytes = 16 * 1024 * 1024
        func emitAligned(_ raw: Data) async -> Bool {
            var aligned = Data()
            if let carry = pendingByte {
                aligned.reserveCapacity(raw.count + 1)
                aligned.append(carry)
                aligned.append(raw)
                pendingByte = nil
            } else {
                aligned = raw
            }
            if aligned.count % 2 == 1 {
                pendingByte = aligned.removeLast()
            }
            guard !aligned.isEmpty else { return true }
            deliveredAny = true
            return await onChunk(aligned)
        }
        do {
            let (bytes, response) = try await session.bytes(for: request)
            let http = response as? HTTPURLResponse
            let status = http?.statusCode ?? 200
            guard status == 200 else {
                return (status, false, false, false)
            }
            let contentType = http?.value(forHTTPHeaderField: "Content-Type")?.lowercased() ?? ""
            if contentType.contains("text/event-stream") {
                var parser = GeminiTTSStreamParser()
                var lineBuffer = Data()
                lineBuffer.reserveCapacity(4_096)
                for try await byte in bytes {
                    if Task.isCancelled { return (status, deliveredAny, false, false) }
                    if !deliveredAny, Date() > deadline {
                        return (status, false, true, false)
                    }
                    if byte == 0x0A {
                        let line = String(decoding: lineBuffer, as: UTF8.self)
                        lineBuffer.removeAll(keepingCapacity: true)
                        if let event = parser.feedLine(line) {
                            switch event {
                            case .audio(let pcm):
                                if !(await emitAligned(pcm)) { return (status, deliveredAny, false, false) }
                            case .completed:
                                return (status, deliveredAny, false, false)
                            case .error:
                                return (500, deliveredAny, false, false)
                            }
                        }
                    } else {
                        if lineBuffer.count >= maxSSELineBytes {
                            return (500, deliveredAny, false, false)
                        }
                        lineBuffer.append(byte)
                    }
                }
                if !lineBuffer.isEmpty, let event = parser.feedLine(String(decoding: lineBuffer, as: UTF8.self)) {
                    switch event {
                    case .audio(let pcm):
                        _ = await emitAligned(pcm)
                    case .completed:
                        return (status, deliveredAny, false, false)
                    case .error:
                        return (500, deliveredAny, false, false)
                    }
                }
                if let event = parser.finish() {
                    switch event {
                    case .audio(let pcm):
                        _ = await emitAligned(pcm)
                    case .completed:
                        break
                    case .error:
                        return (500, deliveredAny, false, false)
                    }
                }
                return (status, deliveredAny, false, false)
            } else {
                // Proxy or server returned a unary JSON envelope: decode once off-main.
                var full = Data()
                for try await byte in bytes {
                    if Task.isCancelled { return (status, false, false, false) }
                    if full.count >= maxUnaryBytes { return (500, false, false, false) }
                    full.append(byte)
                }
                if let pcm = GeminiTTSRequest.pcm(fromResponse: full), !pcm.isEmpty {
                    _ = await emitAligned(pcm)
                }
                return (status, deliveredAny, false, false)
            }
        } catch {
            return (0, deliveredAny, false, true)
        }
    }

    /// Streams Gemini 3.8 Flash / Flash-Lite TTS with `speech_metadata.style` factors off the main actor.
    func speakGeminiDirect(
        _ text: String,
        voice: String? = nil,
        model: GeminiTTSModel? = nil,
        factors: GeminiVoiceFactors? = nil
    ) async -> String? {
        let epoch = speakEpoch
        guard case .proceed(let line) = VoicePathSeam.admitTTS(text: text, ownedEpoch: epoch, activeEpoch: speakEpoch, cancelled: Task.isCancelled) else { return nil }
        directGeminiTask?.cancel()
        ExplanationAudioArbitration.yieldToNewCapture()
        chain.muted = false
        let task = Task<String?, Never> { @MainActor [weak self] in
            guard let self else { return nil }
            self.lineEpoch = epoch
            guard self.mayCommitAudio() else { return nil }
            return await self.speakGemini(line, began: Date(), voiceOverride: voice, modelOverride: model, factorsOverride: factors)
        }
        directGeminiTask = task
        let result = await task.value
        if directGeminiTask == task { directGeminiTask = nil }
        return result
    }

    private func speakGemini(
        _ text: String,
        began: Date,
        voiceOverride: String? = nil,
        modelOverride: GeminiTTSModel? = nil,
        factorsOverride: GeminiVoiceFactors? = nil
    ) async -> String? {
        let prepared = GeminiTTSVoice.preparedText(text, factorsOverride: factorsOverride)
        guard let config = GeminiTTSVoice.config(
            stream: true,
            voiceOverride: voiceOverride,
            modelOverride: modelOverride,
            factorsOverride: factorsOverride
        ),
              let request = GeminiTTSRequest.makeRequest(text: prepared, config: config, timeout: 25) else { return nil }
        let deadline = began.addingTimeInterval(VoiceTTSChain.firstAudioTimeout + 4)
        let feeder = PCMStreamFeeder(chain: chain) { [weak self] in self?.markAudioReady() }
        feeder.process = { [weak self] samples, rate in self?.speechOutput.process(samples, sampleRate: rate) ?? samples }
        let session = Self.urlSession === URLSession.shared ? Self.geminiSession : Self.urlSession
        let attempt = Task { () -> String? in
            let result = await Self.collectGeminiAudioStream(session: session, request: request, deadline: deadline) { [weak self] chunk in
                await MainActor.run {
                    guard let self, self.mayCommitAudio() else { feeder.discard(); return false }
                    feeder.push(chunk)
                    return true
                }
            }
            if result.status == 401 || result.status == 403 {
                if countsAsFailure() { VoiceSettings.shared.noteProviderFailure(.gemini, reason: .http401) }
                feeder.discard()
                return nil
            }
            if result.status == 429 {
                if countsAsFailure() { VoiceSettings.shared.noteProviderFailure(.gemini, reason: .quota) }
                feeder.discard()
                return nil
            }
            if result.timedOutBeforeFirstAudio {
                feeder.discard()
                return nil
            }
            if result.threw || result.status != 200 {
                if !mayCommitAudio() || !result.deliveredAny {
                    feeder.discard()
                    return nil
                }
                feeder.finish()
                return feeder.scheduledAny ? config.voice : nil
            }
            if mayCommitAudio() {
                feeder.finish()
            } else {
                feeder.discard()
            }
            return feeder.scheduledAny ? config.voice : nil
        }
        let timer = Task {
            try? await Task.sleep(for: .seconds(VoiceTTSChain.firstAudioTimeout + 4))
            guard !Task.isCancelled else { return }
            if !feeder.receivedAny { attempt.cancel() }
        }
        let voice = await withTaskCancellationHandler {
            await attempt.value
        } onCancel: {
            attempt.cancel()
            timer.cancel()
        }
        timer.cancel()
        return voice
    }

    private nonisolated static func fetchGoogleCloudPCM(
        session: URLSession,
        request: URLRequest
    ) async -> (status: Int, pcm: Data?) {
        do {
            let (data, response) = try await session.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard (200...299).contains(status) else { return (status, nil) }
            return (status, GoogleCloudTTSAdapter.pcm(fromResponse: data))
        } catch {
            return (0, nil)
        }
    }

    private func speakGoogleCloud(_ text: String, began: Date) async -> String? {
        _ = began
        let timeoutSeconds = VoiceTTSChain.firstAudioTimeout + 4
        guard let built = GoogleCloudTTSVoice.makeRequest(text: text, timeout: timeoutSeconds) else { return nil }
        let session = Self.urlSession === URLSession.shared ? Self.googleCloudSession : Self.urlSession
        let request = built.request
        let voiceID = built.voice
        let fetch = Task.detached(priority: .userInitiated) {
            await Self.fetchGoogleCloudPCM(session: session, request: request)
        }
        let timer = Task {
            try? await Task.sleep(for: .seconds(timeoutSeconds))
            guard !Task.isCancelled else { return }
            fetch.cancel()
        }
        let outcome = await withTaskCancellationHandler {
            await fetch.value
        } onCancel: {
            fetch.cancel()
            timer.cancel()
        }
        timer.cancel()
        if outcome.status == 401 || outcome.status == 403 {
            if countsAsFailure() { VoiceSettings.shared.noteProviderFailure(.googleCloud, reason: .http401) }
            return nil
        }
        if outcome.status == 429 {
            if countsAsFailure() { VoiceSettings.shared.noteProviderFailure(.googleCloud, reason: .quota) }
            return nil
        }
        guard let pcm = outcome.pcm, !pcm.isEmpty, mayCommitAudio() else {
            return nil
        }
        let feeder = PCMStreamFeeder(chain: chain) { [weak self] in self?.markAudioReady() }
        feeder.process = { [weak self] samples, rate in self?.speechOutput.process(samples, sampleRate: rate) ?? samples }
        feeder.push(pcm)
        feeder.finish()
        return feeder.scheduledAny ? voiceID : nil
    }

    private func speakKokoro(_ text: String, voice: String, speed: Double, began: Date) async -> Bool {
        guard let url = await KokoroVoice.render(text, voice: voice, speed: speed) else { return false }
        // Rendering takes seconds: if the owner interrupted meanwhile, the finished line is thrown away, never played.
        guard mayCommitAudio() else { try? FileManager.default.removeItem(at: url); return false }
        if Date().timeIntervalSince(began) > VoiceTTSChain.firstAudioTimeout + 30 {
            try? FileManager.default.removeItem(at: url)
            return false
        }
        guard chain.scheduleFile(url) else { return false }
        markAudioReady()
        return true
    }

    private func speakChatterbox(_ text: String, began: Date) async -> Bool {
        guard let url = await ChatterboxVoice.render(text) else { return false }
        guard mayCommitAudio() else { try? FileManager.default.removeItem(at: url); return false }
        guard chain.scheduleFile(url) else { return false }
        markAudioReady()
        return true
    }

    /// The deepest Mac voice, rendered to buffers and played through the Ultron chain. If the system
    /// produces no buffers it is spoken directly, still with the deep voice, never the default one.
    private func speakSystem(_ text: String) async -> String? {
        // The answer is spoken in the language Tony used: the best installed voice for that language.
        let voice = SpokenLanguage.detect(text).flatMap { systemVoice(forLanguage: $0) } ?? self.voice
        let name = voice.map { "\($0.name) \(Self.qualityName($0.quality))" } ?? "default"
        func utterance() -> AVSpeechUtterance {
            let item = AVSpeechUtterance(string: text)
            item.voice = voice
            item.rate = UltronSystemVoicePick.rate(defaultRate: Self.systemRate)
            item.pitchMultiplier = UltronSystemVoicePick.pitchMultiplier
            item.prefersAssistiveTechnologySettings = false
            return item
        }
        guard chain.prepare() else {
            guard mayCommitAudio() else { return nil }
            markAudioReady()
            synthesizer.speak(ZeusSound.audible(utterance()))
            return name + " (no audio output for the effect)"
        }
        let (stream, continuation) = AsyncStream<SystemVoiceRender.Box>.makeStream()
        systemRenderID &+= 1
        let myRenderID = systemRenderID
        systemContinuation?.finish()
        systemContinuation = continuation
        systemRendering = true
        defer {
            if systemRenderID == myRenderID {
                systemContinuation = nil
                systemRendering = false
            }
        }
        SystemVoiceRender.render(utterance(), with: synthesizer,
                                 deliver: { continuation.yield($0) }, finished: { continuation.finish() })
        @MainActor final class RenderProgress {
            var gotAudio = false
            var lastBufferAt = ContinuousClock.now
        }
        let progress = RenderProgress()
        let startedAt = ContinuousClock.now
        let watchdog = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                guard !Task.isCancelled else { break }
                guard let self, self.mayCommitAudio(), self.systemRenderID == myRenderID else {
                    continuation.finish()
                    break
                }
                let now = ContinuousClock.now
                if !progress.gotAudio, now - startedAt >= .seconds(3) {
                    continuation.finish()
                    break
                }
                if progress.gotAudio, now - progress.lastBufferAt >= .seconds(4) {
                    continuation.finish()
                    break
                }
            }
        }
        var line: Int?
        for await box in stream {
            if !mayCommitAudio() || systemRenderID != myRenderID { break }
            if chain.schedule(box.buffer) {
                line = chain.lineNumber
                if !progress.gotAudio { markAudioReady() }
                progress.gotAudio = true
                progress.lastBufferAt = ContinuousClock.now
            }
        }
        watchdog.cancel()
        // A newer render may have taken over; its line is left alone.
        if progress.gotAudio, mayCommitAudio() { chain.endLine(line) }
        if !progress.gotAudio, mayCommitAudio(), systemRenderID == myRenderID {
            // The effect engine holds the output. Release it before the Mac voice speaks,
            // or the direct utterance is silent.
            chain.releaseOutput()
            synthesizer.stopSpeaking(at: .immediate)
            VoiceLog.log("speak", "system voice gave no buffers; speaking it directly")
            markAudioReady()
            synthesizer.speak(ZeusSound.audible(utterance()))
        }
        return name
    }

    private func systemVoice(forLanguage code: String) -> AVSpeechSynthesisVoice? {
        if let current = voice, current.language.lowercased().hasPrefix(code) { return current }
        if let cached = systemVoices[code] { return cached }
        let picked = Self.bestVoice(for: code)
        systemVoices[code] = picked
        return picked
    }

    // MARK: Silent preview and self-test

    /// Renders one line to a WAV for silent Settings tests (K2), through the Ultron chain offline.
    func renderTestLine(_ text: String, to destination: URL) async -> Bool {
        let settings = VoiceSettings.shared
        for decision in settings.routeDecisions() {
            switch decision.engine {
            case .system:
                if await renderSystem(text, to: destination) { return true }
            case .elevenLabs:
                if let url = await renderElevenLabsFile(text), (try? VoiceWAVPlayback.writeProcessedCopy(from: url, to: destination)) != nil {
                    try? FileManager.default.removeItem(at: url)
                    return true
                }
            case .openAI:
                if let url = await OpenAITTSVoice.render(text, session: Self.urlSession), (try? VoiceWAVPlayback.writeProcessedCopy(from: url, to: destination)) != nil {
                    try? FileManager.default.removeItem(at: url)
                    return true
                }
            case .gemini:
                if let url = await GeminiTTSVoice.render(text, session: Self.urlSession), (try? VoiceWAVPlayback.writeProcessedCopy(from: url, to: destination)) != nil {
                    try? FileManager.default.removeItem(at: url)
                    return true
                }
            case .googleCloud:
                if let url = await GoogleCloudTTSVoice.render(text, session: Self.urlSession), (try? VoiceWAVPlayback.writeProcessedCopy(from: url, to: destination)) != nil {
                    try? FileManager.default.removeItem(at: url)
                    return true
                }
            case .kokoro:
                if let url = await KokoroVoice.render(text, voice: settings.kokoroVoice, speed: settings.kokoroSpeed),
                   (try? VoiceWAVPlayback.writeProcessedCopy(from: url, to: destination)) != nil {
                    try? FileManager.default.removeItem(at: url)
                    return true
                }
            case .chatterbox:
                if let url = await ChatterboxVoice.render(text), (try? VoiceWAVPlayback.writeProcessedCopy(from: url, to: destination)) != nil {
                    try? FileManager.default.removeItem(at: url)
                    return true
                }
            }
        }
        return false
    }

    private func renderSystem(_ text: String, to destination: URL) async -> Bool {
        let item = AVSpeechUtterance(string: text)
        item.voice = voice
        item.rate = UltronSystemVoicePick.rate(defaultRate: Self.systemRate)
        item.pitchMultiplier = UltronSystemVoicePick.pitchMultiplier
        let (stream, continuation) = AsyncStream<SystemVoiceRender.Box>.makeStream()
        SystemVoiceRender.render(item, with: synthesizer, deliver: { continuation.yield($0) }, finished: { continuation.finish() })
        var buffers: [AVAudioPCMBuffer] = []
        let watchdog = Task { @MainActor in
            try? await Task.sleep(for: .seconds(8))
            continuation.finish()
        }
        for await box in stream { if let converted = UltronAudioChain.convert(box.buffer) { buffers.append(converted) } }
        watchdog.cancel()
        let frames = buffers.reduce(0) { $0 + Int($1.frameLength) }
        guard frames > 0, let joined = AVAudioPCMBuffer(pcmFormat: UltronAudioChain.format, frameCapacity: AVAudioFrameCount(frames)),
              let target = joined.floatChannelData?[0] else { return false }
        var offset = 0
        for buffer in buffers {
            guard let source = buffer.floatChannelData?[0] else { continue }
            for index in 0..<Int(buffer.frameLength) { target[offset + index] = source[index] }
            offset += Int(buffer.frameLength)
        }
        joined.frameLength = AVAudioFrameCount(frames)
        guard let processed = UltronOfflineRender.render(joined, parameters: UltronVoiceEffect.parameters),
              let file = try? AVAudioFile(forWriting: destination, settings: UltronAudioChain.format.settings),
              (try? file.write(from: processed)) != nil else { return false }
        return true
    }

    private func renderElevenLabsFile(_ text: String) async -> URL? {
        guard let route = ElevenLabsVoice.loadRoutes().first else { return nil }
        do {
            let (data, response) = try await Self.urlSession.data(for: route.request(for: text))
            guard let http = response as? HTTPURLResponse, http.statusCode == 200, !data.isEmpty else { return nil }
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("zeus-eleven-\(UUID().uuidString).pcm")
            try data.write(to: url)
            return url
        } catch {
            return nil
        }
    }

    /// The owner's self-test: one fixed line through every engine that is available, with the effect.
    func selfTest(line: String, muted: Bool) async -> [VoiceSelfTestRow] {
        let settings = VoiceSettings.shared
        let availability = settings.ultronAvailability()
        let percent = Int(UltronEffectParameters.percent(fromIntensity: UltronVoiceEffect.intensity))
        chain.muted = muted
        defer { chain.muted = false }
        var rows: [VoiceSelfTestRow] = []
        for engine in UltronEngine.allCases {
            if let why = availability.skipReason(engine) {
                rows.append(VoiceSelfTestRow(engine: engine.logName, available: false, reason: why, spoke: false, firstAudioMs: nil, effectPercent: percent))
                continue
            }
            stop()
            let selfTestEpoch = speakEpoch
            lineEpoch = selfTestEpoch
            lineOnStart = nil
            lineBase = 0
            audioReadyAt = nil
            let began = Date()
            let name = await attempt(engine, line, settings: settings, began: began)
            let ms = audioReadyAt.map { Int($0.timeIntervalSince(began) * 1000) }
            let waitUntil = Date().addingTimeInterval(25)
            while ProviderSentencePump.holds(chainPlaying: chain.isPlaying, systemRendering: systemRendering, providerPlaying: ProviderPlaybackGate.shared.isPlaying) || synthesizer.isSpeaking,
                  Date() < waitUntil,
                  VoicePathSeam.ttsMayCommit(ownedEpoch: selfTestEpoch, activeEpoch: speakEpoch, cancelled: Task.isCancelled) {
                try? await Task.sleep(for: .milliseconds(80))
            }
            let reason = name.map { "spoke with \($0)" } ?? "engine produced no audio"
            rows.append(VoiceSelfTestRow(engine: engine.logName, available: true, reason: reason, spoke: name != nil && ms != nil, firstAudioMs: ms, effectPercent: percent))
        }
        return rows
    }

    // MARK: System voice choice

    nonisolated static func systemCandidates() -> [UltronSystemVoicePick.Candidate] {
        AVSpeechSynthesisVoice.speechVoices().map {
            UltronSystemVoicePick.Candidate(name: $0.name, language: $0.language, quality: $0.quality.rawValue, identifier: $0.identifier)
        }
    }

    /// True when no Enhanced or Premium Mac voice is installed for the language (Settings shows a one-time hint).
    nonisolated static func needsBetterMacVoice(languageCode: String) -> Bool {
        UltronSystemVoicePick.suggestsBetterVoice(from: systemCandidates(), languageCode: languageCode)
    }

    /// The model name for the engine that just spoke, for the Test voice panel.
    func modelDescription(engine: String) -> String {
        switch engine {
        case "elevenlabs": lastElevenModel ?? ElevenLabsQuality.fastModel
        case "openai": OpenAITTSVoice.config()?.model ?? "-"
        case "gemini": VoiceSettings.shared.geminiModel.rawValue
        case "googlecloud": "google-cloud-tts"
        default: "-"
        }
    }

    /// The deepest male macOS voice for the language, never Samantha. Nil when none qualifies.
    nonisolated static func bestVoice(for languageCode: String) -> AVSpeechSynthesisVoice? {
        let candidates = systemCandidates()
        guard let pick = UltronSystemVoicePick.pick(from: candidates, languageCode: languageCode) else { return nil }
        return AVSpeechSynthesisVoice(identifier: pick.identifier)
    }
}

/// Schedules streamed PCM for one sentence immediately on chunk 0, keeping only a tiny 10 ms tail
/// look-ahead (480 bytes at 24 kHz mono Int16) so the first audio starts right away while the last
/// buffer still receives its tail fade (`AudioEdge`) and sentences join without a click.
@MainActor
final class PCMStreamFeeder {
    private static let tailHoldBytes = 480 // 10 ms at 24 kHz 16-bit mono PCM

    private let chain: UltronAudioChain
    private let onFirstAudio: () -> Void
    private var pending = Data()
    private var first = true
    private var line: Int?
    private(set) var receivedAny = false
    private(set) var scheduledAny = false

    var process: ([Float], Double) -> [Float] = { samples, _ in samples }

    init(chain: UltronAudioChain, onFirstAudio: @escaping () -> Void) {
        self.chain = chain
        self.onFirstAudio = onFirstAudio
    }

    func push(_ data: Data) {
        guard !data.isEmpty else { return }
        receivedAny = true
        pending.append(data)
        let available = pending.count - Self.tailHoldBytes
        let emitBytes = available & ~1
        if emitBytes >= 2 {
            let chunk = Data(pending.prefix(emitBytes))
            pending.removeFirst(emitBytes)
            flush(chunk, tail: false)
        }
    }

    /// The sentence's last buffer, with its tail fade.
    func finish() {
        guard !pending.isEmpty else { return endLine() }
        let held = pending
        pending.removeAll(keepingCapacity: false)
        flush(held, tail: true)
    }

    /// Drops the held tail. A stream that already queued audio still ends its line.
    func discard() {
        pending.removeAll(keepingCapacity: false)
        endLine()
    }

    private func endLine() {
        if let line { chain.endLine(line) }
    }

    private func flush(_ data: Data, tail: Bool) {
        let shaped = Self.shaped(data, using: process)
        if chain.scheduleInt16(shaped, fadeHead: first, fadeTail: tail) {
            if !scheduledAny { onFirstAudio() }
            scheduledAny = true
            if !tail { line = chain.lineNumber }
        } else if tail {
            endLine()
        }
        first = false
    }

    /// Runs the injected processor. Single contiguous output allocation avoids per-sample heap churn.
    private static func shaped(_ data: Data, using process: ([Float], Double) -> [Float]) -> Data {
        let frames = data.count / 2
        guard frames > 0 else { return data }
        var samples = [Float]()
        samples.reserveCapacity(frames)
        data.withUnsafeBytes { raw in
            for index in 0..<frames {
                let sample = Int16(littleEndian: raw.loadUnaligned(fromByteOffset: index * 2, as: Int16.self))
                samples.append(Float(sample) / 32_768)
            }
        }
        let processed = process(samples, 24_000)
        var out = Data(count: processed.count * 2)
        out.withUnsafeMutableBytes { (raw: UnsafeMutableRawBufferPointer) in
            for index in 0..<processed.count {
                let sample = processed[index]
                let bounded = sample.isFinite ? max(-1.0, min(1.0, sample)) : 0
                let clamped = max(-32_768, min(32_767, Int(bounded * 32_768)))
                let bits = UInt16(bitPattern: Int16(clamped))
                raw[index * 2] = UInt8(truncatingIfNeeded: bits)
                raw[index * 2 + 1] = UInt8(truncatingIfNeeded: bits >> 8)
            }
        }
        return out
    }
}
