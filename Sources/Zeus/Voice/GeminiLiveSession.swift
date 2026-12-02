import Foundation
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
        var onInputTranscript: @Sendable (String) -> Void = { _ in }
        var onOutputTranscript: @Sendable (String) -> Void = { _ in }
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
        callbacks: Callbacks
    ) -> Bool {
        disconnect()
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
            transcribeAudio: true
        )
        sendText(setup)
        receiveLoop(for: task, generation: gen)
        return true
    }

    func sendAudio(samples16k: [Float]) {
        guard !samples16k.isEmpty else { return }
        let pcm = PCM16.encode(samples16k)
        sendText(GeminiLiveProtocol.audioChunkJSON(pcm16k: pcm))
    }

    func sendImageFrame(jpeg: Data) {
        guard !jpeg.isEmpty else { return }
        sendText(GeminiLiveProtocol.imageFrameJSON(jpeg: jpeg))
    }

    func sendTextTurn(_ text: String, endOfTurn: Bool = true) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        sendText(GeminiLiveProtocol.clientTextJSON(clean, endOfTurn: endOfTurn))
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

    private func sendText(_ text: String) {
        let state: (URLSessionWebSocketTask, UInt64)? = lock.withLock {
            guard !closed, let socket else { return nil }
            return (socket, generation)
        }
        guard let (activeSocket, gen) = state else { return }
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
            case .inputTranscript(let text):
                cb.onInputTranscript(text)
            case .outputTranscript(let text):
                cb.onOutputTranscript(text)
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
