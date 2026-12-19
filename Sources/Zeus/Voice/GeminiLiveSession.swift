import AVFoundation
import CoreGraphics
import Foundation
import Observation
import ZeusCore

/// Opt-in real-time bidirectional WebSocket client for Google's Gemini 3.8 Live API
/// (`gemini-3.8-live` and `gemini-3.8-live-extended-thinking`).
///
/// Never connects at launch or opens a microphone by itself. Callers explicitly invoke `connect(...)`,
/// stream 16 kHz PCM16 audio / optional JPEG frames, receive 24 kHz PCM16 audio + transcripts +
/// barge-in `interrupted` notifications, and always tear down with `disconnect()`.
final class GeminiLiveSession: @unchecked Sendable {
    struct Callbacks: Sendable {
        var onReady: @Sendable () -> Void = {}
        var onAudioPCM24k: @Sendable (Data) -> Void = { _ in }
        var onInputTranscript: @Sendable (String, Bool) -> Void = { _, _ in }
        var onOutputTranscript: @Sendable (String, Bool) -> Void = { _, _ in }
        var onInterrupted: @Sendable () -> Void = {}
        var onTurnComplete: @Sendable () -> Void = {}
        var onToolCall: @Sendable (String, String, String) -> Void = { _, _, _ in }
        var onError: @Sendable (String) -> Void = { _ in }
        var onClose: @Sendable () -> Void = {}
    }

    private let lock = NSLock()
    private var session: URLSession?
    private var socket: URLSessionWebSocketTask?
    private var callbacks = Callbacks()
    private var closed = true
    private var generation: UInt64 = 0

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
        model: GeminiLiveProtocol.Model = .live,
        voiceName: String = GeminiVoiceCatalog.defaultVoice,
        systemInstruction: String? = nil,
        tools: [[String: Any]]? = nil,
        silenceDurationMs: Int? = nil,
        slidingWindowCompression: Bool = false,
        callbacks: Callbacks
    ) -> Bool {
        disconnect()
        if let hook = connectHook { return hook() }
        guard let request = GeminiLiveProtocol.webSocketRequest(apiKey: apiKey) else {
            callbacks.onError("Gemini API key is missing.")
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
            return self.generation
        }
        task.resume()
        let setup = GeminiLiveProtocol.setupJSON(
            model: model,
            voiceName: voiceName,
            systemInstruction: systemInstruction,
            transcribeAudio: true,
            tools: tools,
            silenceDurationMs: silenceDurationMs,
            slidingWindowCompression: slidingWindowCompression
        )
        sendText(setup, kind: .text)
        receiveLoop(for: task, generation: gen)
        return true
    }

    func sendAudio(samples16k: [Float]) {
        // The Live stream switch covers voice as well as screen: off, no microphone audio leaves.
        guard !samples16k.isEmpty, screenAllowed() else { return }
        let pcm = PCM16.encode(samples16k)
        sendText(GeminiLiveProtocol.audioChunkJSON(pcm16k: pcm), kind: .audio)
    }

    func endAudioStream() { sendText(GeminiLiveProtocol.audioStreamEndJSON(), kind: .text) }

    func sendImageFrame(jpeg: Data) {
        guard !jpeg.isEmpty, screenAllowed() else { return }
        sendText(GeminiLiveProtocol.imageFrameJSON(jpeg: jpeg), kind: .frame)
    }

    func sendTextTurn(_ text: String, endOfTurn: Bool = true) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        sendText(GeminiLiveProtocol.clientTextJSON(clean, endOfTurn: endOfTurn), kind: .text)
    }

    func sendTextWithImage(_ text: String, jpeg: Data, endOfTurn: Bool = true) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        // Stream off: the words still go, the picture does not (a Copilot run reusing a text-only Live session).
        guard screenAllowed() else { return sendTextTurn(clean, endOfTurn: endOfTurn) }
        sendText(GeminiLiveProtocol.clientTextWithImageJSON(clean, jpeg: jpeg, endOfTurn: endOfTurn), kind: .frame)
    }

    func sendToolResponse(id: String, name: String, output: String, inlineJPEG: Data? = nil, silent: Bool = false) {
        // A tool response that carries a fresh screenshot is a screen upload, and the badge has to say so. With the stream
        // off the screenshot is dropped here, at the last step, whatever the caller handed in.
        let image = LiveToolImagePolicy.image(inlineJPEG, streamsScreen: screenAllowed())
        sendText(GeminiLiveProtocol.toolResponseJSON(id: id, name: name, output: output, inlineJPEG: image, silent: silent),
                 kind: (image?.isEmpty ?? true) ? .text : .frame)
    }

    func disconnect() {
        let (activeSocket, activeSession, notifyClose): (URLSessionWebSocketTask?, URLSession?, (@Sendable () -> Void)?) = lock.withLock {
            let wasOpen = !closed
            closed = true
            generation &+= 1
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
    private func sendText(_ text: String, kind: LiveTransportMeter.Kind) {
        wireObserver?(text)
        let state: (URLSessionWebSocketTask, UInt64)? = lock.withLock {
            guard !closed, let socket else { return nil }
            return (socket, generation)
        }
        guard let (activeSocket, gen) = state else { return }
        LiveTransportMeter.shared.add(kind, bytes: text.utf8.count)
        activeSocket.send(.string(text)) { [weak self] error in
            guard let self, let error, self.isCurrent(activeSocket, generation: gen) else { return }
            self.emitError("Live stream send failed: \(error.localizedDescription)")
        }
    }

    private func receiveLoop(for activeSocket: URLSessionWebSocketTask, generation gen: UInt64) {
        guard isCurrent(activeSocket, generation: gen) else { return }
        activeSocket.receive { [weak self] result in
            guard let self, self.isCurrent(activeSocket, generation: gen) else { return }
            switch result {
            case .success(.string(let text)):
                self.dispatchEvents(GeminiLiveProtocol.parseServerEvents(text), generation: gen)
                self.receiveLoop(for: activeSocket, generation: gen)
            case .success(.data(let data)):
                let text = String(decoding: data, as: UTF8.self)
                self.dispatchEvents(GeminiLiveProtocol.parseServerEvents(text), generation: gen)
                self.receiveLoop(for: activeSocket, generation: gen)
            case .success:
                self.receiveLoop(for: activeSocket, generation: gen)
            case .failure(let error):
                if self.isCurrent(activeSocket, generation: gen) {
                    self.emitError("Live connection closed: \(error.localizedDescription)")
                    self.disconnect()
                }
            }
        }
    }

    private func dispatchEvents(_ events: [GeminiLiveProtocol.ServerEvent], generation gen: UInt64) {
        let cb: Callbacks? = lock.withLock { (!closed && generation == gen) ? callbacks : nil }
        guard let cb else { return }
        for event in events {
            switch event {
            case .setupComplete:
                cb.onReady()
            case .audioPCM24k(let pcm):
                cb.onAudioPCM24k(pcm)
            case .inputTranscript(let text, let isFinal):
                cb.onInputTranscript(text, isFinal)
            case .outputTranscript(let text, let isFinal):
                cb.onOutputTranscript(text, isFinal)
            case .interrupted:
                cb.onInterrupted()
            case .turnComplete:
                cb.onTurnComplete()
            case .toolCall(let id, let name, let args):
                cb.onToolCall(id, name, args)
            case .goAway(let timeLeft):
                cb.onError("Gemini Live session ending\(timeLeft.map { " in \($0)" } ?? "").")
            case .error(let msg):
                cb.onError(msg)
            case .unknown:
                break
            }
        }
    }

    private func emitError(_ message: String) {
        let onError: (@Sendable (String) -> Void)? = lock.withLock { closed ? nil : callbacks.onError }
        onError?(message)
    }
}

/// Manages one opt-in bidirectional Gemini 3.8 Live voice session:
/// captures 16 kHz PCM via `SpeechInput` (reusing the audited audio tap) and plays
/// 24 kHz PCM16 responses through a dedicated `AVAudioPlayerNode` with instant barge-in.
/// Never opens a socket or microphone at launch.
@MainActor
@Observable
final class GeminiLiveController {
    static let shared = GeminiLiveController()
    /// Test-only: a key so a controller starts without the keychain. Nothing in production sets it.
    var keyOverride: String?
    /// Whether screen frames may leave on this connection right now.
    var isScreenShareAllowed: Bool { streamsScreenFrames.isAllowed }

    enum State: String, Equatable {
        case idle, connecting, live, error
    }

    private(set) var state: State = .idle
    private(set) var lastInputTranscript = ""
    private(set) var lastOutputTranscript = ""
    private(set) var statusMessage = "Idle"
    private(set) var activeModel: GeminiLiveProtocol.Model = .live
    private(set) var activeVoice: String = GeminiVoiceCatalog.defaultVoice

    @ObservationIgnored let liveSession = GeminiLiveSession()
    @ObservationIgnored private var speechInput: SpeechInput?
    @ObservationIgnored private var audioEngine: AVAudioEngine?
    @ObservationIgnored private var playerNode: AVAudioPlayerNode?
    @ObservationIgnored private var outputFormat: AVAudioFormat?
    @ObservationIgnored private var pendingPCMByte: UInt8?
    @ObservationIgnored private var controllerGeneration: UInt64 = 0
    @ObservationIgnored private var leaseToken: UInt64 = 0
    @ObservationIgnored private var inputTranscript = LiveTranscriptAssembly()
    @ObservationIgnored private var outputTranscript = LiveTranscriptAssembly()
    @ObservationIgnored private var screenShareTask: Task<Void, Never>?
    @ObservationIgnored private var liveToolTask: Task<Void, Never>?
    @ObservationIgnored private var liveToolGeneration: UInt64 = 0
    @ObservationIgnored private var liveToolTasks: [UInt64: Task<Void, Never>] = [:]

    var isRunning: Bool { state == .connecting || state == .live }

    /// False when Zeus Live started this connection text-only. Set by `start`, read when the screen share would begin.
    @ObservationIgnored private(set) var streamsScreenFrames: LiveScreenAllowance = true

    /// Zeus Live listens here for what the person said and when a turn ends. Nil outside a Live session.
    @ObservationIgnored var onLiveInputTranscript: (@MainActor (String, Bool) -> Void)?
    @ObservationIgnored var onLiveTurnComplete: (@MainActor () -> Void)?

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
        model: GeminiLiveProtocol.Model? = nil,
        voice: String? = nil,
        systemInstruction: String? = nil,
        withMicrophone: Bool = true,
        agentOwned: Bool = false,
        streamsScreen: LiveScreenAllowance = true
    ) -> Result<String, ZeusMessageError> {
        guard let apiKey = keyOverride ?? GeminiTTSVoice.apiKey(), !apiKey.isEmpty else {
            stop(releaseLease: true)
            state = .error
            statusMessage = "Save a Gemini API key in Settings > Voice first."
            return .failure(ZeusMessageError(statusMessage))
        }
        if withMicrophone, VoicePermissions.mic != .authorized {
            stop(releaseLease: true)
            state = .error
            statusMessage = "Microphone access is not granted. Enable microphone permission in System Settings first."
            return .failure(ZeusMessageError(statusMessage))
        }
        OpenAILiveController.shared.stop()
        let claim = LiveVoiceBackendGate.shared.claim(.gemini)
        leaseToken = claim.token
        stop(releaseLease: false)
        streamsScreenFrames = streamsScreen
        liveSession.screenAllowed = { streamsScreen.isAllowed }
        controllerGeneration &+= 1
        let gen = controllerGeneration

        let chosenModel = model ?? VoiceSettings.shared.geminiLiveModel
        let chosenVoice = (voice?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
            ? voice!.trimmingCharacters(in: .whitespacesAndNewlines)
            : VoiceSettings.shared.geminiVoice
        activeModel = chosenModel
        activeVoice = chosenVoice
        state = .connecting
        statusMessage = "Connecting to \(chosenModel.title)..."
        lastInputTranscript = ""
        lastOutputTranscript = ""
        inputTranscript = LiveTranscriptAssembly()
        outputTranscript = LiveTranscriptAssembly()

        if withMicrophone {
            let input = SpeechInput()
            input.recordsSamples = true
            input.recognizes = false
            VoiceTurnController.applyChosenMicrophone(to: input)
            let sessionRef = liveSession
            input.onSamples = { samples in
                sessionRef.sendAudio(samples16k: samples)
            }
            speechInput = input
        }

        let callbacks = GeminiLiveSession.Callbacks(
            onReady: { [weak self] in
                Self.hop(self, generation: gen) { controller in
                    guard controller.state == .connecting else { return }
                    controller.state = .live
                    controller.statusMessage = "Live (\(chosenModel.title), \(chosenVoice))"
                    controller.startScreenShareIfPermitted(generation: gen)
                    if let input = controller.speechInput {
                        guard VoicePermissions.mic == .authorized else {
                            controller.statusMessage = "Live connected (mic not authorized; use text turns)."
                            return
                        }
                        do {
                            _ = try input.start()
                        } catch {
                            controller.statusMessage = "Live connected (mic unavailable; use text turns)."
                        }
                    }
                }
            },
            onAudioPCM24k: { [weak self] data in
                Self.hop(self, generation: gen) { controller in
                    controller.schedulePCM24k(data)
                }
            },
            onInputTranscript: { [weak self] text, isFinal in
                Self.hop(self, generation: gen) { controller in
                    controller.inputTranscript.applyGeminiChunk(text, finishes: isFinal)
                    controller.lastInputTranscript = controller.inputTranscript.text
                    controller.onLiveInputTranscript?(controller.lastInputTranscript, isFinal)
                }
            },
            onOutputTranscript: { [weak self] text, isFinal in
                Self.hop(self, generation: gen) { controller in
                    controller.outputTranscript.applyGeminiChunk(text, finishes: isFinal)
                    controller.lastOutputTranscript = controller.outputTranscript.text
                }
            },
            onInterrupted: { [weak self] in
                Self.hop(self, generation: gen) { controller in
                    controller.flushPlayback()
                    controller.inputTranscript.beginUtterance()
                    controller.lastInputTranscript = ""
                    controller.outputTranscript.closeUtterance()
                }
            },
            onTurnComplete: { [weak self] in
                Self.hop(self, generation: gen) { controller in
                    controller.pendingPCMByte = nil
                    controller.inputTranscript.closeUtterance()
                    controller.outputTranscript.closeUtterance()
                    controller.onLiveTurnComplete?()
                }
            },
            onToolCall: { [weak self] id, name, argsJSON in
                Self.hop(self, generation: gen) { controller in
                    let transcript = controller.lastInputTranscript
                    let previous = controller.liveToolTask
                    controller.liveToolGeneration &+= 1
                    let toolGen = controller.liveToolGeneration
                    let task = Task { @MainActor [weak controller] in
                        defer {
                            if let controller {
                                controller.liveToolTasks.removeValue(forKey: toolGen)
                                if controller.liveToolGeneration == toolGen {
                                    controller.liveToolTask = nil
                                }
                            }
                        }
                        _ = await previous?.value
                        guard !Task.isCancelled, let controller, controller.controllerGeneration == gen, controller.state == .live else { return }
                        let result = await DesktopCopilotAgent.shared.handleLiveToolCall(
                            callID: id,
                            name: name,
                            argsJSON: argsJSON,
                            activeTranscript: transcript
                        )
                        guard !Task.isCancelled, controller.controllerGeneration == gen, controller.state == .live else { return }
                        controller.liveSession.sendToolResponse(
                            id: id,
                            name: name,
                            output: result.output,
                            inlineJPEG: LiveToolImagePolicy.image(result.freshJPEG, streamsScreen: controller.streamsScreenFrames.isAllowed),
                            silent: result.silent
                        )
                    }
                    controller.liveToolTask = task
                    controller.liveToolTasks[toolGen] = task
                }
            },
            onError: { [weak self] message in
                Self.hop(self, generation: gen) { controller in
                    LiveVoiceBackendGate.shared.release(.gemini, token: controller.leaseToken)
                    controller.leaseToken = 0
                    controller.controllerGeneration &+= 1
                    controller.liveSession.disconnect()
                    controller.teardownIO()
                    controller.state = .error
                    controller.statusMessage = message
                }
            },
            onClose: { [weak self] in
                Self.hop(self, generation: gen) { controller in
                    LiveVoiceBackendGate.shared.release(.gemini, token: controller.leaseToken)
                    controller.leaseToken = 0
                    controller.teardownIO()
                    if controller.state != .error {
                        controller.state = .idle
                        controller.statusMessage = "Idle"
                    }
                }
            }
        )

        let canSeeScreen = FeatureSettings.talkSeeScreen() && CGPreflightScreenCaptureAccess()
        let desktopProfile = DesktopLiveSessionProfile.resolve(
            settings: DesktopCopilotSettings.shared, canSeeScreen: canSeeScreen, agentOwned: agentOwned
        )
        activeDesktopProfile = desktopProfile
        let connection = desktopProfile.geminiConnection(systemInstruction: systemInstruction, canSeeScreen: canSeeScreen)

        let started = liveSession.connect(
            apiKey: apiKey,
            model: chosenModel,
            voiceName: chosenVoice,
            systemInstruction: connection.instruction,
            tools: connection.tools,
            silenceDurationMs: connection.silenceDurationMs,
            slidingWindowCompression: connection.slidingWindowCompression,
            callbacks: callbacks
        )
        if !started {
            LiveVoiceBackendGate.shared.release(.gemini, token: leaseToken)
            leaseToken = 0
            teardownIO()
            state = .error
            statusMessage = "Could not connect to Gemini Live."
            return .failure(ZeusMessageError(statusMessage))
        }
        return .success("Gemini Live started (\(chosenModel.title), voice \(chosenVoice)).")
    }

    func sendText(_ text: String) -> Result<String, ZeusMessageError> {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return .failure(ZeusMessageError("Nothing to send.")) }
        guard isRunning else { return .failure(ZeusMessageError("Gemini Live is not running. Start it first.")) }
        lastInputTranscript = clean
        outputTranscript.beginUtterance()
        lastOutputTranscript = ""
        liveSession.sendTextTurn(clean, endOfTurn: true)
        return .success("Sent to Gemini Live.")
    }

    func sendTextWithImage(_ text: String, jpeg: Data) -> Result<String, ZeusMessageError> {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return .failure(ZeusMessageError("Nothing to send.")) }
        guard isRunning else { return .failure(ZeusMessageError("Gemini Live is not running. Start it first.")) }
        lastInputTranscript = clean
        outputTranscript.beginUtterance()
        lastOutputTranscript = ""
        liveSession.sendTextWithImage(clean, jpeg: jpeg, endOfTurn: true)
        return .success("Sent to Gemini Live.")
    }

    /// Stops capturing the microphone while the connection carries on as text.
    func closeMicrophone() {
        speechInput?.cancel()
        speechInput = nil
        // The server is told the audio stream ended (audioStreamEnd), so its voice detection closes the turn it was hearing.
        // Gemini has no buffer-clear event; this ends the stream, it does not discard what was heard.
        liveSession.endAudioStream()
    }

    func stop(releaseLease: Bool = true) {
        if releaseLease {
            LiveVoiceBackendGate.shared.release(.gemini, token: leaseToken)
            leaseToken = 0
        }
        controllerGeneration &+= 1
        activeDesktopProfile = nil
        inputTranscript = LiveTranscriptAssembly()
        outputTranscript = LiveTranscriptAssembly()
        liveSession.disconnect()
        teardownIO()
        state = .idle
        statusMessage = "Idle"
    }

    /// Streams periodic cursor-display (1 s with Desktop Copilot live tools on, otherwise 4 s) JPEG frames while Gemini Live is active and screen sight is permitted.
    private func startScreenShareIfPermitted(generation gen: UInt64) {
        screenShareTask?.cancel()
        screenShareTask = nil
        // The loop asks the Live stream switch before every capture, so it also stops when switched off mid-session.
        let env = ProcessInfo.processInfo.environment
        let audibleOK = (env["AUDIBLE-OK"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard env["ZEUS_SILENT_TESTS"] != "1", audibleOK != "0", audibleOK != "false" else { return }
        guard FeatureSettings.talkSeeScreen(), CGPreflightScreenCaptureAccess() else { return }
        let frameInterval = activeDesktopProfile?.geminiFrameInterval ?? DesktopLiveSessionProfile.geminiIdleFrameInterval
        screenShareTask = Task { @MainActor [weak self] in
            var lastHash: Int?
            while !Task.isCancelled {
                guard let self, self.controllerGeneration == gen, self.state == .live,
                      FeatureSettings.talkSeeScreen(), CGPreflightScreenCaptureAccess() else { break }
                // Stream off (also switched off mid-session): nothing is captured, let alone sent.
                guard self.streamsScreenFrames.isAllowed else { try? await Task.sleep(for: frameInterval); continue }
                let shot = await ScreenCapture.captureAll().first
                guard !Task.isCancelled, self.controllerGeneration == gen, self.state == .live,
                      FeatureSettings.talkSeeScreen(), CGPreflightScreenCaptureAccess() else { break }
                if let shot, !shot.jpegData.isEmpty {
                    let hash = shot.jpegData.hashValue
                    if hash != lastHash {
                        lastHash = hash
                        self.liveSession.sendImageFrame(jpeg: shot.jpegData)
                    }
                }
                try? await Task.sleep(for: frameInterval)
            }
        }
    }

    /// FIFO hop onto the main actor so PCM chunks and transcript deltas cannot pass each other.
    private nonisolated static func hop(
        _ controller: GeminiLiveController?,
        generation gen: UInt64,
        _ body: @escaping @MainActor (GeminiLiveController) -> Void
    ) {
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                guard let controller, controller.controllerGeneration == gen,
                      LiveVoiceBackendGate.shared.holds(.gemini) else { return }
                body(controller)
            }
        }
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
        speechInput?.cancel()
        speechInput = nil
        pendingPCMByte = nil
        playerNode?.stop()
        audioEngine?.stop()
        playerNode = nil
        audioEngine = nil
        outputFormat = nil
    }

    private func flushPlayback() {
        pendingPCMByte = nil
        playerNode?.stop()
        if audioEngine?.isRunning == true {
            playerNode?.play()
        }
    }

    private func schedulePCM24k(_ incoming: Data) {
        let env = ProcessInfo.processInfo.environment
        let audibleOK = (env["AUDIBLE-OK"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if env["ZEUS_SILENT_TESTS"] == "1" || audibleOK == "0" || audibleOK == "false" { return }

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
