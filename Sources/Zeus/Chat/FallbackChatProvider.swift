import Foundation
import ZeusCore

/// Asks each available brain in turn until one answers. Typed chat uses it when no command line
/// engine was picked, so a key, an endpoint or a local model is enough to get an answer.
final class FallbackChatProvider: BrainProvider, @unchecked Sendable {
    /// Nothing answered; `message` is what the person reads.
    struct NoAnswer: Error { let message: String }

    static let setUpMessage = "No AI is ready for this chat. Add an API key or an Any LLM endpoint in Settings, "
        + "run Ollama, or install an AI command line tool."

    let candidates: [(engine: String, provider: BrainProvider)]
    /// Said when nothing answered; nil shows the last brain's own failure.
    private let unanswered: String?
    private let lock = NSLock()
    private var current: BrainProvider?
    private var answered: String?

    var id: ProviderID { candidates[0].provider.id }
    var capabilities: ProviderCapabilities { candidates[0].provider.capabilities }
    var answeredBy: String? { lock.withLock { answered } }

    init?(candidates: [(engine: String, provider: BrainProvider)], unanswered: String?) {
        guard !candidates.isEmpty else { return nil }
        self.candidates = candidates
        self.unanswered = unanswered
    }

    func healthCheck() async -> ProviderHealth { await candidates[0].provider.healthCheck() }

    func cancel(turn: UUID) async {
        let provider = lock.withLock { current }
        await provider?.cancel(turn: turn)
    }

    func send(_ request: BrainRequest) -> AsyncThrowingStream<BrainEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                var failure: Error?
                for (engine, provider) in candidates {
                    if Task.isCancelled { break }
                    lock.withLock { current = provider }
                    var started = false
                    do {
                        for try await event in provider.send(request) {
                            guard case .textDelta(let text) = event, !text.isEmpty else { continue }
                            if !started {
                                started = true
                                lock.withLock { answered = engine }
                            }
                            continuation.yield(event)
                        }
                    } catch {
                        // Text already on screen stays there; only a silent brain is replaced.
                        if started {
                            continuation.finish(throwing: error)
                            return
                        }
                        failure = error
                    }
                    if started { break }
                }
                if Task.isCancelled || answeredBy != nil {
                    continuation.yield(.done(nil))
                    continuation.finish()
                } else if let unanswered {
                    continuation.finish(throwing: NoAnswer(message: unanswered))
                } else if let failure {
                    continuation.finish(throwing: failure)
                } else {
                    continuation.finish()
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}
