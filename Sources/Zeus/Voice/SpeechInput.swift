import AVFoundation
import Speech
import ZeusCore
import ZeusObjCGuard

/// Microphone → Apple speech recognition (on-device when the language supports it).
/// Free, no API key. Deepgram / AssemblyAI streaming can slot in later behind the same calls.
final class SpeechInput: @unchecked Sendable {
    enum InputError: LocalizedError {
        case recognizerUnavailable
        case onDeviceUnavailable
        case inputUnavailable
        case invalidCapturePolicy
        var errorDescription: String? {
            switch self {
            case .recognizerUnavailable:
                "Speech recognition isn't available for this language right now."
            case .onDeviceUnavailable:
                "On-device speech recognition isn't available for this language. Nothing was recorded. Pick another language or engine, or allow Apple server recognition in settings."
            case .inputUnavailable:
                "The selected microphone is unavailable or has an invalid audio format."
            case .invalidCapturePolicy:
                "The recording limit is invalid."
            }
        }
    }

    // Handlers and flags below are read on the audio and Apple callback threads and written on
    // the main actor, so every access goes through `lock`.
    private var levelHandler: (@Sendable (Double) -> Void)?
    private var partialHandler: (@Sendable (String) -> Void)?
    private var identifiedPartialHandler: (@Sendable (Int, UInt64, String) -> Void)?
    private var samplesHandler: (@Sendable ([Float]) -> Void)?
    private var recognizesFlag = true
    private var serverAllowed = false
    private var captureFailureHandler: (@Sendable (Int, UInt64, CaptureFailure) -> Void)?
    private var configurationObserver: (any NSObjectProtocol)?
    /// The format the recognition request was opened with; a rebuilt tap converts to it.
    private var requestFormat: AVAudioFormat?

    enum CaptureFailure: Equatable, Sendable { case durationLimit, sampleLimit, configurationChanged }
    struct CapturePolicy: Equatable, Sendable {
        var strictDeviceSelection = false
        var maximumSeconds: Double?
        var maximumSamples: Int?
        var cancelOnConfigurationChange = false

        static let explanation = Self(strictDeviceSelection: true, maximumSeconds: 90,
                                      maximumSamples: 90 * 16_000, cancelOnConfigurationChange: true)
        var isValid: Bool {
            (maximumSeconds.map { $0.isFinite && $0 > 0 && $0 <= 90 } ?? true)
                && (maximumSamples.map { $0 > 0 && $0 <= 90 * 16_000 } ?? true)
        }
        func failure(elapsed: Double, storedSamples: Int, incomingSamples: Int) -> CaptureFailure? {
            if let maximumSeconds, !elapsed.isFinite || elapsed >= maximumSeconds { return .durationLimit }
            if let maximumSamples, incomingSamples > maximumSamples - min(storedSamples, maximumSamples) { return .sampleLimit }
            return nil
        }
    }

    var onCaptureFailure: (@Sendable (Int, UInt64, CaptureFailure) -> Void)? {
        get { lock.withLock { captureFailureHandler } }
        set { lock.withLock { captureFailureHandler = newValue } }
    }

    static func validInputFormat(sampleRate: Double, channels: UInt32) -> Bool {
        sampleRate.isFinite && sampleRate >= 8_000 && sampleRate <= 384_000 && channels > 0 && channels <= 32
    }

    /// Mic level 0…1, called on the audio thread.
    var onLevel: (@Sendable (Double) -> Void)? {
        get { lock.withLock { levelHandler } }
        set { lock.withLock { levelHandler = newValue } }
    }
    /// Live transcript while speaking, called off the main thread.
    var onPartial: (@Sendable (String) -> Void)? {
        get { lock.withLock { partialHandler } }
        set { lock.withLock { partialHandler = newValue } }
    }
    /// Same transcript, tagged with the speech session ID and the controller generation that
    /// started the session, so a queued update can be checked when it runs.
    var onIdentifiedPartial: (@Sendable (Int, UInt64, String) -> Void)? {
        get { lock.withLock { identifiedPartialHandler } }
        set { lock.withLock { identifiedPartialHandler = newValue } }
    }
    /// Names and jargon the recognizer should expect (custom vocabulary).
    var contextualStrings: [String] = []
    /// Keep the audio as 16 kHz samples for a local model (dictation).
    var recordsSamples = false
    /// Each converted 16 kHz chunk as it arrives (when `recordsSamples`), for a streaming engine.
    /// Called on the audio thread.
    var onSamples: (@Sendable ([Float]) -> Void)? {
        get { lock.withLock { samplesHandler } }
        set { lock.withLock { samplesHandler = newValue } }
    }
    /// Run Apple recognition alongside (live words). Off when only a local model listens.
    var recognizes: Bool {
        get { lock.withLock { recognizesFlag } }
        set { lock.withLock { recognizesFlag = newValue } }
    }
    /// Off by default: Apple recognition must run on this Mac. Only an explicit, separate user
    /// choice may set this, because the audio then goes to Apple's servers.
    var allowServerRecognition: Bool {
        get { lock.withLock { serverAllowed } }
        set { lock.withLock { serverAllowed = newValue } }
    }
    /// Set true when an external/local engine owns the final transcript so `stop()` returns
    /// Apple's latest partial immediately instead of waiting for Apple's final pass.
    private var preferImmediateStopFlag = false
    /// Session currently running its bounded 80 ms CoreAudio tail drain so overlapping `stop()`
    /// calls never double-drain or race against `cancel()`.
    private var drainingStopSession: Int?
    var preferImmediateStop: Bool {
        get { lock.withLock { preferImmediateStopFlag } }
        set { lock.withLock { preferImmediateStopFlag = newValue } }
    }
    /// Core Audio UID of the microphone to use; nil follows the system input.
    var deviceUID: String?
    /// `talk-hold` or `murmur-tap`. The flush lines carry this word and no transcript.
    var sttPathName = STTFlushLines.talkHold
    private var sttGeneration = 0
    private var sttFlushed = true
    private var sttArmedUptime: TimeInterval?
    private var sttCaptureStart = "-"
    private var sttAttempts = 0
    private var sttFailed = 0
    /// A chosen device was applied, so dropping the choice must point back at the system input.
    private var usedDevice = false

    // Regression (QA round 9, real E2E): a *second* hold-to-dictate turn in the same app run
    // reliably came back with no speech at all -- `~/Library/Application Support/Zeus/Dictation/
    // history` showed the first turn's audio.wav was ~6 s of real speech, correctly transcribed,
    // but the second turn's was silent/garbage despite `say` genuinely playing through the
    // speakers for the full hold. Root cause: reusing one `AVAudioEngine` across `stop()`/
    // `start()` cycles -- after `engine.stop()`, re-reading `engine.inputNode.outputFormat`
    // and re-installing a tap on the *same* engine is a known-fragile AVAudioEngine pattern;
    // the input node can come back with a stale/invalid format on the next `start()`. A fresh
    // `AVAudioEngine()` per turn (built in `start()`, see below) sidesteps that state machine
    // entirely -- this is Apple's own documented workaround for repeated start/stop engines.
    private var engine: any CaptureEngine = AVCaptureEngine(AVAudioEngine())
    /// Builds each turn's engine. Tests swap in a fake; production wraps a fresh `AVAudioEngine`.
    var captureEngineFactory: () -> any CaptureEngine = { AVCaptureEngine(AVAudioEngine()) }
    private var recognizer: SFSpeechRecognizer?
    /// Stage clock for this turn. Milliseconds from key-down. Never stores transcript text.
    private var trace = STTLatencyTrace(path: .talkHold)
    private var traceArmed = false
    private var armedGeneration = 0
    private var traceCancelled = false
    /// Same generation and cancelled flag `noteDelivered` asks. The call site cannot pass a literal.
    private var delivery = STTLiveDelivery()
    private var keyDownUptime: TimeInterval?
    private var heardSpeech = false
    private var silenceMarked = false
    private var lastEmittedPartial = ""
    private var modelGate = STTModelGate()
    private var warmupTask: SFSpeechRecognitionTask?
    private var turnFailure: STTFailure = .none
    private let lock = NSLock()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    struct TimedSegment: Equatable, Sendable {
        let substring: String
        let timestamp: TimeInterval
        let duration: TimeInterval
    }

    private var latest = ""
    private var latestSegments: [TimedSegment] = []
    private var finished = false
    private var waiters: [CheckedContinuation<String, Never>] = []
    /// Bumped on every start, so a cancelled task's late callbacks can't end the next turn.
    private var generation = 0
    private var samples: [Float] = []
    private var resampler: AudioSamples.Resampler?

    /// Returns and clears the most recent Apple Speech transcription segment timestamps.
    func takeTranscriptionSegments() -> [TimedSegment] {
        lock.withLock {
            let out = latestSegments
            latestSegments = []
            return out
        }
    }
    /// What the current (or last) turn's input saw. Guarded by `lock`.
    private var captureDiagnostics = CaptureDiagnostics()
    // Regression (QA round 9, real E2E): a held dictation with a mid-sentence pause ("Meet me at
    // three, no, four pm.", PLAN-QA7's own self-correction example) consistently came back as
    // just "No." -- Apple's on-device recognizer ends a recognition task on its own the moment it
    // decides an utterance is finished (a short word before a pause reads exactly like one), and
    // the old code treated *any* `result.isFinal` as "the turn is over", locking in whatever
    // partial text existed at that moment and leaving the rest of the hold's audio un-transcribed.
    // Fix: track whether the person actually released the key (`stopRequested`); an early
    // `isFinal` while they're still holding it folds the text seen so far into `finalizedText`
    // and opens a fresh request/task to keep listening, so a mid-hold pause never truncates the
    // dictation. Only a real `stop()`/`cancel()` is allowed to end things for good.
    private var finalizedText = ""
    /// The recorder's phase (guarded by `lock`): recording, restarting after an early final or an error,
    /// or stopping. The restart decisions and the bound on error restarts live in `SpeechRecorder`.
    private var recorder = SpeechRecorder.State.idle
    /// Bumped each time an Apple recognition task is created. A restart that loses to stop or to a
    /// newer attempt must not store its task. Guarded by `lock`.
    private var recognitionAttempt = 0
    /// No more audio is wanted for the current session. Read and written only while holding `lock`.
    private var stopRequested: Bool {
        get { recorder.isStopping }
        set { if newValue { recorder = SpeechRecorder.reduce(recorder, .stopRequested(session: generation)).0 } }
    }
    // PLAN-QA7 P0 item J (Tony 04:15 BRT, woken by test audio): quiet-hours E2E proves dictation
    // without ever playing a sound. While this is true the live tap's (silent-room) buffers are
    // dropped so they never interleave with `injectFile`'s file-sourced buffers on the same
    // request.
    private var suppressLiveTap = false

    /// Who a recognition task reports for: the session it belongs to and the controller turn
    /// that started that session. Carried through the restart after Apple ends an utterance early.
    struct RecognitionTurn: Equatable, Sendable {
        let sessionID: Int
        let origin: UInt64

        func restarted() -> RecognitionTurn { self }

        func emit(_ text: String, legacy: (@Sendable (String) -> Void)?,
                  identified: (@Sendable (Int, UInt64, String) -> Void)?) {
            legacy?(text)
            identified?(sessionID, origin, text)
        }
    }

    private var captureStartedUptime: TimeInterval = 0
    private var lastAudioDeliveryUptime: TimeInterval?
    private var digitalSilenceBeganUptime: TimeInterval?
    private var captureHasNonZeroAudio = false
    private var stallRestarts = 0
    private var digitalSilenceRestarts = 0
    private var stallWatchdogTask: Task<Void, Never>?

    init(locale: Locale = .current) {
        recognizer = Self.resolveAutomaticRecognizer(preferredLocale: locale)
    }

    /// Resolves an automatic locale to the first available on-device recognizer for that language
    /// before falling back to en-US (fixes international region hybrids such as en_FR or en_BR).
    static func resolveAutomaticRecognizer(preferredLocale: Locale = .current) -> SFSpeechRecognizer? {
        let candidates = STTLocaleFallback.automaticCandidates(
            currentIdentifier: preferredLocale.identifier,
            preferredLanguages: Locale.preferredLanguages
        )
        var firstAvailable: SFSpeechRecognizer?
        for identifier in candidates {
            guard let candidate = SFSpeechRecognizer(locale: Locale(identifier: identifier)) else { continue }
            if candidate.isAvailable && candidate.supportsOnDeviceRecognition {
                return candidate
            }
            if firstAvailable == nil && candidate.isAvailable {
                firstAvailable = candidate
            }
        }
        return firstAvailable ?? SFSpeechRecognizer(locale: preferredLocale) ?? SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    }

    /// Loads the on-device speech model once after the person has already granted Speech permission.
    /// Never called at launch, so startup never touches TCC.
    func prewarmIfAuthorized() {
        guard SFSpeechRecognizer.authorizationStatus() == .authorized else { return }
        if modelGate.prewarm(policy: .production) { warmOnDeviceRecognizer() }
    }

    var localeIdentifier: String { lock.withLock { recognizer?.locale.identifier ?? "en-US" } }

    /// The configured recognizer can run on this Mac without sending audio to Apple.
    var supportsOnDevice: Bool { lock.withLock { recognizer?.supportsOnDeviceRecognition ?? false } }

    /// Cached recognizers by resolved locale key so repeated key-downs skip SFSpeechRecognizer creation.
    private var recognizerCache: [String: SFSpeechRecognizer] = [:]
    private var configuredLocaleKey: String?

    /// Selects a locale for the next turn. Explicit selections never silently fall back to English.
    @discardableResult
    func configure(localeIdentifier: String?) -> Bool {
        let targetLocale = localeIdentifier.map(Locale.init(identifier:)) ?? .current
        let cacheKey = localeIdentifier ?? "__system__:\(targetLocale.identifier)"
        let (reused, needsCancel): (SFSpeechRecognizer?, Bool) = lock.withLock {
            let active = (task != nil || request != nil || (recorder != .idle && !recorder.isStopping))
            if configuredLocaleKey == cacheKey, let existing = recognizer, !active {
                return (existing, false)
            }
            return (recognizerCache[cacheKey], active)
        }
        if needsCancel { cancel() }
        if let reused {
            lock.withLock {
                recognizer = reused
                configuredLocaleKey = cacheKey
            }
            return reused.isAvailable
        }
        let configured: SFSpeechRecognizer?
        if localeIdentifier == nil {
            configured = Self.resolveAutomaticRecognizer(preferredLocale: targetLocale)
        } else {
            configured = SFSpeechRecognizer(locale: targetLocale)
        }
        lock.withLock {
            recognizer = configured
            configuredLocaleKey = cacheKey
            if let configured { recognizerCache[cacheKey] = configured }
        }
        return configured?.isAvailable == true
    }

    /// Returns the speech session ID of this turn.
    @discardableResult
    func start(controllerGeneration: UInt64 = 0, capturePolicy: CapturePolicy = .init()) throws -> Int {
        guard capturePolicy.isValid else { throw InputError.invalidCapturePolicy }
        let activeRecognizer = lock.withLock { recognizer }
        if recognizes {
            guard let activeRecognizer, activeRecognizer.isAvailable else { throw InputError.recognizerUnavailable }
            guard Self.canRecognize(onDeviceSupported: activeRecognizer.supportsOnDeviceRecognition,
                                    serverAllowed: allowServerRecognition) else { throw InputError.onDeviceUnavailable }
        }
        resetCaptureForNewStart()
        // Fresh engine every turn (see the stored property's comment): avoids the second-turn
        // silent-audio bug from reusing a stopped engine's input node.
        let capture = captureEngineFactory()
        let avEngine = (capture as? AVCaptureEngine)?.avEngine

        let request = makeRequest(recognizer: activeRecognizer)

        if capturePolicy.strictDeviceSelection {
            if let avEngine { guard Microphones.use(uid: deviceUID, on: avEngine) else { throw InputError.inputUnavailable } }
            usedDevice = deviceUID != nil
        } else if let avEngine, deviceUID != nil || usedDevice {
            usedDevice = Microphones.use(uid: deviceUID, on: avEngine) && deviceUID != nil
        }
        guard let format = capture.inputFormat(),
              Self.validInputFormat(sampleRate: format.sampleRate, channels: format.channelCount)
        else { throw InputError.inputUnavailable }
        let deviceName = Self.inputDeviceName(uid: deviceUID)
        let startedAt = ProcessInfo.processInfo.systemUptime
        lock.lock()
        // The engine changes hands in the same critical section as the generation: a stop that already
        // took the old engine closes that one, and one that comes later finds this one with its session.
        // A stop still waiting on the previous session is resumed empty so it cannot receive this turn's words.
        let abandoned = waiters
        waiters = []
        self.engine = capture
        self.request = request
        latest = ""
        latestSegments = []
        finalizedText = ""
        finished = false
        captureStartedUptime = startedAt
        lastAudioDeliveryUptime = nil
        digitalSilenceBeganUptime = nil
        captureHasNonZeroAudio = false
        stallRestarts = 0
        digitalSilenceRestarts = 0
        Self.resetLiveTapSuppression(suppress: &suppressLiveTap)
        generation += 1
        armSTTFlushHoldingLock()
        recorder = SpeechRecorder.reduce(recorder, .started(session: generation)).0
        samples = []
        resampler = recordsSamples ? AudioSamples.Resampler(from: format) : nil
        captureDiagnostics = CaptureDiagnostics(deviceName: deviceName, sampleRate: format.sampleRate,
                                                channels: Int(format.channelCount))
        requestFormat = format
        let current = generation
        let turnResampler = resampler // A stale tap must never mutate a replacement turn's converter.
        lock.unlock()
        abandoned.forEach { $0.resume(returning: "") }

        // Bluetooth headsets re-negotiate their profile when capture opens, which stops the engine and can
        // change the input format. Without `cancelOnConfigurationChange` the turn recovers in place.
        let boxedCapture = CaptureEngineBox(engine: capture)
        let observer = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: capture.notificationObject, queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            self.handleConfigurationChange(engine: boxedCapture.engine, session: current, origin: controllerGeneration,
                                           policy: capturePolicy, startedAt: startedAt)
        }
        beforeObserverStoreForTesting?()
        // A stop or a newer start in this window owns the observer slot: a stopped turn keeps no live observer.
        let stored = lock.withLock { () -> Bool in
            guard generation == current, !stopRequested else { return false }
            configurationObserver = observer
            return true
        }
        if !stored { NotificationCenter.default.removeObserver(observer) }

        // The warm-up task must be gone before this turn's task: Apple runs one at a time.
        cancelWarmup()
        _ = lock.withLock { modelGate.beginUtterance(policy: .production) }
        if recognizes, let activeRecognizer {
            beginRecognition(request: request, recognizer: activeRecognizer,
                             turn: RecognitionTurn(sessionID: current, origin: controllerGeneration))
        }

        installTap(on: capture, format: format, session: current, origin: controllerGeneration,
                   policy: capturePolicy, startedAt: startedAt, resampler: turnResampler)
        capture.prepare()
        do { try capture.start() } catch {
            // Only this turn's own engine: a newer turn that replaced it keeps its engine and observer.
            if !cancelTurn(ifSession: current) { release((capture, nil, nil)) }
            throw error
        }
        if capture is AVCaptureEngine, !capturePolicy.cancelOnConfigurationChange {
            armStallWatchdog(engine: boxedCapture, session: current, origin: controllerGeneration,
                             policy: capturePolicy, startedAt: startedAt)
        }
        if !traceArmed { noteKeyDown(path: .talkHold) }
        markTrace(.captureStart)
        markSTTCapture()
        closeCaptureIfNotOwned(capture, session: current)
        return current
    }

    /// Watches a live AVAudioEngine session for a dead capture graph (no frames arriving, or only
    /// exact digital zeros) and rebuilds it through the existing configuration-change recovery path.
    private func armStallWatchdog(engine boxedCapture: CaptureEngineBox, session current: Int, origin: UInt64,
                                  policy: CapturePolicy, startedAt: TimeInterval) {
        let watchdog = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                guard let self, !Task.isCancelled else { break }
                let now = ProcessInfo.processInfo.systemUptime
                let action: String? = self.lock.withLock {
                    guard self.generation == current, !self.stopRequested else { return "stop" }
                    let sinceStart = now - self.captureStartedUptime
                    let sinceDelivery = self.lastAudioDeliveryUptime.map { now - $0 }
                    if STTCaptureStallPolicy.shouldRestartForStall(
                        secondsSinceSessionStart: sinceStart,
                        secondsSinceLastDelivery: sinceDelivery,
                        stallRestartsSoFar: self.stallRestarts
                    ) {
                        self.stallRestarts += 1
                        self.captureStartedUptime = now
                        self.digitalSilenceBeganUptime = nil
                        return "stall"
                    }
                    let sinceSilence = self.digitalSilenceBeganUptime.map { now - $0 }
                    if STTCaptureStallPolicy.shouldRestartForDigitalSilence(
                        secondsSinceSessionStart: sinceStart,
                        secondsSinceLastDelivery: sinceDelivery,
                        secondsSinceDigitalSilenceBegan: sinceSilence,
                        captureHasNonZeroAudio: self.captureHasNonZeroAudio,
                        stallRestartsSoFar: self.stallRestarts,
                        digitalSilenceRestartsSoFar: self.digitalSilenceRestarts
                    ) {
                        self.stallRestarts += 1
                        self.digitalSilenceRestarts += 1
                        self.captureStartedUptime = now
                        self.digitalSilenceBeganUptime = nil
                        return "digital_silence"
                    }
                    return nil
                }
                if action == "stop" { break }
                if let reason = action {
                    VoiceLog.log("listen", "capture watchdog triggered (\(reason)): rebuilding input graph")
                    DispatchQueue.main.async { [weak self] in
                        guard let self, self.ownsCapture(current) else { return }
                        if boxedCapture.engine.isRunning { boxedCapture.engine.stop() }
                        self.handleConfigurationChange(engine: boxedCapture.engine, session: current, origin: origin,
                                                       policy: policy, startedAt: startedAt)
                    }
                }
            }
        }
        let previous: Task<Void, Never>? = lock.withLock {
            guard generation == current, !stopRequested else {
                watchdog.cancel()
                return nil
            }
            defer { stallWatchdogTask = watchdog }
            return stallWatchdogTask
        }
        previous?.cancel()
    }

    /// Installs the microphone tap for one session. Called at the start of a turn and again after a
    /// configuration change, always on the same recognition request (read through `request` per buffer).
    private func installTap(on input: any CaptureEngine, format: AVAudioFormat, session current: Int, origin: UInt64,
                            policy: CapturePolicy, startedAt: TimeInterval, resampler: AudioSamples.Resampler?,
                            requestConverter: AVAudioConverter? = nil) {
        input.removeInputTap()
        input.installInputTap(format: format) { [weak self] buffer, _ in
            guard let self else { return }
            let (rms, hasNonZero) = Self.measureBufferLevel(buffer)
            let deliveryUptime = ProcessInfo.processInfo.systemUptime
            let active = self.lock.withLock { () -> Bool in
                guard self.generation == current else { return false }
                self.captureDiagnostics.frames += Int(buffer.frameLength)
                self.lastAudioDeliveryUptime = deliveryUptime
                if hasNonZero {
                    self.captureHasNonZeroAudio = true
                    self.digitalSilenceBeganUptime = nil
                } else if self.digitalSilenceBeganUptime == nil {
                    self.digitalSilenceBeganUptime = deliveryUptime
                }
                return !self.stopRequested
            }
            guard active else { return }
            if policy.maximumSeconds != nil {
                let failure = self.lock.withLock { () -> CaptureFailure? in
                    guard self.generation == current, !self.stopRequested else { return nil }
                    let result = policy.failure(elapsed: ProcessInfo.processInfo.systemUptime - startedAt,
                                                storedSamples: self.samples.count, incomingSamples: 0)
                    if result != nil { self.stopRequested = true }
                    return result
                }
                if let failure {
                    self.reportCaptureFailure(failure, session: current, origin: origin)
                    return
                }
                guard self.lock.withLock({ self.generation == current && !self.stopRequested }) else { return }
            }
            if self.recognizes, !self.lock.withLock({ self.suppressLiveTap }) {
                let currentRequest = self.lock.withLock {
                    (self.generation == current && !self.stopRequested) ? self.request : nil
                }
                // After a headset profile switch the request keeps the format it opened with.
                if let requestConverter {
                    if let converted = Self.convert(buffer, with: requestConverter) { currentRequest?.append(converted) }
                } else {
                    currentRequest?.append(buffer)
                }
            }
            if let resampler = resampler {
                let converted = resampler.convert(buffer)
                let (admitted, failure) = self.lock.withLock { () -> (Bool, CaptureFailure?) in
                    guard self.generation == current, !self.stopRequested else { return (false, nil) }
                    let failure = policy.failure(elapsed: ProcessInfo.processInfo.systemUptime - startedAt,
                                                 storedSamples: self.samples.count, incomingSamples: converted.count)
                    if failure != nil { self.stopRequested = true } else { self.samples += converted }
                    return (failure == nil, failure)
                }
                if let failure {
                    self.reportCaptureFailure(failure, session: current, origin: origin)
                    return
                }
                guard admitted else { return }
                if !converted.isEmpty { self.onSamples?(converted) }
            }
            if buffer.frameLength > 0 {
                let live = self.lock.withLock { self.generation }
                let effect = STTBufferGate.effect(bufferSession: current, currentSession: live)
                if effect.applyLoudness {
                    self.noteLoudness(rms)
                }
                if effect.publishLevel {
                    self.onLevel?(Double(min(max((rms - 0.008) * 10.2, 0), 1)))
                }
            }
        }
    }

    /// Computes peak-channel RMS and whether any channel carried non-zero finite audio, so mics
    /// plugged into channel 2+ on multi-channel interfaces still drive the meter and VAD.
    /// Handles both non-interleaved and interleaved Float32/Int16/Int32 hardware formats safely.
    private static func measureBufferLevel(_ buffer: AVAudioPCMBuffer) -> (rms: Float, hasNonZero: Bool) {
        let frames = Int(buffer.frameLength)
        guard frames > 0 else { return (0, false) }
        let count = max(1, Int(buffer.format.channelCount))
        let interleaved = buffer.format.isInterleaved

        if let channels = buffer.floatChannelData {
            if interleaved {
                let ptr = channels[0]
                let total = frames * count
                var sum: Float = 0
                var anyNonZero = false
                for idx in 0..<total {
                    let s = ptr[idx]
                    if s.isFinite {
                        if abs(s) > STTAudioPreparation.minimumUsableAmplitude { anyNonZero = true }
                        sum += s * s
                    }
                }
                return (sqrt(sum / Float(total)), anyNonZero)
            }
            var bestRMS: Float = 0
            var anyNonZero = false
            for ch in 0..<count {
                let ptr = channels[ch]
                var sum: Float = 0
                for idx in 0..<frames {
                    let s = ptr[idx]
                    if s.isFinite {
                        if abs(s) > STTAudioPreparation.minimumUsableAmplitude { anyNonZero = true }
                        sum += s * s
                    }
                }
                let chRMS = sqrt(sum / Float(frames))
                if chRMS > bestRMS { bestRMS = chRMS }
            }
            return (bestRMS, anyNonZero)
        }

        if let channels = buffer.int16ChannelData {
            let scale: Float = 1.0 / 32768.0
            if interleaved {
                let ptr = channels[0]
                let total = frames * count
                var sum: Float = 0
                var anyNonZero = false
                for idx in 0..<total {
                    let s = Float(ptr[idx]) * scale
                    if abs(s) > STTAudioPreparation.minimumUsableAmplitude { anyNonZero = true }
                    sum += s * s
                }
                return (sqrt(sum / Float(total)), anyNonZero)
            }
            var bestRMS: Float = 0
            var anyNonZero = false
            for ch in 0..<count {
                let ptr = channels[ch]
                var sum: Float = 0
                for idx in 0..<frames {
                    let s = Float(ptr[idx]) * scale
                    if abs(s) > STTAudioPreparation.minimumUsableAmplitude { anyNonZero = true }
                    sum += s * s
                }
                let chRMS = sqrt(sum / Float(frames))
                if chRMS > bestRMS { bestRMS = chRMS }
            }
            return (bestRMS, anyNonZero)
        }

        if let channels = buffer.int32ChannelData {
            let scale: Float = 1.0 / Float(Int32.max)
            if interleaved {
                let ptr = channels[0]
                let total = frames * count
                var sum: Float = 0
                var anyNonZero = false
                for idx in 0..<total {
                    let s = Float(ptr[idx]) * scale
                    if abs(s) > STTAudioPreparation.minimumUsableAmplitude { anyNonZero = true }
                    sum += s * s
                }
                return (sqrt(sum / Float(total)), anyNonZero)
            }
            var bestRMS: Float = 0
            var anyNonZero = false
            for ch in 0..<count {
                let ptr = channels[ch]
                var sum: Float = 0
                for idx in 0..<frames {
                    let s = Float(ptr[idx]) * scale
                    if abs(s) > STTAudioPreparation.minimumUsableAmplitude { anyNonZero = true }
                    sum += s * s
                }
                let chRMS = sqrt(sum / Float(frames))
                if chRMS > bestRMS { bestRMS = chRMS }
            }
            return (bestRMS, anyNonZero)
        }

        // Unrecognized non-PCM layout: avoid triggering spurious digital-silence restarts.
        return (0, true)
    }

    /// The audio hardware changed under a running capture (a headset switching profile, a device
    /// leaving). Cancels the turn when the policy says so; otherwise rebuilds the input format,
    /// reinstalls the tap and restarts the engine, keeping the same recognition request.
    func handleConfigurationChange(engine: any CaptureEngine, session: Int, origin: UInt64,
                                   policy: CapturePolicy, startedAt: TimeInterval,
                                   makeConverter: @escaping (AVAudioFormat, AVAudioFormat) -> AVAudioConverter? =
                                       { AVAudioConverter(from: $0, to: $1) },
                                   scheduleRetry: @escaping (TimeInterval, @escaping () -> Void) -> Void =
                                       { delay, work in
                                           nonisolated(unsafe) let retry = work
                                           DispatchQueue.main.asyncAfter(deadline: .now() + delay) { retry() }
                                       }) {
        let (owns, changes) = lock.withLock { () -> (Bool, Int) in
            let owns = generation == session && !stopRequested
            if owns { captureDiagnostics.configChanges += 1 }
            return (owns, captureDiagnostics.configChanges)
        }
        let endTurn = { [self] in
            // A newer session owns the engine now: this one's late change must not cancel it.
            guard lock.withLock({ generation == session && !stopRequested }) else { return }
            let handler = onCaptureFailure
            cancel()
            handler?(session, origin, .configurationChanged)
        }
        // A link that keeps flapping must not restart the engine for ever.
        if owns, !policy.cancelOnConfigurationChange, CaptureRecovery.exceedsLimit(changes: changes) {
            VoiceLog.log("listen", "input recovery gave up after \(changes) configuration changes")
            endTurn()
            return
        }
        CaptureRecovery.handle(
            cancelsTurn: policy.cancelOnConfigurationChange, ownsSession: owns,
            cancelTurn: endTurn,
            reinstallTap: { [self] in
                // `stop()` runs off the main actor: re-check ownership before touching the engine.
                guard ownsCapture(session) else { return .turnOver }
                guard let format = engine.inputFormat(),
                      Self.validInputFormat(sampleRate: format.sampleRate, channels: format.channelCount) else {
                    // A stop that landed while the format was read is not a missing format.
                    return ownsCapture(session) ? .inputUnavailable : .turnOver
                }
                let original = lock.withLock { requestFormat }
                var converter: AVAudioConverter?
                if let original, original != format {
                    // Appending buffers in the wrong format to the request would corrupt it: end the turn instead.
                    guard let made = makeConverter(format, original) else { return .formatUnconvertible }
                    converter = made
                }
                let name = Self.inputDeviceName(uid: deviceUID)
                let next = lock.withLock { () -> AudioSamples.Resampler? in
                    captureDiagnostics.deviceName = name
                    captureDiagnostics.sampleRate = format.sampleRate
                    captureDiagnostics.channels = Int(format.channelCount)
                    if resampler != nil { resampler = AudioSamples.Resampler(from: format) }
                    return resampler
                }
                installTap(on: engine, format: format, session: session, origin: origin,
                           policy: policy, startedAt: startedAt, resampler: next, requestConverter: converter)
                // A stop that landed since the ownership check must not leave a tap on a closed engine.
                closeCaptureIfNotOwned(engine, session: session)
                return ownsCapture(session) ? nil : .turnOver
            },
            restartEngine: { [self] in
                guard ownsCapture(session) else { return }
                engine.prepare()
                try engine.start()
                // A stop that landed while the engine was starting must still close the mic.
                if !ownsCapture(session) {
                    engine.stop()
                    engine.removeInputTap()
                }
            },
            recoveryFailed: { [weak self] outcome in
                VoiceLog.log("listen", "input recovery failed (\(outcome))")
                if outcome.endsTurn { endTurn(); return }
                guard outcome.retries else { return }
                // No usable format yet and maybe no further notification: retry shortly (bounded by the limit).
                scheduleRetry(CaptureRecovery.retryDelay) {
                    guard let self, self.ownsCapture(session), !engine.isRunning else { return }
                    self.handleConfigurationChange(engine: engine, session: session, origin: origin,
                                                   policy: policy, startedAt: startedAt,
                                                   makeConverter: makeConverter, scheduleRetry: scheduleRetry)
                }
            })
    }

    /// Debug/E2E (`dictate-file`): open Apple on-device recognition on an empty request and feed
    /// audio only through `injectFile`, without starting the mic tap. The live tap was picking up
    /// room noise and mis-transcribing as Portuguese/English garbage while the injected WAV was
    /// ignored (QA7 regression 2026-11-03).
    @discardableResult
    func startInjectOnly(controllerGeneration: UInt64 = 0) throws -> Int {
        let activeRecognizer = lock.withLock { recognizer }
        guard recognizes, let activeRecognizer, activeRecognizer.isAvailable else { throw InputError.recognizerUnavailable }
        guard Self.canRecognize(onDeviceSupported: activeRecognizer.supportsOnDeviceRecognition,
                                serverAllowed: allowServerRecognition) else { throw InputError.onDeviceUnavailable }
        if !traceArmed { noteKeyDown(path: .murmurTap) }
        cancelWarmup()
        cancel()
        let freshEngine = AVAudioEngine()
        let request = makeRequest(recognizer: activeRecognizer)
        lock.lock()
        let abandoned = waiters
        waiters = []
        engine = AVCaptureEngine(freshEngine)
        self.request = request
        latest = ""
        latestSegments = []
        finalizedText = ""
        finished = false
        suppressLiveTap = true
        generation += 1
        armSTTFlushHoldingLock()
        recorder = SpeechRecorder.reduce(recorder, .started(session: generation)).0
        samples = []
        resampler = nil
        let current = generation
        lock.unlock()
        abandoned.forEach { $0.resume(returning: "") }
        beginRecognition(request: request, recognizer: activeRecognizer,
                         turn: RecognitionTurn(sessionID: current, origin: controllerGeneration))
        markTrace(.captureStart)
        markSTTCapture()
        return current
    }

    private func makeRequest(recognizer: SFSpeechRecognizer?) -> SFSpeechAudioBufferRecognitionRequest {
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.addsPunctuation = true
        request.contextualStrings = contextualStrings
        // Fails closed: `start` already refused a recognizer without on-device support unless
        // the user explicitly allowed server recognition.
        let onDevice = recognizer?.supportsOnDeviceRecognition == true
        request.requiresOnDeviceRecognition = Self.requiresOnDevice(onDeviceSupported: onDevice,
                                                                     serverAllowed: allowServerRecognition)
        return request
    }

    /// Recognition may start when this Mac can do it on-device, or the user chose servers.
    static func canRecognize(onDeviceSupported: Bool, serverAllowed: Bool) -> Bool {
        onDeviceSupported || serverAllowed
    }

    /// On-device is required unless the user explicitly chose server recognition.
    static func requiresOnDevice(onDeviceSupported: Bool, serverAllowed: Bool) -> Bool {
        onDeviceSupported || !serverAllowed
    }

    /// Runs one recognition task for `request`. On a final result, either ends the turn (the
    /// person released the key) or -- when they're still holding it and Apple just ended this
    /// utterance on its own -- folds the text into `finalizedText` and opens a fresh request/task
    /// so the rest of the hold still gets heard (see the stored properties' comment).
    ///
    /// Apple can invoke the handler before `recognitionTask` returns. Those events wait until the
    /// task is installed, so a synchronous final cannot replace the task this call then stores.
    /// A stop or a newer attempt cancels the task instead of installing it. Recovery runs only
    /// while Apple recognition is still the listener.
    @discardableResult
    private func beginRecognition(request: SFSpeechAudioBufferRecognitionRequest, recognizer: SFSpeechRecognizer, turn: RecognitionTurn) -> Bool {
        let attempt: Int? = lock.withLock {
            let next = recognitionAttempt + 1
            guard AppleASRRecovery.mayInstall(
                appleRecognition: recognizesFlag,
                ownedSession: turn.sessionID,
                activeSession: generation,
                stopping: recorder.isStopping,
                ownedAttempt: next,
                activeAttempt: next
            ) else { return nil }
            recognitionAttempt = next
            return next
        }
        guard let attempt else { return false }
        let gate = RecognitionCallbackGate()
        let newTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
            gate.deliver {
                self?.handleRecognition(result: result, error: error, recognizer: recognizer, turn: turn, attempt: attempt)
            }
        }
        let (installed, previous) = lock.withLock { () -> (Bool, SFSpeechRecognitionTask?) in
            let claim = AppleASRRecovery.mayInstall(
                appleRecognition: recognizesFlag,
                ownedSession: turn.sessionID,
                activeSession: generation,
                stopping: recorder.isStopping,
                ownedAttempt: attempt,
                activeAttempt: recognitionAttempt)
            guard claim else { return (false, nil) }
            let previous = task
            task = newTask
            if case .restarting(let session, _) = recorder, session == turn.sessionID {
                recorder = SpeechRecorder.reduce(recorder, .taskInstalled(session: turn.sessionID)).0
            }
            return (true, previous !== newTask ? previous : nil)
        }
        if installed {
            previous?.cancel()
            gate.open()
        } else {
            gate.close()
            newTask.cancel()
        }
        return installed
    }

    /// One Apple callback for `attempt`, after that task was installed. A stale attempt returns
    /// without opening another request; an already-installed attempt still delivers its final
    /// result or error while `.stopping` so `stop(waitForFinal: true)` can finish cleanly.
    private func handleRecognition(result: SFSpeechRecognitionResult?, error: Error?, recognizer: SFSpeechRecognizer, turn: RecognitionTurn, attempt: Int) {
        let live = lock.withLock {
            AppleASRRecovery.mayInstall(
                appleRecognition: recognizesFlag,
                ownedSession: turn.sessionID,
                activeSession: generation,
                stopping: false,
                ownedAttempt: attempt,
                activeAttempt: recognitionAttempt)
        }
        guard live else { return }
        // Every mutation below re-checks ownership inside its own critical section: a cancel
        // or restart can advance `generation` at any point after an earlier check passed.
        if let result {
            let text = result.bestTranscription.formattedString
            let segments = result.bestTranscription.segments.prefix(512).map { segment in
                TimedSegment(
                    substring: segment.substring,
                    timestamp: segment.timestamp,
                    duration: segment.duration
                )
            }
            let combined = lock.withLock { () -> String? in
                guard generation == turn.sessionID, recognitionAttempt == attempt else { return nil }
                let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                let joined: String
                if trimmed.isEmpty {
                    // Apple occasionally delivers a trailing empty isFinal right after endAudio();
                    // never erase already-heard words with an empty string.
                    if !finalizedText.isEmpty {
                        joined = finalizedText
                    } else if !latest.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        joined = latest
                    } else {
                        joined = ""
                    }
                } else {
                    joined = finalizedText.isEmpty ? text : finalizedText + " " + text
                    latest = joined
                    latestSegments = segments
                }
                recorder = SpeechRecorder.reduce(recorder, .resultArrived(session: turn.sessionID)).0
                return joined
            }
            guard let combined else { return }
            let changed = lock.withLock { () -> Bool in
                guard recognitionAttempt == attempt, combined != lastEmittedPartial else { return false }
                lastEmittedPartial = combined
                return true
            }
            if changed {
                if !combined.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    markTrace(.firstPartial)
                }
                turn.emit(combined, legacy: onPartial, identified: onIdentifiedPartial)
            }
            if result.isFinal {
                let nextRequest = makeRequest(recognizer: recognizer)
                let effects = lock.withLock { () -> [SpeechRecorder.Effect] in
                    guard generation == turn.sessionID, recognitionAttempt == attempt else { return [] }
                    let (next, effects) = SpeechRecorder.reduce(recorder, .utteranceEnded(session: turn.sessionID))
                    recorder = next
                    if effects.contains(.restart) {
                        finalizedText = combined.trimmingCharacters(in: .whitespaces)
                        request = nextRequest
                    }
                    return effects
                }
                if effects.contains(.finishTurn) {
                    let owner = lock.withLock { armedGeneration }
                    finish(ifSession: turn.sessionID, recognizerFinished: true, owner: owner)
                } else if effects.contains(.restart) {
                    reopenAppleRecognition(request: nextRequest, recognizer: recognizer, turn: turn, recognizerFinished: true)
                }
            }
        }
        // An error while the key is still held (for example "no speech" during a long
        // silence) must not end recognition for the rest of the hold: reopen a request,
        // keeping the text so far. After a few errors in a row with no result between
        // them, or once the person released, the turn ends instead of retrying forever.
        if error != nil, result?.isFinal != true {
            let nextRequest = makeRequest(recognizer: recognizer)
            let effects = lock.withLock { () -> [SpeechRecorder.Effect] in
                guard generation == turn.sessionID, recognitionAttempt == attempt else { return [] }
                let (next, effects) = SpeechRecorder.reduce(
                    recorder, .recognitionFailed(session: turn.sessionID, maxRestarts: Self.maxErrorRestarts))
                recorder = next
                if effects.contains(.restart) {
                    finalizedText = latest.trimmingCharacters(in: .whitespaces)
                    request = nextRequest
                }
                return effects
            }
            if effects.contains(.finishTurn) {
                let owner = lock.withLock { armedGeneration }
                finish(ifSession: turn.sessionID, recognizerFinished: false, owner: owner)
            } else if effects.contains(.restart) {
                reopenAppleRecognition(request: nextRequest, recognizer: recognizer, turn: turn, recognizerFinished: false)
            }
        }
    }

    /// Opens the next Apple request only while this session still wants Apple recognition.
    /// A local-model-only turn, a stop, or a newer session ends the turn instead.
    private func reopenAppleRecognition(request: SFSpeechAudioBufferRecognitionRequest, recognizer: SFSpeechRecognizer, turn: RecognitionTurn, recognizerFinished: Bool) {
        let reopen = lock.withLock {
            AppleASRRecovery.mayReopen(
                appleRecognition: recognizesFlag,
                ownedSession: turn.sessionID,
                activeSession: generation,
                stopping: recorder.isStopping)
        }
        if reopen, beginRecognition(request: request, recognizer: recognizer, turn: turn.restarted()) {
            return
        }
        let owner = lock.withLock { armedGeneration }
        finish(ifSession: turn.sessionID, recognizerFinished: recognizerFinished, owner: owner)
    }

    private static let maxErrorRestarts = 8

    /// Debug/E2E only (PLAN-QA7 P0 item J, "quiet hours": the Mac must make no sound 21:00-09:30
    /// BRT, Tony was woken by a prior round's audible mic/speaker checks). Swaps the live
    /// microphone for a WAV file's audio while a turn is already running (`start()` already
    /// called by a real hold-to-dictate key press), so the exact same request/recognizer/
    /// self-correct/auto-insert pipeline a live mic turn uses gets proven without playing
    /// anything through the speakers: the E2E harness renders the phrase silently with `say -o`
    /// and feeds the resulting file in here. Paces delivery to roughly real time, matching the
    /// live tap's own buffer size, so the recognizer's end-of-utterance timing behaves the same
    /// as a real hold; suppresses the live (silent-room) tap for the duration so the two audio
    /// sources never interleave on the same request.
    /// Returns true only when the whole file was fed and this inject still owned the session at
    /// the tail; false means it was cancelled or replaced and must not be treated as completion.
    @discardableResult
    func injectFile(url: URL, expectedSession: Int? = nil) async throws -> Bool {
        let owner = expectedSession ?? lock.withLock { generation }
        let file = try AVAudioFile(forReading: url)
        VoiceLog.log("inject", "file \(url.lastPathComponent) frames \(file.length) fileFormat \(file.processingFormat)")
        guard file.length > 0, let source = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)) else {
            throw InputError.recognizerUnavailable
        }
        try file.read(into: source)
        // E2E WAV is LEI16@16000 mono; convert once and append. Do not read `engine.inputNode`
        // format when the engine is not running (it was 2ch 44100 and garbled recognition).
        guard let targetFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false) else {
            throw InputError.recognizerUnavailable
        }
        guard let converter = AVAudioConverter(from: file.processingFormat, to: targetFormat) else {
            throw InputError.recognizerUnavailable
        }
        let ratio = targetFormat.sampleRate / file.processingFormat.sampleRate
        let capacity = AVAudioFrameCount(Double(source.frameLength) * ratio) + 64
        guard let converted = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: capacity) else { throw InputError.recognizerUnavailable }
        let conversionInput = PCMConversionInput(buffer: source, final: true)
        var convertError: NSError?
        converter.convert(to: converted, error: &convertError) { _, status in
            conversionInput.take(status: status)
        }
        VoiceLog.log("inject", "convert error \(String(describing: convertError)) convertedFrames \(converted.frameLength)")
        guard convertError == nil, converted.frameLength > 0 else { throw InputError.recognizerUnavailable }

        lock.withLock { Self.acquireLiveTapSuppression(owner: owner, current: generation, suppress: &suppressLiveTap) }
        // Only the session that set the flag clears it; a newer inject-only session owns its own.
        defer { lock.withLock { Self.releaseLiveTapSuppression(owner: owner, current: generation, suppress: &suppressLiveTap) } }

        let chunkSize: AVAudioFrameCount = 1024
        var offset: AVAudioFrameCount = 0
        let total = converted.frameLength
        let channels = Int(targetFormat.channelCount)
        var chunksSent = 0
        while offset < total {
            // Cancelled or replaced meanwhile: don't feed this file into a newer session's request.
            guard lock.withLock({ generation }) == owner else { return false }
            let length = min(chunkSize, total - offset)
            guard let chunk = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: length) else { break }
            chunk.frameLength = length
            for channel in 0..<channels {
                guard let src = converted.floatChannelData?[channel], let dst = chunk.floatChannelData?[channel] else { continue }
                dst.update(from: src + Int(offset), count: Int(length))
            }
            let currentRequest = lock.withLock { request }
            currentRequest?.append(chunk)
            if let samples = chunk.floatChannelData?[0], length > 0 {
                var sum: Float = 0
                for index in 0..<Int(length) { sum += samples[index] * samples[index] }
                let live = lock.withLock { generation }
                if STTBufferGate.loudnessApplies(bufferSession: owner, currentSession: live) {
                    noteLoudness((sum / Float(length)).squareRoot())
                }
            }
            chunksSent += 1
            offset += length
            let seconds = Double(length) / targetFormat.sampleRate
            try? await Task.sleep(nanoseconds: UInt64(max(seconds, 0) * 1_000_000_000))
        }
        VoiceLog.log("inject", "done, sent \(chunksSent) chunks (\(total) frames)")
        // The last chunk's sleep is an await: re-check the owner in the same critical section
        // that ends the audio, so a replaced session's request is never ended from here.
        return lock.withLock {
            Self.applyInjectTail(owner: owner, current: generation, stopRequested: &stopRequested,
                                 endAudio: { request?.endAudio() })
        }
    }

    /// The inject tail: ends audio and marks the stop only for the session that owns it.
    static func applyInjectTail(owner: Int, current: Int, stopRequested: inout Bool,
                                endAudio: () -> Void) -> Bool {
        guard current == owner else { return false }
        stopRequested = true
        endAudio()
        return true
    }

    /// A new live-mic session starts with the tap un-suppressed, whatever an earlier inject left.
    static func resetLiveTapSuppression(suppress: inout Bool) {
        suppress = false
    }

    /// Sets the live-tap suppression only when `owner` is still the current session.
    static func acquireLiveTapSuppression(owner: Int, current: Int, suppress: inout Bool) {
        if current == owner { suppress = true }
    }

    /// The stop timeout may only finish the session whose `stop()` armed it.
    static func shouldFinishAfterStopTimeout(session: Int, current: Int) -> Bool {
        session == current
    }

    /// Clears the live-tap suppression only when `owner` is still the current session.
    static func releaseLiveTapSuppression(owner: Int, current: Int, suppress: inout Bool) {
        if current == owner { suppress = false }
    }

    /// The input device, format, frames and configuration changes of the current or last turn.
    var diagnostics: CaptureDiagnostics { lock.withLock { captureDiagnostics } }

    /// Name of the microphone a turn uses: the chosen one, else the system input.
    private static func inputDeviceName(uid: String?) -> String {
        let devices = Microphones.cache.devices()
        return (uid.flatMap { uid in devices.first { $0.uid == uid } } ?? devices.first { $0.isDefault })?.name ?? "unknown input"
    }

    /// The audio heard since `start()`, as 16 kHz mono samples (when `recordsSamples`).
    func takeSamples() -> [Float] {
        lock.withLock {
            defer { samples = [] }
            return samples
        }
    }

    /// Samples for `session` only. A newer turn keeps its buffer: the caller that lost the race gets nothing.
    func takeSamples(owning session: Int) -> [Float] {
        lock.withLock {
            guard generation == session else { return [] }
            defer { samples = [] }
            return samples
        }
    }

    /// Test seam: plants samples the way the tap would, so a late stop can be shown not to drain them.
    func replaceSamplesForTesting(_ values: [Float]) {
        lock.withLock { samples = values }
    }

    /// One stop that still owns the capture it took. A newer session is not a member.
    private struct StopClaim {
        var session: Int
        var sttGeneration: Int
        var capture: Capture
        var owner: Int
        var request: SFSpeechAudioBufferRecognitionRequest?
        var immediate: Bool
    }

    private enum StopDrainDecision {
        case stale
        case alreadyDraining
        case drain(Int)
        case proceed
    }

    /// Stops listening and returns the transcript.
    /// The wait after `endAudio` is `STTSessionPolicy.production.endpointToFinalMs`.
    /// A recognizer that never sends `isFinal` is cancelled then, and the latest partial is returned.
    /// Without Apple recognition it returns at once with an empty transcript.
    /// `waitForFinal: false` returns Apple's latest partial words at once (a local model makes the
    /// final text, so release must not wait for Apple's second pass).
    /// `ownedSession` is the session the caller started. When a newer start has already taken the
    /// microphone, this stop returns without closing that capture or flushing its latency line.
    /// Nil still stops whatever session is current, for a caller that has not been replaced.
    func stop(ownedSession: Int? = nil, waitForFinal: Bool = true) async -> String {
        // Brief tail drain (80 ms) for real hardware capture so the final syllable still in
        // CoreAudio's ring buffer lands before teardown. Fake engines and test-hooked races skip it.
        let drainDecision: StopDrainDecision = lock.withLock {
            if let ownedSession, !VoicePathSeam.mayStopCapture(ownedSession: ownedSession, activeSession: generation) {
                return .stale
            }
            if drainingStopSession == generation {
                return .alreadyDraining
            }
            guard !stopRequested, beforeStopAudioForTesting == nil,
                  engine is AVCaptureEngine, engine.isRunning else { return .proceed }
            drainingStopSession = generation
            return .drain(generation)
        }
        switch drainDecision {
        case .stale, .alreadyDraining:
            return ""
        case .drain(let drainSession):
            try? await Task.sleep(for: .milliseconds(80))
            let stillValid = lock.withLock { () -> Bool in
                if drainingStopSession == drainSession { drainingStopSession = nil }
                return generation == drainSession && !stopRequested
            }
            guard stillValid else { return "" }
        case .proceed:
            break
        }
        let claim: StopClaim? = lock.withLock {
            if let ownedSession, !VoicePathSeam.mayStopCapture(ownedSession: ownedSession, activeSession: generation) {
                return nil
            }
            let stt = sttGeneration
            let immediate = preferImmediateStopFlag
            preferImmediateStopFlag = false
            stopRequested = true
            let currentRequest = request
            request = nil
            return StopClaim(session: generation, sttGeneration: stt, capture: takeCapture(),
                             owner: armedGeneration, request: currentRequest, immediate: immediate)
        }
        guard let claim else { return "" }
        let effectiveWaitForFinal = waitForFinal && !claim.immediate
        defer { flushSTTLines(cancelled: false, externalTranscriber: !effectiveWaitForFinal, owning: claim.sttGeneration) }
        let session = claim.session
        let capture = claim.capture
        let owner = claim.owner
        beforeStopAudioForTesting?()
        markTrace(.endpointFired, owner: owner)
        release(capture)
        // Flush any remaining FIR resampler tail samples once the tap is removed.
        let activeResampler = lock.withLock { generation == session ? resampler : nil }
        if let tail = activeResampler?.flush(), !tail.isEmpty {
            let forward = lock.withLock { () -> (@Sendable ([Float]) -> Void)? in
                guard generation == session else { return nil }
                samples += tail
                return samplesHandler
            }
            forward?(tail)
        }
        // A newer start already owns the microphone. End only the request this stop captured.
        guard lock.withLock({ generation == session }) else {
            claim.request?.endAudio()
            return ""
        }
        guard recognizes else {
            noteFinal(recognizerFinished: false, owner: owner)
            return ""
        }
        claim.request?.endAudio()
        let (alreadyDone, text, stillOwned) = lock.withLock { () -> (Bool, String, Bool) in
            guard generation == session else { return (true, "", false) }
            return (finished, latest, true)
        }
        guard stillOwned else { return "" }
        if alreadyDone || !effectiveWaitForFinal {
            if !alreadyDone {
                let running = lock.withLock { () -> SFSpeechRecognitionTask? in
                    guard generation == session else { return nil }
                    defer { task = nil }
                    return task
                }
                running?.cancel()
                if lock.withLock({ generation == session }) {
                    noteFinal(recognizerFinished: false, owner: owner)
                }
            }
            return text
        }

        return await withCheckedContinuation { continuation in
            let doneText: String? = lock.withLock {
                guard generation == session else { return "" }
                if finished { return latest }
                waiters.append(continuation)
                return nil
            }
            if let doneText {
                continuation.resume(returning: doneText)
                return
            }
            let wait = Double(STTSessionPolicy.production.endpointToFinalMs) / 1000
            DispatchQueue.global().asyncAfter(deadline: .now() + wait) { [weak self] in
                guard let self else { return }
                self.finish(ifSession: session, recognizerFinished: false, owner: owner)
            }
        }
    }

    func cancel() { cancelTurn(ifSession: nil) }

    /// Tears down any leftover engine or recognition task before `start()` creates a fresh one,
    /// without calling `delivery.cancel()` on the fresh generation that `noteKeyDown()` just armed.
    private func resetCaptureForNewStart() {
        let (oldTask, capture) = lock.withLock { () -> (SFSpeechRecognitionTask?, Capture) in
            stopRequested = true
            drainingStopSession = nil
            preferImmediateStopFlag = false
            latestSegments = []
            request = nil
            defer { task = nil }
            return (task, takeCapture())
        }
        beforeStopAudioForTesting?()
        release(capture)
        oldTask?.cancel()
        finish()
        flushSTTLines(cancelled: true)
    }

    /// Cancels the current turn, or only session `only` when given: a newer turn is left alone.
    /// Returns whether a turn was cancelled.
    @discardableResult
    private func cancelTurn(ifSession only: Int?) -> Bool {
        let taken = lock.withLock { () -> (SFSpeechRecognitionTask?, Capture)? in
            let owner = only ?? generation
            if generation != owner { return nil }
            stopRequested = true
            if drainingStopSession == owner { drainingStopSession = nil }
            preferImmediateStopFlag = false
            latestSegments = []
            request = nil
            samples = DictateCaptureRelease.keptSamples(owner: owner, current: generation, samples: samples)
            delivery.cancel()
            traceCancelled = delivery.traceCancelled
            defer { task = nil }
            return (task, takeCapture())
        }
        guard let (oldTask, capture) = taken else { return false }
        beforeStopAudioForTesting?()
        release(capture)
        oldTask?.cancel()
        finish()
        flushSTTLines(cancelled: true)
        return true
    }

    /// Test seam: opens a session the way `start` does, without touching audio hardware.
    /// Test seams: run between a stop's or cancel's first lock and its engine teardown, to land a newer `start` in that gap.
    var beforeStopAudioForTesting: (() -> Void)?
    /// Test seam: runs after `start` registered its observer and before it stores it, to land a stop in that window.
    var beforeObserverStoreForTesting: (() -> Void)?
    var hasConfigurationObserverForTesting: Bool { lock.withLock { configurationObserver != nil } }

    func beginSessionForTesting(requestFormat format: AVAudioFormat?, engine fake: (any CaptureEngine)? = nil) -> Int {
        let observer = fake == nil ? nil
            : NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: nil, queue: nil) { _ in }
        let (session, abandoned) = lock.withLock { () -> (Int, [CheckedContinuation<String, Never>]) in
            let pending = waiters
            waiters = []
            if let fake { engine = fake; configurationObserver = observer }
            generation += 1
            recorder = SpeechRecorder.reduce(recorder, .started(session: generation)).0
            requestFormat = format
            return (generation, pending)
        }
        abandoned.forEach { $0.resume(returning: "") }
        return session
    }

    /// After `engine.start()` returns, a stop or a newer turn may have landed during the start.
    /// It closes the mic again: a stopped turn must never leave capture running.
    func closeCaptureIfNotOwned(_ engine: any CaptureEngine, session: Int) {
        let (owned, observer, watchdog) = lock.withLock { () -> (Bool, (any NSObjectProtocol)?, Task<Void, Never>?) in
            if generation == session && !stopRequested { return (true, nil, nil) }
            // The observer slot is this turn's only while its generation is still current.
            guard generation == session else { return (false, nil, nil) }
            defer {
                configurationObserver = nil
                stallWatchdogTask = nil
            }
            return (false, configurationObserver, stallWatchdogTask)
        }
        guard !owned else { return }
        watchdog?.cancel()
        if let observer { NotificationCenter.default.removeObserver(observer) }
        if engine.isRunning { engine.stop() }
        engine.removeInputTap()
    }

    private func ownsCapture(_ session: Int) -> Bool {
        lock.withLock { generation == session && !stopRequested }
    }

    /// One tap buffer converted to the recognition request's original format.
    static func convert(_ buffer: AVAudioPCMBuffer, with converter: AVAudioConverter) -> AVAudioPCMBuffer? {
        let ratio = converter.outputFormat.sampleRate / converter.inputFormat.sampleRate
        let capacity = AVAudioFrameCount((Double(buffer.frameLength) * ratio).rounded(.up)) + 32
        guard let output = AVAudioPCMBuffer(pcmFormat: converter.outputFormat, frameCapacity: capacity) else { return nil }
        final class OneShotFlag: @unchecked Sendable { var fed = false }
        let flag = OneShotFlag()
        nonisolated(unsafe) let inputBuffer = buffer
        var error: NSError?
        let status = converter.convert(to: output, error: &error) { _, inputStatus in
            if flag.fed { inputStatus.pointee = .noDataNow; return nil }
            flag.fed = true
            inputStatus.pointee = .haveData
            return inputBuffer
        }
        return status == .error || output.frameLength == 0 ? nil : output
    }

    /// The engine, configuration observer and stall watchdog of the turn being stopped.
    private typealias Capture = (engine: any CaptureEngine, observer: (any NSObjectProtocol)?, watchdog: Task<Void, Never>?)

    /// Takes the current turn's engine, observer and watchdog. Holds `lock` at the call site, in the same critical section as
    /// the stop request, so a `start` that swaps in the next engine afterwards is never torn down by this stop.
    private func takeCapture() -> Capture {
        defer {
            configurationObserver = nil
            stallWatchdogTask = nil
        }
        return (engine, configurationObserver, stallWatchdogTask)
    }

    private func release(_ capture: Capture) {
        capture.watchdog?.cancel()
        if let observer = capture.observer { NotificationCenter.default.removeObserver(observer) }
        if capture.engine.isRunning { capture.engine.stop() }
        capture.engine.removeInputTap()
    }

    private func reportCaptureFailure(_ failure: CaptureFailure, session: Int, origin: UInt64) {
        onCaptureFailure?(session, origin, failure)
        DispatchQueue.main.async { [weak self] in
            guard let self, self.lock.withLock({ self.generation == session }) else { return }
            self.cancel()
        }
    }

    /// Marks the stop-timeout finish only if `session` is still current. The ownership check and
    /// the finished/waiter transition are one step, so a replacement session cannot slip between.
    static func finishWaitersIfOwned<W>(session: Int, current: Int, finished: inout Bool,
                                        waiters: inout [W]) -> [W]? {
        guard shouldFinishAfterStopTimeout(session: session, current: current) else { return nil }
        finished = true
        let pending = waiters
        waiters = []
        return pending
    }

    /// Key down for one path. Capture, VAD, recognition and delivery are marked from here.
    /// The returned generation is the only one allowed to deliver this utterance.
    @discardableResult
    func noteKeyDown(path: STTPath) -> Int {
        let now = ProcessInfo.processInfo.systemUptime
        let generation: Int
        lock.lock()
        keyDownUptime = now
        traceArmed = true
        armedGeneration = delivery.begin()
        generation = armedGeneration
        traceCancelled = delivery.traceCancelled
        heardSpeech = false
        silenceMarked = false
        lastEmittedPartial = ""
        turnFailure = .none
        trace = STTLatencyTrace(path: path)
        trace.mark(.keyDown, atMs: 0)
        if modelGate.ready { trace.mark(.modelReady, atMs: 0) }
        lock.unlock()
        STTSignpost.event("key_down")
        return generation
    }

    /// The controller has the transcript. A generation from an older press does not write this one.
    func noteDelivered(generation: Int) {
        let ms = elapsedMs()
        let snapshot: (STTPath, STTFailure, String)? = lock.withLock {
            guard delivery.allowed(owner: generation) else { return nil }
            if trace.marks[.finalTranscript] == nil {
                trace.mark(.finalTranscript, atMs: ms)
                turnFailure = heardSpeech ? .emptyText : .noText
            }
            guard trace.marks[.deliveredToUI] == nil else { return nil }
            trace.mark(.deliveredToUI, atMs: ms)
            return (trace.path, turnFailure, trace.grouped(failure: turnFailure))
        }
        guard let (path, failure, report) = snapshot else { return }
        let rate = STTFailureLog.shared.record(path: path, failure: failure)
        VoiceLog.log("stt-latency", report.replacingOccurrences(of: "\n", with: " | "))
        VoiceLog.log("stt-failure", rate)
        STTSignpost.event("delivered_to_ui")
    }

    private func elapsedMs() -> Int {
        let now = ProcessInfo.processInfo.systemUptime
        let start = lock.withLock { keyDownUptime } ?? now
        return max(0, Int(((now - start) * 1000).rounded()))
    }

    private func markTrace(_ stage: STTLatencyTrace.Stage, owner: Int? = nil) {
        let ms = elapsedMs()
        let fresh = lock.withLock { () -> Bool in
            if let owner, owner != armedGeneration { return false }
            let fresh = trace.marks[stage] == nil
            trace.mark(stage, atMs: ms)
            return fresh
        }
        guard fresh else { return }
        switch stage {
        case .captureStart: STTSignpost.event("capture_start")
        case .speechStart: STTSignpost.event("speech_start")
        case .silenceDetected: STTSignpost.event("silence_detected")
        case .endpointFired: STTSignpost.event("endpoint_fired")
        case .modelReady: STTSignpost.event("model_ready")
        case .firstPartial: STTSignpost.event("first_partial")
        case .finalTranscript: STTSignpost.event("final_transcript")
        case .deliveredToUI: STTSignpost.event("delivered_to_ui")
        case .keyDown: STTSignpost.event("key_down")
        }
    }

    private func noteLoudness(_ rms: Float) {
        let ms = elapsedMs()
        let stage: STTLatencyTrace.Stage? = lock.withLock {
            if rms >= 0.008 {
                heardSpeech = true
                if silenceMarked {
                    silenceMarked = false
                    trace.reviseSilence(speechResumed: true, endpointAlreadyFired: trace.marks[.endpointFired] != nil)
                }
                let fresh = trace.marks[.speechStart] == nil
                trace.mark(.speechStart, atMs: ms)
                return fresh ? .speechStart : nil
            }
            guard heardSpeech, !silenceMarked else { return nil }
            silenceMarked = true
            trace.mark(.silenceDetected, atMs: ms)
            return .silenceDetected
        }
        if stage == .speechStart { STTSignpost.event("speech_start") }
        if stage == .silenceDetected { STTSignpost.event("silence_detected") }
    }

    private func noteFinal(recognizerFinished: Bool, owner: Int) {
        let ms = elapsedMs()
        lock.lock()
        guard owner == armedGeneration else { lock.unlock(); return }
        trace.mark(.finalTranscript, atMs: ms)
        let text = latest.trimmingCharacters(in: .whitespacesAndNewlines)
        turnFailure = STTOutcome.failure(hadSpeech: heardSpeech, hasText: !text.isEmpty,
                                         recognizerFinished: recognizerFinished)
        lock.unlock()
        STTSignpost.event("final_transcript")
    }

    private func cancelRecognitionTask() {
        let running = lock.withLock { () -> SFSpeechRecognitionTask? in
            guard STTSessionPolicy.production.cancelsTaskWhenAudioEnds else { return nil }
            defer { task = nil }
            return task
        }
        running?.cancel()
    }

    /// Loads the on-device model once, on silence, so the first real utterance does not pay for it.
    /// Nothing here asks for permission and nothing is sent off the Mac.
    private func warmOnDeviceRecognizer() {
        guard SFSpeechRecognizer.authorizationStatus() == .authorized else { return }
        guard let recognizer, recognizer.supportsOnDeviceRecognition else { return }
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = false
        if let buffer = Self.silenceBuffer() {
            request.append(buffer)
        }
        request.endAudio()
        let task = recognizer.recognitionTask(with: request) { _, _ in }
        lock.withLock { warmupTask = task }
    }

    private func cancelWarmup() {
        let running = lock.withLock { () -> SFSpeechRecognitionTask? in
            defer { warmupTask = nil }
            return warmupTask
        }
        running?.cancel()
    }

    private static func silenceBuffer() -> AVAudioPCMBuffer? {
        guard let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1_600) else { return nil }
        buffer.frameLength = 1_600
        return buffer
    }

    /// Arms one flush generation. Holds `lock`. A later cancel still writes the lines.
    private func armSTTFlushHoldingLock() {
        sttGeneration += 1
        sttFlushed = false
        sttArmedUptime = ProcessInfo.processInfo.systemUptime
        sttCaptureStart = "-"
    }

    private func markSTTCapture() {
        lock.withLock {
            guard sttGeneration > 0, !sttFlushed, sttCaptureStart == "-" else { return }
            sttCaptureStart = String(sttElapsedHoldingLock())
        }
    }

    /// Writes `stt-latency` and `stt-failure` into voice.log before returning.
    /// One generation writes once. Generation zero writes nothing.
    /// `owner` limits the write to the generation a stop claimed, so a newer turn is left alone.
    private func flushSTTLines(cancelled: Bool, externalTranscriber: Bool = false, owning owner: Int? = nil) {
        let lines: [STTVoiceLogLine]? = lock.withLock {
            if let owner {
                guard VoicePathSeam.mayFlushSTT(ownedGeneration: owner, activeGeneration: sttGeneration, alreadyFlushed: sttFlushed) else { return nil }
            } else {
                guard sttGeneration > 0, !sttFlushed else { return nil }
            }
            sttFlushed = true
            let transcript = latest.trimmingCharacters(in: .whitespacesAndNewlines)
            let textLanded = !recognizesFlag || externalTranscriber || !transcript.isEmpty
            let failure = STTFlushLines.failureWord(cancelled: cancelled, textLanded: textLanded)
            sttAttempts += 1
            if failure != "none" { sttFailed += 1 }
            return STTFlushLines.details(
                generation: sttGeneration, cancelled: cancelled, path: sttPathName,
                captureStart: sttCaptureStart, deliveredToUI: String(sttElapsedHoldingLock()),
                failure: failure, attempts: sttAttempts, failedTurns: sttFailed)
        }
        guard let lines else { return }
        for line in lines {
            VoiceLog.flush(line.stage, line.detail)
        }
    }

    private func sttElapsedHoldingLock() -> Int {
        let now = ProcessInfo.processInfo.systemUptime
        let start = sttArmedUptime ?? now
        return max(0, Int(((now - start) * 1000).rounded()))
    }

    private func finish(ifSession session: Int, recognizerFinished: Bool, owner: Int) {
        lock.lock()
        let pending = Self.finishWaitersIfOwned(session: session, current: generation,
                                                finished: &finished, waiters: &waiters)
        let text = latest
        let running: SFSpeechRecognitionTask? = pending == nil ? nil : task
        if pending != nil, STTSessionPolicy.production.cancelsTaskWhenAudioEnds { task = nil }
        lock.unlock()
        if STTSessionPolicy.production.cancelsTaskWhenAudioEnds { running?.cancel() }
        if pending != nil { noteFinal(recognizerFinished: recognizerFinished, owner: owner) }
        pending?.forEach { $0.resume(returning: text) }
    }

    private func finish() {
        lock.lock()
        finished = true
        let pending = waiters
        waiters = []
        let text = latest
        lock.unlock()
        pending.forEach { $0.resume(returning: text) }
    }
}

/// Holds Apple recognition callbacks that arrive before the task is installed, and drops them
/// when the task loses the race. Apple may call the handler before `recognitionTask` returns.
private final class RecognitionCallbackGate: @unchecked Sendable {
    private let lock = NSLock()
    private var opened = false
    private var closed = false
    private var pending: [() -> Void] = []

    func deliver(_ work: @escaping () -> Void) {
        let run: (() -> Void)? = lock.withLock {
            if closed { return nil }
            if opened { return work }
            pending.append(work)
            return nil
        }
        run?()
    }

    func open() {
        let queued: [() -> Void] = lock.withLock {
            if closed { return [] }
            opened = true
            let queued = pending
            pending.removeAll()
            return queued
        }
        queued.forEach { $0() }
    }

    func close() {
        lock.withLock {
            closed = true
            pending.removeAll()
        }
    }
}

/// The few engine calls a capture turn makes, so the stop-race and retry path can be tested without audio hardware.
protocol CaptureEngine: AnyObject {
    var isRunning: Bool { get }
    /// The input's current format, or nil when it has none.
    func inputFormat() -> AVAudioFormat?
    func installInputTap(format: AVAudioFormat, block: @escaping AVAudioNodeTapBlock)
    func removeInputTap()
    func prepare()
    func start() throws
    func stop()
    /// The object the system posts configuration changes for. Nil for a fake that never posts them.
    var notificationObject: AnyObject? { get }
}

extension CaptureEngine {
    var notificationObject: AnyObject? { nil }
}

/// Transfers a capture engine handle into observers and the per-session stall watchdog safely.
private struct CaptureEngineBox: @unchecked Sendable {
    let engine: any CaptureEngine
}

/// The real engine, guarded against Objective-C NSExceptions raised by AVFAudio on route/format shifts.
final class AVCaptureEngine: CaptureEngine {
    private let engine: AVAudioEngine
    private let lock = NSLock()
    private var tapException: String?
    var avEngine: AVAudioEngine { engine }
    var notificationObject: AnyObject? { engine }
    init(_ engine: AVAudioEngine) { self.engine = engine }
    var isRunning: Bool { engine.isRunning }

    func inputFormat() -> AVAudioFormat? {
        var format: AVAudioFormat?
        let exception = ZeusCatchObjCException {
            format = self.engine.inputNode.outputFormat(forBus: 0)
        }
        if let exception {
            VoiceLog.log("audio", "inputFormat raised ObjC exception: \(exception)")
            return nil
        }
        return format
    }

    func installInputTap(format: AVAudioFormat, block: @escaping AVAudioNodeTapBlock) {
        lock.withLock { tapException = nil }
        let firstError = ZeusCatchObjCException {
            self.engine.inputNode.installTap(onBus: 0, bufferSize: 1024, format: format, block: block)
        }
        guard let firstError else { return }
        VoiceLog.log("audio", "installTap raised ObjC exception (\(firstError)); retrying with live hardware format")
        // A Bluetooth profile switch can change hardware format between inputFormat() and installTap().
        // Retry once with nil format so AVAudioEngine binds the live bus format directly.
        let retryError = ZeusCatchObjCException {
            self.engine.inputNode.removeTap(onBus: 0)
            self.engine.inputNode.installTap(onBus: 0, bufferSize: 1024, format: nil, block: block)
        }
        if let retryError {
            VoiceLog.log("audio", "installTap retry raised ObjC exception: \(retryError)")
            lock.withLock { tapException = retryError }
        }
    }

    func removeInputTap() {
        _ = ZeusCatchObjCException {
            self.engine.inputNode.removeTap(onBus: 0)
        }
    }

    func prepare() {
        if let exception = ZeusCatchObjCException({ self.engine.prepare() }) {
            VoiceLog.log("audio", "AVAudioEngine.prepare raised ObjC exception: \(exception)")
        }
    }

    func start() throws {
        if let failure = lock.withLock({ tapException }) {
            VoiceLog.log("audio", "refusing to start capture after tap failure: \(failure)")
            throw SpeechInput.InputError.inputUnavailable
        }
        var swiftError: Error?
        let exception = ZeusCatchObjCException {
            do {
                try self.engine.start()
            } catch {
                swiftError = error
            }
        }
        if let swiftError { throw swiftError }
        if let exception {
            VoiceLog.log("audio", "AVAudioEngine.start raised ObjC exception: \(exception)")
            throw SpeechInput.InputError.inputUnavailable
        }
    }

    func stop() {
        _ = ZeusCatchObjCException {
            self.engine.stop()
        }
    }
}
