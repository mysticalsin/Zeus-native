import Foundation
import ZeusCore

/// OpenAI-compatible streaming chat. Ollama on this Mac is the default. Anthropic stays on its own provider.
/// A key, when one is set, is read from the Keychain and never logged.
final class OpenAICompatProvider: BrainProvider, @unchecked Sendable {
    let id: ProviderID
    let capabilities: ProviderCapabilities
    let baseURL: URL
    let model: String
    let key: String?
    let keepAlive: String?
    private let session: URLSession

    private let lock = NSLock()
    private var running: [UUID: Task<Void, Never>] = [:]

    init(id: ProviderID, baseURL: URL, model: String, key: String?, keepAlive: String?,
         session: URLSession = BrainHTTP.session) {
        self.session = session
        self.id = id
        self.capabilities = id == .openAIAPI ? [.images, .streaming] : [.streaming]
        self.baseURL = baseURL
        self.model = model
        self.key = key
        self.keepAlive = keepAlive
    }

    static func ollama(model: String = ModelCap.httpModel(.ollama, tier: .fast) ?? "llama3.2") -> OpenAICompatProvider {
        OpenAICompatProvider(id: .ollama, baseURL: URL(string: "http://127.0.0.1:11434/v1")!, model: model, key: nil, keepAlive: "45m")
    }

    static func openAI(model: String, key: String) -> OpenAICompatProvider {
        OpenAICompatProvider(id: .openAIAPI, baseURL: URL(string: "https://api.openai.com/v1")!, model: model, key: key, keepAlive: nil)
    }

    /// The person's Any LLM endpoint as a chat brain. Nil until a permitted address and a model are set.
    static func anyLLM(_ config: AnyLLMConfig, key: String?) -> OpenAICompatProvider? {
        guard config.isComplete, let chat = config.chatURL, AnyLLMEndpointPolicy.permits(chat) else { return nil }
        return OpenAICompatProvider(id: .anyLLM, baseURL: chat.deletingLastPathComponent().deletingLastPathComponent(),
                                    model: config.model.trimmingCharacters(in: .whitespaces), key: key, keepAlive: nil)
    }

    func healthCheck() async -> ProviderHealth { .ready(version: model) }

    func cancel(turn: UUID) async {
        let task = lock.withLock { running.removeValue(forKey: turn) }
        task?.cancel()
    }

    /// One token, so the local model is already loaded the next time someone asks. Failures are ignored.
    func prewarm() async {
        var request = urlRequest(prompt: "ok", system: nil, maxTokens: 1)
        request.timeoutInterval = 2
        _ = try? await BrainHTTP.session.data(for: request)
    }

    /// Opens the TLS and HTTP/2 connection to a cloud API with a free metadata call (no tokens).
    func warmConnection() async {
        guard id == .openAIAPI, let key, !key.isEmpty else { return }
        var request = URLRequest(url: baseURL.appendingPathComponent("models"), timeoutInterval: 6)
        request.httpMethod = "GET"
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        if let (_, response) = try? await BrainHTTP.session.data(for: request),
           let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) {
            VoiceLog.log("brain", "engine=openai prewarm=ok")
        }
    }

    func send(_ original: BrainRequest) -> AsyncThrowingStream<BrainEvent, Error> {
        // Only an endpoint that stays on this Mac skips the scrub, and it is judged by its address, not its id: Ollama
        // is pinned to 127.0.0.1 (see `ollama()`), so its prompt never leaves the machine. The untrusted-text envelope in
        // ZeusPrompt scrubs too, for every engine including this one; that is hardening of the prompt text, not egress.
        let request = AnyLLMEndpointPolicy.isLoopback(baseURL.host ?? "") ? original : EgressGuard.clean(original, engine: "openai-compat")
        return AsyncThrowingStream { continuation in
            guard ModelCap.gatedHTTPModel(model) != nil else {
                continuation.finish(throwing: ClaudeCLIProvider.ProviderError.failed("That model is over the cap."))
                return
            }
            let task = Task { [weak self] in
                guard let self else { return }
                let started = Date()
                var firstTokenLogged = false
                do {
                    let httpRequest = self.urlRequest(for: request, maxTokens: request.maxTokens ?? (request.deep ? 1024 : 512))
                    let (bytes, response) = try await session.bytes(for: httpRequest)
                    if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                        var data = Data()
                        for try await byte in bytes { data.append(byte); if data.count > 2048 { break } }
                        continuation.finish(throwing: ClaudeCLIProvider.ProviderError.failed("HTTP \(http.statusCode)"))
                        return
                    }
                    var pending = ""
                    var ended = false
                    for try await line in bytes.lines {
                        if Task.isCancelled { break }
                        if OpenAICompat.marksEnd(line) { ended = true }
                        pending += line + "\n"
                        for piece in OpenAICompat.parse(chunk: pending) {
                            switch piece {
                            case .delta(let text):
                                if !firstTokenLogged {
                                    firstTokenLogged = true
                                    let ms = Int(Date().timeIntervalSince(started) * 1000)
                                    VoiceLog.log("brain", "engine=\(self.id.rawValue) model=\(self.model) first_token_ms=\(ms)")
                                }
                                continuation.yield(.textDelta(text))
                            case .done: break
                            case .failure(let message):
                                continuation.finish(throwing: ClaudeCLIProvider.ProviderError.failed(message))
                                return
                            }
                        }
                        pending = ""
                    }
                    // Text that already streamed stays on screen; the error marks it incomplete.
                    if !ended, !Task.isCancelled {
                        continuation.finish(throwing: ClaudeCLIProvider.ProviderError.failed("The answer was cut off before it finished."))
                        self.lock.withLock { _ = self.running.removeValue(forKey: request.turn) }
                        return
                    }
                    continuation.yield(.done(nil))
                    let done = Int(Date().timeIntervalSince(started) * 1000)
                    VoiceLog.log("brain", "engine=\(self.id.rawValue) model=\(self.model) done_ms=\(done)")
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
                self.lock.withLock { _ = self.running.removeValue(forKey: request.turn) }
            }
            lock.withLock { running[request.turn] = task }
            continuation.onTermination = { [weak self] _ in
                let stored = self?.lock.withLock { self?.running.removeValue(forKey: request.turn) }
                stored?.cancel()
            }
        }
    }

    private func urlRequest(for brainRequest: BrainRequest, maxTokens: Int) -> URLRequest {
        let canSee = capabilities.contains(.images)
        let system = canSee ? brainRequest.systemPrompt : ScreenSightNote.textOnlySystemPrompt(for: brainRequest)
        let hasContext = !brainRequest.screenshots.isEmpty || brainRequest.axSummary != nil
            || brainRequest.activeTab != nil || brainRequest.screenReason != nil || brainRequest.firstTextBudget != nil
        let userText = (canSee && hasContext)
            ? ZeusPrompt.userText(for: brainRequest, includeHistory: false)
            : brainRequest.transcript
        let messages = OpenAICompat.messages(
            system: system,
            history: brainRequest.history.suffix(6).map { ($0.user, $0.assistant) },
            userText: userText,
            jpegImages: canSee ? brainRequest.screenshots.map(\.jpegData) : []
        )
        let url = baseURL.appendingPathComponent("chat/completions")
        let timeout: TimeInterval = id == .ollama ? 8 : (brainRequest.deep ? 45 : (brainRequest.firstTextBudget ?? 25))
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let key, !key.isEmpty { request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
        let body = OpenAICompat.body(model: model, messages: messages, keepAlive: keepAlive, maxTokens: maxTokens)
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        return request
    }

    private func urlRequest(prompt: String, system: String?, maxTokens: Int) -> URLRequest {
        let url = baseURL.appendingPathComponent("chat/completions")
        let timeout: TimeInterval = id == .ollama ? 8 : 20
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let key, !key.isEmpty { request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
        let body = OpenAICompat.body(model: model, prompt: prompt, system: system, keepAlive: keepAlive, maxTokens: maxTokens)
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        return request
    }
}
