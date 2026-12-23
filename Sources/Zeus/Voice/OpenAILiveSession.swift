import AVFoundation
import CoreGraphics
import Foundation
import Observation
import ZeusCore

/// Resolves an OpenAI API key from either the Voice or Assistant Keychain slots
/// while tracking its source so an Assistant OpenAI key is never sent to a custom TTS `baseURL`.
enum OpenAILiveKey {
    struct Resolved: Sendable {
        let key: String
        let fromVoiceSlot: Bool
    }

    static func resolved() -> Resolved? {
        if let value = Keychain.get("openai-tts.api-key")?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty {
            return Resolved(key: value, fromVoiceSlot: true)
        }
        if let value = Keychain.get("assistant.key.openAI")?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty {
            return Resolved(key: value, fromVoiceSlot: false)
        }
        if let value = Keychain.get("cloud.key.openai")?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty {
            return Resolved(key: value, fromVoiceSlot: false)
        }
        return nil
    }

    static var isSaved: Bool { resolved() != nil }
}

/// Opt-in real-time bidirectional WebSocket client for OpenAI's GA Realtime API
/// (`wss://api.openai.com/v1/realtime`).
///
/// Never connects at launch or opens a microphone by itself. Callers explicitly invoke `connect(...)`,
/// stream 16 kHz Float mic samples (resampled cleanly to 24 kHz PCM16), receive 24 kHz PCM16 audio
/// or text deltas + transcripts + barge-in interruptions, and tear down with `disconnect()`.
final class OpenAILiveSession: @unchecked Sendable {
    struct Callbacks: Sendable {
        var onEvent: @Sendable (LiveVoiceServerEvent) -> Void = { _ in }
        var onClose: @Sendable () -> Void = {}
    }

    private let lock = NSLock()
    private let sendQueue = DispatchQueue(label: "app.zeus.openai-live.send", qos: .userInitiated)
    private var session: URLSession?
    private var socket: URLSessionWebSocketTask?
    private var callbacks = Callbacks()
    private var closed = true
    private var generation: UInt64 = 0
    private var resampler = PCM24kResampler()

    /// Whether a screen image may leave on this connection, asked at the moment of each send so a change of the setting
    /// mid-session counts at once. Zeus Live with "Live stream" off answers false.
    var screenAllowed: @Sendable () -> Bool {
        get { lock.withLock { screenAllowedStorage } }
        set { lock.withLock { screenAllowedStorage = newValue } }
    }
    private var screenAllowedStorage: @Sendable () -> Bool = { true }

    /// Sees every payload at the one send function, after the screen gate and before the socket. Nil in production.
    var wireObserver: (@Sendable (String) -> Void)? {
        get { lock.withLock { wireObserverStorage } }
        set { lock.withLock { wireObserverStorage = newValue } }
    }
    private var wireObserverStorage: (@Sendable (String) -> Void)?

    /// Test-only: replaces the network connect (after the usual disconnect), so a test can start a controller with no socket.
    /// Nothing in production sets it.
    var connectHook: (@Sendable () -> Bool)? {
        get { lock.withLock { connectHookStorage } }
        set { lock.withLock { connectHookStorage = newValue } }
    }
    private var connectHookStorage: (@Sendable () -> Bool)?

    deinit {
        disconnect()
    }

    var isConnected: Bool {
        lock.withLock { !closed && socket != nil }
    }

    func connect(
        apiKey: String,
        model: OpenAILiveProtocol.Model = .realtime21,
        voice: String = OpenAILiveProtocol.defaultVoice,
        outputMode: OpenAILiveProtocol.OutputMode = .nativeAudio,
        turnDetection: OpenAILiveProtocol.TurnDetection = .semanticVAD,
        instructions: String? = nil,
        tools: [[String: Any]]? = nil,
        reasoningEffort: String? = nil,
        silenceDurationMs: Int? = nil,
        baseURL: String? = nil,
        callbacks: Callbacks
    ) -> Bool {
        disconnect()
        if let hook = connectHook { return hook() }
        let cleanKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanKey.isEmpty else {
            callbacks.onEvent(.error("OpenAI API key is missing."))
            return false
        }
        guard let request = OpenAILiveProtocol.webSocketRequest(apiKey: cleanKey, model: model, baseURL: baseURL) else {
            callbacks.onEvent(.error("Invalid OpenAI Live base URL."))
            return false
        }
        let urlSession = URLSession(configuration: .ephemeral)
        let task = urlSession.webSocketTask(with: request)
        let gen: UInt64 = lock.withLock {
            self.generation &+= 1
            self.session = urlSession
            self.socket = task
            self.callbacks = callbacks
            self.closed = false
            self.resampler.reset()
            return self.generation
        }
        task.resume()
        let update = OpenAILiveProtocol.sessionUpdateJSON(
            voice: voice,
            instructions: instructions,
            outputMode: outputMode,
            turnDetection: turnDetection,
            tools: tools,
            reasoningEffort: reasoningEffort,
            silenceDurationMs: silenceDurationMs
        )
        sendText(update, kind: .text)
        receiveLoop(for: task, generation: gen)
        return true
    }

    /// Resamples 16 kHz mic samples cleanly to 24 kHz PCM16 and appends them off the real-time audio tap thread.
    func sendAudio(samples16k: [Float]) {
        guard !samples16k.isEmpty else { return }
        // The Live stream switch covers voice as well as screen: off, no microphone audio leaves.
        guard screenAllowed() else { lock.withLock { audioDropped += 1 }; return }
        let activeGen: UInt64? = lock.withLock { (!closed && socket != nil) ? generation : nil }
        guard let gen = activeGen else { return }
        sendQueue.async { [weak self] in
            guard let self else { return }
            let pcm24k: Data = self.lock.withLock {
                guard !self.closed, self.generation == gen, self.socket != nil else { return Data() }
                return self.resampler.encodePCM16From16k(samples16k)
            }
            guard !pcm24k.isEmpty else { return }
            self.sendText(OpenAILiveProtocol.audioAppendJSON(pcm24k: pcm24k), kind: .audio, expectedGeneration: gen)
        }
    }

    /// How many microphone chunks were refused because the Live stream switch is off.
    var audioDroppedForStreamOff: Int { lock.withLock { audioDropped } }
    private var audioDropped = 0

    func sendTextTurn(_ text: String) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        for payload in OpenAILiveProtocol.clientTextTurnEvents(clean) {
            sendText(payload, kind: .text)
        }
    }

    func sendImageFrame(jpeg: Data, label: String? = nil, itemID: String? = nil) {
        guard !jpeg.isEmpty, screenAllowed() else { return }
        sendText(OpenAILiveProtocol.imageFrameJSON(jpeg: jpeg, label: label, itemID: itemID), kind: .frame)
    }

    func clearAudioInput() { sendText(OpenAILiveProtocol.audioBufferClearJSON(), kind: .text) }

    func deleteItem(itemID: String) {
        guard !itemID.isEmpty else { return }
        sendText(OpenAILiveProtocol.deleteItemJSON(itemID: itemID), kind: .text)
    }

    func cancelResponse() {
        sendText(OpenAILiveProtocol.cancelResponseJSON(), kind: .text)
    }

    func sendToolOutput(callID: String, output: String) {
        for payload in OpenAILiveProtocol.toolOutputEvents(callID: callID, output: output) {
            sendText(payload, kind: .text)
        }
    }

    func sendToolOutputWithImage(callID: String, output: String, jpeg: Data?, label: String? = nil, itemID: String? = nil) {
        // With the stream off the screenshot is dropped here, at the last step, whatever the caller handed in.
        let jpeg = LiveToolImagePolicy.image(jpeg, streamsScreen: screenAllowed())
        // A tool output that carries a fresh screenshot is a screen upload, and the badge has to say so.
        let kind: LiveTransportMeter.Kind = (jpeg?.isEmpty ?? true) ? .text : .frame
        for payload in OpenAILiveProtocol.toolOutputWithImageEvents(callID: callID, output: output, jpeg: jpeg, label: label, itemID: itemID) {
            sendText(payload, kind: kind)
        }
    }

    func disconnect() {
        let (activeSocket, activeSession, notifyClose): (URLSessionWebSocketTask?, URLSession?, (@Sendable () -> Void)?) = lock.withLock {
            let wasOpen = !closed
            closed = true
            generation &+= 1
            resampler.reset()
            let s = socket; socket = nil
            let u = session; session = nil
            let cb = wasOpen ? callbacks.onClose : nil
            callbacks = Callbacks()
            return (s, u, cb)
        }
        activeSocket?.cancel(with: .normalClosure, reason: nil)
        activeSession?.invalidateAndCancel()
        notifyClose?()
    }

    private func isCurrent(_ task: URLSessionWebSocketTask, generation gen: UInt64) -> Bool {
        lock.withLock { !closed && self.generation == gen && self.socket === task }
    }

    /// The one place a message leaves for the network, so the one place the privacy badge's byte counter is fed.
    private func sendText(_ text: String, kind: LiveTransportMeter.Kind, expectedGeneration: UInt64? = nil) {
        wireObserver?(text)
        let state: (URLSessionWebSocketTask, UInt64)? = lock.withLock {
            guard !closed, let socket else { return nil }
            if let expectedGeneration, generation != expectedGeneration { return nil }
            return (socket, generation)
        }
        guard let (activeSocket, gen) = state else { return }
        LiveTransportMeter.shared.add(kind, bytes: text.utf8.count)
        activeSocket.send(.string(text)) { [weak self] error in
            guard let self, let error, self.isCurrent(activeSocket, generation: gen) else { return }
            self.emitEvent(.error("OpenAI Live send failed: \(error.localizedDescription)"), generation: gen)
        }
    }

    private func receiveLoop(for activeSocket: URLSessionWebSocketTask, generation gen: UInt64) {
        guard isCurrent(activeSocket, generation: gen) else { return }
        activeSocket.receive { [weak self] result in
            guard let self, self.isCurrent(activeSocket, generation: gen) else { return }
            switch result {
            case .success(.string(let text)):
                self.dispatchEvents(OpenAILiveProtocol.parseServerEvents(text), generation: gen)
                self.receiveLoop(for: activeSocket, generation: gen)
            case .success(.data(let data)):
                let text = String(decoding: data, as: UTF8.self)
                self.dispatchEvents(OpenAILiveProtocol.parseServerEvents(text), generation: gen)
                self.receiveLoop(for: activeSocket, generation: gen)
            case .success:
                self.receiveLoop(for: activeSocket, generation: gen)
            case .failure(let error):
                if self.isCurrent(activeSocket, generation: gen) {
                    self.emitEvent(.error("OpenAI Live connection closed: \(error.localizedDescription)"), generation: gen)
                    self.disconnect()
                }
            }
        }
    }

    private func dispatchEvents(_ events: [LiveVoiceServerEvent], generation gen: UInt64) {
        let onEvent: (@Sendable (LiveVoiceServerEvent) -> Void)? = lock.withLock {
            (!closed && generation == gen) ? callbacks.onEvent : nil
        }
        guard let onEvent else { return }
        for event in events {
            onEvent(event)
        }
    }

    private func emitEvent(_ event: LiveVoiceServerEvent, generation gen: UInt64) {
        let onEvent: (@Sendable (LiveVoiceServerEvent) -> Void)? = lock.withLock {
            (!closed && generation == gen) ? callbacks.onEvent : nil
        }
        onEvent?(event)
    }
}

/// Manages one opt-in bidirectional OpenAI Live voice session:
/// captures 16 kHz PCM via `SpeechInput` (resampled to 24 kHz for OpenAI Realtime) and speaks either
/// OpenAI's native 24 kHz PCM16 audio stream or sentence-streamed local Kokoro voice with instant barge-in.
/// Never opens a socket or microphone at launch.
@MainActor
@Observable
final class OpenAILiveController {
    static let shared = OpenAILiveController()
    /// Test-only: a key so a controller starts without the keychain. Nothing in production sets it.
    var keyOverride: String?
    /// Whether screen frames may leave on this connection right now.
    var isScreenShareAllowed: Bool { streamsScreenFrames.isAllowed }

    enum State: String, Equatable {
        case idle, connecting, live, error
    }

    private(set) var state: State = .idle
    /// Zeus Live listens here for what the person said and when a turn ends. Nil outside a Live session.
    @ObservationIgnored var onLiveInputTranscript: (@MainActor (String, Bool) -> Void)?
    @ObservationIgnored var onLiveTurnComplete: (@MainActor () -> Void)?
    private(set) var lastInputTranscript = ""
    private(set) var lastOutputTranscript = ""
    private(set) var statusMessage = "Idle"
    private(set) var activeModel: OpenAILiveProtocol.Model = .realtime21
    private(set) var activeVoice: String = OpenAILiveProtocol.defaultVoice
    private(set) var activeOutputMode: OpenAILiveProtocol.OutputMode = .nativeAudio
    /// Sentences dispatched to Kokoro in `.kokoro` mode during the current session (also observable by tests).
    private(set) var kokoroDispatchedSentences: [String] = []
    /// Counts how many `response.cancel` frames were actually requested (observable by tests).
    private(set) var cancelRequestsSent = 0

    @ObservationIgnored let liveSession = OpenAILiveSession()
    @ObservationIgnored private var speechInput: SpeechInput?
    @ObservationIgnored private var audioEngine: AVAudioEngine?
    @ObservationIgnored private var playerNode: AVAudioPlayerNode?
    @ObservationIgnored private var outputFormat: AVAudioFormat?
    @ObservationIgnored private var pendingPCMByte: UInt8?
    @ObservationIgnored private var sentenceChunker = SentenceChunker()
    @ObservationIgnored private var kokoroQueue: [String] = []
    @ObservationIgnored private var kokoroTask: Task<Void, Never>?
    @ObservationIgnored private var kokoroTaskToken: UUID?
    @ObservationIgnored private var kokoroPlayer: AVAudioPlayer?
    @ObservationIgnored private var fallbackSpeaker: Speaker?
    @ObservationIgnored private var controllerGeneration: UInt64 = 0
    @ObservationIgnored private var leaseToken: UInt64 = 0
    @ObservationIgnored private var responseInFlight = false
    @ObservationIgnored private var suppressOutputUntilNextResponse = false
    @ObservationIgnored private var audioConfigObserver: (any NSObjectProtocol)?
    @ObservationIgnored private var inputTranscript = LiveTranscriptAssembly()
    @ObservationIgnored private var outputTranscript = LiveTranscriptAssembly()
    @ObservationIgnored private var syntheticSilentSession = false
    @ObservationIgnored private var screenShareTask: Task<Void, Never>?
    @ObservationIgnored private var liveToolTask: Task<Void, Never>?
    @ObservationIgnored private var liveToolGeneration: UInt64 = 0
    @ObservationIgnored private var liveToolTasks: [UInt64: Task<Void, Never>] = [:]
    @ObservationIgnored private var lastScreenItemID: String?
    @ObservationIgnored private var screenFrameSequence: UInt64 = 0

    init() {}

    var isRunning: Bool { state == .connecting || state == .live }

    /// False when Zeus Live started this connection text-only. Set by `start`, read when the screen share would begin.
    @ObservationIgnored private(set) var streamsScreenFrames: LiveScreenAllowance = true

    /// What Desktop Copilot gave this connection. Resolved once in `start` and reused, so a mid-connection
    /// settings change can never mix two profiles in one session.
    @ObservationIgnored private(set) var activeDesktopProfile: DesktopLiveSessionProfile?

    /// Ends this session when its connection declared the desktop tool (Desktop Copilot was switched off).
    @discardableResult
    func stopIfDesktopToolAttached() -> Bool {
        guard DesktopLiveSessionProfile.sessionMustStopWhenSwitchedOff(profile: activeDesktopProfile, isRunning: isRunning) else { return false }
        stop()
        statusMessage = "Live voice stopped because Desktop Copilot was turned off."
        return true
    }

    func start(
        model: OpenAILiveProtocol.Model? = nil,
        voice: String? = nil,
        outputMode: OpenAILiveProtocol.OutputMode? = nil,
        systemInstruction: String? = nil,
        withMicrophone: Bool = true,
        agentOwned: Bool = false,
        streamsScreen: LiveScreenAllowance = true
    ) -> Result<String, ZeusMessageError> {
        guard let resolvedKey = keyOverride.map({ OpenAILiveKey.Resolved(key: $0, fromVoiceSlot: false) }) ?? OpenAILiveKey.resolved() else {
            stop(releaseLease: true)
            state = .error
            statusMessage = "Save an OpenAI API key in Settings > Voice first."
            return .failure(ZeusMessageError(statusMessage))
        }
        if withMicrophone, VoicePermissions.mic != .authorized {
            stop(releaseLease: true)
            state = .error
            statusMessage = "Microphone access is not granted. Enable microphone permission in System Settings first."
            return .failure(ZeusMessageError(statusMessage))
        }
        // Only one live voice backend holds audio I/O at a time.
        GeminiLiveController.shared.stop()
        let claim = LiveVoiceBackendGate.shared.claim(.openAI)
        leaseToken = claim.token
        stop(releaseLease: false)
        streamsScreenFrames = streamsScreen
        liveSession.screenAllowed = { streamsScreen.isAllowed }
        controllerGeneration &+= 1
        let gen = controllerGeneration

        let settings = VoiceSettings.shared
        let chosenModel = model ?? settings.openAILiveModel
        let chosenMode = outputMode ?? (settings.openAILiveSpeakWithKokoro ? .kokoro : .nativeAudio)
        let chosenVoice = OpenAILiveProtocol.sanitizedVoice(voice ?? settings.openAILiveVoice)

        activeModel = chosenModel
        activeVoice = chosenMode == .kokoro ? settings.kokoroVoice : chosenVoice
        activeOutputMode = chosenMode
        state = .connecting
        statusMessage = "Connecting to \(chosenModel.title)..."
        lastInputTranscript = ""
        lastOutputTranscript = ""
        kokoroDispatchedSentences = []
        cancelRequestsSent = 0
        responseInFlight = false
        suppressOutputUntilNextResponse = false
        inputTranscript = LiveTranscriptAssembly()
        outputTranscript = LiveTranscriptAssembly()
        syntheticSilentSession = false
        sentenceChunker = SentenceChunker()
        lastScreenItemID = nil
        screenFrameSequence = 0

        if withMicrophone {
            let input = SpeechInput()
            input.recordsSamples = true
            input.recognizes = false
            VoiceTurnController.applyChosenMicrophone(to: input)
            let sessionRef = liveSession
            input.onSamples = { samples in
                sessionRef.sendAudio(samples16k: samples)
            }
            input.onCaptureFailure = { [weak self] _, _, _ in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        guard let self, self.controllerGeneration == gen else { return }
                        self.speechInput?.cancel()
                        self.speechInput = nil
                        self.statusMessage = "Live connected (mic interrupted; use text turns or restart)."
                    }
                }
            }
            speechInput = input
        }

        // Strict FIFO hop onto MainActor via DispatchQueue.main.async so PCM chunks and text deltas never reorder.
        let callbacks = OpenAILiveSession.Callbacks(
            onEvent: { [weak self] event in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        self?.handleEvent(event, generation: gen)
                    }
                }
            },
            onClose: { [weak self] in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        guard let self, self.controllerGeneration == gen else { return }
                        LiveVoiceBackendGate.shared.release(.openAI, token: self.leaseToken)
                        self.leaseToken = 0
                        self.responseInFlight = false
                        self.suppressOutputUntilNextResponse = false
                        self.teardownIO()
                        if self.state != .error {
                            self.state = .idle
                            self.statusMessage = "Idle"
                        }
                    }
                }
            }
        )

        // Never transmit the Assistant OpenAI key to a custom third-party TTS baseURL.
        let customBase = resolvedKey.fromVoiceSlot ? settings.openAIBaseURL : nil
        let canSeeScreen = FeatureSettings.talkSeeScreen() && CGPreflightScreenCaptureAccess()
        let desktopProfile = DesktopLiveSessionProfile.resolve(
            settings: DesktopCopilotSettings.shared, canSeeScreen: canSeeScreen, agentOwned: agentOwned
        )
        activeDesktopProfile = desktopProfile
        let connection = desktopProfile.openAIConnection(
            systemInstruction: systemInstruction,
            canSeeScreen: canSeeScreen,
            modelAcceptsLowReasoningEffort: chosenModel == .realtime21 || chosenModel == .realtime21Mini
        )
        let started = liveSession.connect(
            apiKey: resolvedKey.key,
            model: chosenModel,
            voice: chosenVoice,
            outputMode: chosenMode,
            instructions: connection.instructions,
            tools: connection.tools,
            reasoningEffort: connection.reasoningEffort,
            baseURL: customBase,
            callbacks: callbacks
        )
        if !started {
            LiveVoiceBackendGate.shared.release(.openAI, token: leaseToken)
            leaseToken = 0
            teardownIO()
            state = .error
            if statusMessage.hasPrefix("Connecting") {
                statusMessage = "Could not connect to OpenAI Live."
            }
            return .failure(ZeusMessageError(statusMessage))
        }
        let voiceDesc = chosenMode == .kokoro ? "Kokoro (\(settings.kokoroVoice))" : chosenVoice
        return .success("OpenAI Live started (\(chosenModel.title), \(voiceDesc)).")
    }

    func sendText(_ text: String) -> Result<String, ZeusMessageError> {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return .failure(ZeusMessageError("Nothing to send.")) }
        guard isRunning else { return .failure(ZeusMessageError("OpenAI Live is not running. Start it first.")) }
        lastInputTranscript = clean
        suppressOutputUntilNextResponse = false
        outputTranscript.beginUtterance()
        lastOutputTranscript = ""
        sentenceChunker = SentenceChunker()
        liveSession.sendTextTurn(clean)
        return .success("Sent to OpenAI Live.")
    }

    func sendTextWithImage(_ text: String, jpeg: Data) -> Result<String, ZeusMessageError> {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return .failure(ZeusMessageError("Nothing to send.")) }
        guard isRunning else { return .failure(ZeusMessageError("OpenAI Live is not running. Start it first.")) }
        replaceScreenFrame(jpeg: jpeg, label: "primary display", generation: controllerGeneration)
        return sendText(clean)
    }

    /// Stops capturing the microphone while the connection carries on as text.
    func closeMicrophone() {
        speechInput?.cancel()
        speechInput = nil
        // Nothing half-heard stays on the server: it is told the audio input ended.
        liveSession.clearAudioInput()
    }

    func stop(releaseLease: Bool = true) {
        if releaseLease {
            LiveVoiceBackendGate.shared.release(.openAI, token: leaseToken)
            leaseToken = 0
        }
        controllerGeneration &+= 1
        activeDesktopProfile = nil
        syntheticSilentSession = false
        responseInFlight = false
        suppressOutputUntilNextResponse = false
        lastScreenItemID = nil
        inputTranscript = LiveTranscriptAssembly()
        outputTranscript = LiveTranscriptAssembly()
        liveSession.disconnect()
        teardownIO()
        state = .idle
        statusMessage = "Idle"
    }

    /// With the stream off, the last uploaded frame leaves the model's context (once).
    func dropScreenFrameIfStreamOff() {
        guard !streamsScreenFrames.isAllowed, let priorID = lastScreenItemID else { return }
        liveSession.deleteItem(itemID: priorID)
        lastScreenItemID = nil
    }

    func replaceScreenFrame(jpeg: Data, label: String?, generation gen: UInt64) {
        guard !jpeg.isEmpty else { return }
        // Stream off: no frame is sent, so no item is recorded. A real earlier frame is removed once; the next call has
        // nothing to delete (deleting an item the server never had is an error that tears the session down).
        guard streamsScreenFrames.isAllowed else {
            dropScreenFrameIfStreamOff()
            return
        }
        screenFrameSequence &+= 1
        let itemID = "zeus_screen_\(gen)_\(screenFrameSequence)"
        if let priorID = lastScreenItemID {
            liveSession.deleteItem(itemID: priorID)
        }
        liveSession.sendImageFrame(jpeg: jpeg, label: label, itemID: itemID)
        lastScreenItemID = itemID
    }

    /// Streams periodic cursor-display JPEG frames while OpenAI Live is active and screen sight is permitted.
    /// Deletes the previous screen frame item before inserting the next so Realtime context stays bounded.
    private func startScreenShareIfPermitted(generation gen: UInt64) {
        screenShareTask?.cancel()
        screenShareTask = nil
        // The loop asks the Live stream switch before every capture, so it also stops when switched off mid-session.
        guard !syntheticSilentSession, !Self.isSilentTestEnvironment() else { return }
        guard FeatureSettings.talkSeeScreen(), CGPreflightScreenCaptureAccess() else { return }
        let frameInterval = activeDesktopProfile?.openAIFrameInterval ?? DesktopLiveSessionProfile.openAIIdleFrameInterval
        screenShareTask = Task { @MainActor [weak self] in
            var lastHash: Int?
            while !Task.isCancelled {
                guard let self, self.controllerGeneration == gen, self.state == .live,
                      FeatureSettings.talkSeeScreen(), CGPreflightScreenCaptureAccess() else { break }
                // Stream off (also switched off mid-session): nothing is captured, let alone sent.
                guard self.streamsScreenFrames.isAllowed else {
                    self.dropScreenFrameIfStreamOff()
                    try? await Task.sleep(for: frameInterval)
                    continue
                }
                let shot = await ScreenCapture.captureAll().first
                guard !Task.isCancelled, self.controllerGeneration == gen, self.state == .live,
                      FeatureSettings.talkSeeScreen(), CGPreflightScreenCaptureAccess() else { break }
                if let shot, !shot.jpegData.isEmpty {
                    let hash = shot.jpegData.hashValue
                    if hash != lastHash {
                        lastHash = hash
                        self.replaceScreenFrame(jpeg: shot.jpegData, label: shot.label, generation: gen)
                    }
                }
                try? await Task.sleep(for: frameInterval)
            }
        }
    }

    /// Processes one parsed Realtime event; exposed internally for deterministic unit tests.
    func handleEvent(_ event: LiveVoiceServerEvent, generation gen: UInt64) {
        guard controllerGeneration == gen else { return }
        guard syntheticSilentSession || LiveVoiceBackendGate.shared.holds(.openAI) else { return }
        switch event {
        case .ready:
            guard state == .connecting else { return }
            state = .live
            let voiceLabel = activeOutputMode == .kokoro ? "Kokoro" : activeVoice
            statusMessage = "Live (\(activeModel.title), \(voiceLabel))"
            startScreenShareIfPermitted(generation: gen)
            if let input = speechInput {
                guard VoicePermissions.mic == .authorized else {
                    statusMessage = "Live connected (mic not authorized; use text turns)."
                    return
                }
                do {
                    _ = try input.start()
                } catch {
                    statusMessage = "Live connected (mic unavailable; use text turns)."
                }
            }
        case .responseStarted:
            suppressOutputUntilNextResponse = false
            responseInFlight = true
            outputTranscript.beginUtterance()
            lastOutputTranscript = ""
            sentenceChunker = SentenceChunker()
        case .audioPCM24k(let data):
            guard !suppressOutputUntilNextResponse else { return }
            responseInFlight = true
            guard activeOutputMode == .nativeAudio else { return }
            schedulePCM24k(data)
        case .inputTranscript(let text, let isFinal):
            inputTranscript.applyOpenAI(text: text, isFinal: isFinal)
            lastInputTranscript = inputTranscript.text
            onLiveInputTranscript?(lastInputTranscript, isFinal)
        case .outputTranscript(let delta):
            guard !suppressOutputUntilNextResponse else { return }
            responseInFlight = true
            outputTranscript.applyOpenAI(text: delta, isFinal: false)
            lastOutputTranscript = outputTranscript.text
        case .outputText(let delta):
            guard !suppressOutputUntilNextResponse else { return }
            responseInFlight = true
            outputTranscript.applyOpenAI(text: delta, isFinal: false)
            lastOutputTranscript = outputTranscript.text
            if activeOutputMode == .kokoro {
                for sentence in sentenceChunker.feed(delta) {
                    enqueueKokoroSentence(sentence, generation: gen)
                }
            }
        case .interrupted:
            flushPlayback(resumePlayer: true)
            inputTranscript.beginUtterance()
            lastInputTranscript = ""
            outputTranscript.closeUtterance()
            if responseInFlight {
                responseInFlight = false
                suppressOutputUntilNextResponse = true
                outputTranscript.beginUtterance()
                lastOutputTranscript = ""
                cancelRequestsSent += 1
                liveSession.cancelResponse()
            }
        case .turnComplete:
            onLiveTurnComplete?()
            pendingPCMByte = nil
            responseInFlight = false
            if suppressOutputUntilNextResponse {
                suppressOutputUntilNextResponse = false
                sentenceChunker = SentenceChunker()
                return
            }
            outputTranscript.closeUtterance()
            if activeOutputMode == .kokoro, let tail = sentenceChunker.flush() {
                enqueueKokoroSentence(tail, generation: gen)
            }
        case .toolCall(let callID, let name, let argsJSON):
            guard !syntheticSilentSession else { return }
            let transcript = lastInputTranscript
            let previous = liveToolTask
            liveToolGeneration &+= 1
            let toolGen = liveToolGeneration
            let task = Task { @MainActor [weak self] in
                defer {
                    if let self {
                        self.liveToolTasks.removeValue(forKey: toolGen)
                        if self.liveToolGeneration == toolGen {
                            self.liveToolTask = nil
                        }
                    }
                }
                _ = await previous?.value
                guard !Task.isCancelled, let self, self.controllerGeneration == gen, self.state == .live else { return }
                let result = await DesktopCopilotAgent.shared.handleLiveToolCall(
                    callID: callID,
                    name: name,
                    argsJSON: argsJSON,
                    activeTranscript: transcript
                )
                guard !Task.isCancelled, self.controllerGeneration == gen, self.state == .live else { return }
                var nextItemID: String?
                let toolImage = LiveToolImagePolicy.image(result.freshJPEG, streamsScreen: self.streamsScreenFrames.isAllowed)
                if let jpeg = toolImage {
                    self.screenFrameSequence &+= 1
                    let itemID = "zeus_screen_\(gen)_\(self.screenFrameSequence)"
                    if let priorID = self.lastScreenItemID {
                        self.liveSession.deleteItem(itemID: priorID)
                    }
                    self.lastScreenItemID = itemID
                    nextItemID = itemID
                }
                self.liveSession.sendToolOutputWithImage(
                    callID: callID,
                    output: result.output,
                    jpeg: toolImage,
                    label: "updated screen",
                    itemID: nextItemID
                )
            }
            liveToolTask = task
            liveToolTasks[toolGen] = task
        case .notice(let note):
            statusMessage = note
        case .error(let message):
            LiveVoiceBackendGate.shared.release(.openAI, token: leaseToken)
            leaseToken = 0
            controllerGeneration &+= 1
            responseInFlight = false
            suppressOutputUntilNextResponse = false
            liveSession.disconnect()
            teardownIO()
            state = .error
            statusMessage = message
        case .unknown:
            break
        }
    }

    /// Test seam: exercises text->Kokoro chunking and barge-in flushing without sockets, Keychain, or audio hardware.
    func beginSyntheticTestSession(outputMode: OpenAILiveProtocol.OutputMode) -> UInt64 {
        stop()
        controllerGeneration &+= 1
        syntheticSilentSession = true
        activeOutputMode = outputMode
        state = .live
        lastInputTranscript = ""
        lastOutputTranscript = ""
        kokoroDispatchedSentences = []
        cancelRequestsSent = 0
        responseInFlight = false
        suppressOutputUntilNextResponse = false
        inputTranscript = LiveTranscriptAssembly()
        outputTranscript = LiveTranscriptAssembly()
        sentenceChunker = SentenceChunker()
        return controllerGeneration
    }

    private func enqueueKokoroSentence(_ sentence: String, generation gen: UInt64) {
        let clean = ResponseSanitizer.sanitize(sentence).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, controllerGeneration == gen else { return }
        guard syntheticSilentSession || LiveVoiceBackendGate.shared.holds(.openAI) else { return }
        kokoroDispatchedSentences.append(clean)
        guard !syntheticSilentSession, !Self.isSilentTestEnvironment() else { return }
        kokoroQueue.append(clean)
        guard kokoroTask == nil else { return }
        let token = UUID()
        kokoroTaskToken = token
        kokoroTask = Task { @MainActor [weak self] in
            await self?.drainKokoroQueue(generation: gen, token: token)
        }
    }

    private func drainKokoroQueue(generation gen: UInt64, token: UUID) async {
        defer {
            if kokoroTaskToken == token {
                kokoroTask = nil
                kokoroTaskToken = nil
            }
        }
        while !Task.isCancelled, controllerGeneration == gen, kokoroTaskToken == token, !kokoroQueue.isEmpty {
            let sentence = kokoroQueue.removeFirst()
            let voice = VoiceSettings.shared.kokoroVoice
            let speed = VoiceSettings.shared.kokoroSpeed
            if VoiceSettings.shared.kokoroReady, let url = await KokoroVoice.render(sentence, voice: voice, speed: speed) {
                defer { try? FileManager.default.removeItem(at: url) }
                guard !Task.isCancelled, controllerGeneration == gen, kokoroTaskToken == token else { return }
                await playWAVFile(url, generation: gen, token: token)
            } else {
                guard !Task.isCancelled, controllerGeneration == gen, kokoroTaskToken == token else { return }
                let speaker = fallbackSpeaker ?? Speaker(languageCode: "en-US")
                fallbackSpeaker = speaker
                speaker.speak(sentence)
                while !Task.isCancelled, controllerGeneration == gen, kokoroTaskToken == token, speaker.isSpeaking {
                    try? await Task.sleep(for: .milliseconds(40))
                }
            }
        }
    }

    private func playWAVFile(_ url: URL, generation gen: UInt64, token: UUID) async {
        guard let player = try? AVAudioPlayer(contentsOf: url) else { return }
        kokoroPlayer = player
        defer {
            player.stop()
            if kokoroPlayer === player { kokoroPlayer = nil }
        }
        player.prepareToPlay()
        guard player.play() else { return }
        while !Task.isCancelled, controllerGeneration == gen, kokoroTaskToken == token, player.isPlaying {
            try? await Task.sleep(for: .milliseconds(25))
        }
    }

    private func resetAudioOutputEngine() {
        if let observer = audioConfigObserver {
            NotificationCenter.default.removeObserver(observer)
            audioConfigObserver = nil
        }
        playerNode?.stop()
        audioEngine?.stop()
        playerNode = nil
        audioEngine = nil
        outputFormat = nil
        pendingPCMByte = nil
    }

    private func teardownIO() {
        let hadLiveTools = !liveToolTasks.isEmpty || liveToolTask != nil
        liveToolGeneration &+= 1
        for task in liveToolTasks.values { task.cancel() }
        liveToolTasks.removeAll()
        liveToolTask?.cancel()
        liveToolTask = nil
        if hadLiveTools {
            DesktopCopilotExecutor.shared.cancel()
        }
        DesktopCopilotAgent.shared.resetStateAfterLiveSession()
        screenShareTask?.cancel()
        screenShareTask = nil
        lastScreenItemID = nil
        speechInput?.cancel()
        speechInput = nil
        flushPlayback(resumePlayer: false)
        fallbackSpeaker = nil
        resetAudioOutputEngine()
    }

    private func flushPlayback(resumePlayer: Bool) {
        pendingPCMByte = nil
        sentenceChunker = SentenceChunker()
        kokoroQueue.removeAll()
        kokoroTaskToken = nil
        kokoroTask?.cancel()
        kokoroTask = nil
        kokoroPlayer?.stop()
        kokoroPlayer = nil
        fallbackSpeaker?.stop()
        playerNode?.stop()
        if resumePlayer, audioEngine?.isRunning == true {
            playerNode?.play()
        }
    }

    private static func isSilentTestEnvironment() -> Bool {
        let env = ProcessInfo.processInfo.environment
        let audibleOK = (env["AUDIBLE-OK"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return env["ZEUS_SILENT_TESTS"] == "1" || audibleOK == "0" || audibleOK == "false"
    }

    private func schedulePCM24k(_ incoming: Data) {
        if syntheticSilentSession || Self.isSilentTestEnvironment() { return }

        var raw = Data()
        if let carry = pendingPCMByte {
            raw.append(carry)
            pendingPCMByte = nil
        }
        raw.append(incoming)
        if raw.count % 2 == 1 {
            pendingPCMByte = raw.removeLast()
        }
        let sampleCount = raw.count / 2
        guard sampleCount > 0 else { return }

        if audioEngine == nil {
            let engine = AVAudioEngine()
            let player = AVAudioPlayerNode()
            guard let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 24_000, channels: 1, interleaved: false) else {
                return
            }
            engine.attach(player)
            engine.connect(player, to: engine.mainMixerNode, format: format)
            do {
                try engine.start()
                player.play()
                audioEngine = engine
                playerNode = player
                outputFormat = format
                let gen = controllerGeneration
                audioConfigObserver = NotificationCenter.default.addObserver(
                    forName: .AVAudioEngineConfigurationChange,
                    object: engine,
                    queue: .main
                ) { [weak self] _ in
                    MainActor.assumeIsolated {
                        guard let self, self.controllerGeneration == gen else { return }
                        self.resetAudioOutputEngine()
                    }
                }
            } catch {
                return
            }
        }
        guard let format = outputFormat, let player = playerNode,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(sampleCount)),
              let dst = buffer.floatChannelData?[0] else { return }
        buffer.frameLength = AVAudioFrameCount(sampleCount)
        raw.withUnsafeBytes { bytes in
            let ints = bytes.bindMemory(to: Int16.self)
            for i in 0..<sampleCount {
                dst[i] = Float(Int16(littleEndian: ints[i])) / 32_768.0
            }
        }
        player.scheduleBuffer(buffer)
    }
}
