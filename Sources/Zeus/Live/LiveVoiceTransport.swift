import AppKit
import Foundation
import ZeusCore

/// One of the two live voice backends as the transport drives it. The real ones wrap `GeminiLiveController` and
/// `OpenAILiveController`; a test supplies a fake, so the transport's rules run with no socket, microphone or screen.
@MainActor
protocol LiveSessionBackend: AnyObject {
    var isLive: Bool { get }
    var hasFailed: Bool { get }
    var lastReply: String { get }
    func bind(onInput: @escaping @MainActor (String, Bool) -> Void, onTurnComplete: @escaping @MainActor () -> Void)
    func unbind()
    /// Starts the connection. `streamsScreen` is asked at every send: while it says no, no screen frame leaves on this connection.
    func start(withMicrophone: Bool, streamsScreen: LiveScreenAllowance) -> Bool
    func stop()
    func send(_ text: String)
    /// Stops capturing the microphone; the connection stays for text.
    func closeMicrophone()
}

@MainActor
final class GeminiLiveBackend: LiveSessionBackend {
    private let controller: GeminiLiveController
    init(controller: GeminiLiveController = .shared) { self.controller = controller }
    var isLive: Bool { controller.state == .live }
    var hasFailed: Bool { controller.state == .error }
    var lastReply: String { controller.lastOutputTranscript }
    func bind(onInput: @escaping @MainActor (String, Bool) -> Void, onTurnComplete: @escaping @MainActor () -> Void) {
        controller.onLiveInputTranscript = onInput
        controller.onLiveTurnComplete = onTurnComplete
    }
    func unbind() {
        controller.onLiveInputTranscript = nil
        controller.onLiveTurnComplete = nil
    }
    func start(withMicrophone: Bool, streamsScreen: LiveScreenAllowance) -> Bool {
        if case .success = controller.start(model: VoiceSettings.shared.geminiLiveModel, withMicrophone: withMicrophone,
                                            streamsScreen: streamsScreen) { return true }
        return false
    }
    func stop() { controller.stop() }
    func send(_ text: String) { _ = controller.sendText(text) }
    func closeMicrophone() { controller.closeMicrophone() }
}

@MainActor
final class OpenAILiveBackend: LiveSessionBackend {
    private let controller: OpenAILiveController
    init(controller: OpenAILiveController = .shared) { self.controller = controller }
    var isLive: Bool { controller.state == .live }
    var hasFailed: Bool { controller.state == .error }
    var lastReply: String { controller.lastOutputTranscript }
    func bind(onInput: @escaping @MainActor (String, Bool) -> Void, onTurnComplete: @escaping @MainActor () -> Void) {
        controller.onLiveInputTranscript = onInput
        controller.onLiveTurnComplete = onTurnComplete
    }
    func unbind() {
        controller.onLiveInputTranscript = nil
        controller.onLiveTurnComplete = nil
    }
    func start(withMicrophone: Bool, streamsScreen: LiveScreenAllowance) -> Bool {
        if case .success = controller.start(withMicrophone: withMicrophone, streamsScreen: streamsScreen) { return true }
        return false
    }
    func stop() { controller.stop() }
    func send(_ text: String) { _ = controller.sendText(text) }
    func closeMicrophone() { controller.closeMicrophone() }
}

/// The real session: Gemini or OpenAI Live behind `LiveTransport`.
@MainActor
final class LiveVoiceTransport: LiveTransport {
    var onInputTranscript: (@MainActor (String, Bool) -> Void)?
    var onTurnComplete: (@MainActor () -> Void)?
    var onClosed: (@MainActor () -> Void)?
    var onReplyText: (@MainActor (String) -> Void)?

    private let chooseBackend: @MainActor () -> any LiveSessionBackend
    private let pollMs: Int
    private let connectPolls: Int
    private var backend: (any LiveSessionBackend)?
    private var watcher: Task<Void, Never>?

    /// The same backend choice the Copilot bar makes.
    static func defaultBackend() -> any LiveSessionBackend {
        let usesOpenAI: Bool
        switch DesktopCopilotSettings.shared.connection {
        case .openAILive: usesOpenAI = true
        case .geminiLive: usesOpenAI = false
        default: usesOpenAI = GeminiTTSVoice.apiKey() == nil && OpenAILiveKey.isSaved
        }
        return usesOpenAI ? OpenAILiveBackend() : GeminiLiveBackend()
    }

    init(chooseBackend: @escaping @MainActor () -> any LiveSessionBackend = LiveVoiceTransport.defaultBackend,
         pollMs: Int = 100, connectPolls: Int = 120) {
        self.chooseBackend = chooseBackend
        self.pollMs = pollMs
        self.connectPolls = connectPolls
    }

    func open(startIn: LiveStartMode, withMicrophone: Bool, streamsScreen: LiveScreenAllowance) async -> Bool {
        watcher?.cancel()
        backend?.unbind()
        let chosen = chooseBackend()
        backend = chosen
        chosen.bind(onInput: { [weak self] text, isFinal in self?.onInputTranscript?(text, isFinal) },
                    onTurnComplete: { [weak self, weak chosen] in self?.turnEnded(reply: chosen?.lastReply ?? "") })
        guard chosen.start(withMicrophone: withMicrophone, streamsScreen: streamsScreen) else { return false }
        // Connecting takes a moment: wait for the session to report live, but never longer than 12 s.
        for _ in 0..<connectPolls {
            if chosen.isLive {
                watch(chosen)
                return true
            }
            if chosen.hasFailed { return false }
            try? await Task.sleep(for: .milliseconds(pollMs))
        }
        return false
    }

    /// The backends report a dropped socket only through their own state. Once live, a state that is no longer live
    /// means the session is gone, and the controller has to hear it (a strip that says Listening on a dead socket lies).
    private func watch(_ watched: any LiveSessionBackend) {
        watcher?.cancel()
        watcher = Task { @MainActor [weak self, weak watched] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(self?.pollMs ?? 100))
                guard !Task.isCancelled, let self, let watched else { return }
                if !watched.isLive {
                    self.watcher = nil
                    self.onClosed?()
                    return
                }
            }
        }
    }

    private func turnEnded(reply: String) {
        let text = reply.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty { onReplyText?(text) }
        onTurnComplete?()
    }

    func close() {
        watcher?.cancel()
        watcher = nil
        backend?.unbind()
        backend?.stop()
        backend = nil
    }

    func sendText(_ text: String) { backend?.send(text) }
    func closeMicrophone() { backend?.closeMicrophone() }

    /// Both live backends run server-side voice detection, so a turn already ends where the person stops talking.
    /// Key-up has no earlier cut to send them: it moves the strip to "Thinking" at once, which is what it can honestly do.
    func commitAudio() {}

    func reading() -> LiveTransportReading { LiveTransportMeter.shared.reading() }
}

