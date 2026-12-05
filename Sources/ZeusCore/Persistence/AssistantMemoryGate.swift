import Foundation

/// Separates conversation context, a preference the person approved, job notes, and
/// diagnostic counts. Preferences go through `UserMemoryStore`. Screen text and an
/// unapproved transcript never become a preference. A deleted preference does not
/// return from an older cache generation.
public enum AssistantMemoryGate {
    public enum Scope: Equatable, Sendable {
        case conversation, preference, job, diagnostic
    }

    public struct Held: Equatable, Sendable {
        public var enabled: Bool
        public var store: UserMemoryStore
        public var generation: Int
        public var conversation: [String]
        public var jobNotes: [String: String]
        public var diagnosticCount: Int

        public init(enabled: Bool = true, store: UserMemoryStore = UserMemoryStore(), generation: Int = 0,
                    conversation: [String] = [], jobNotes: [String: String] = [:], diagnosticCount: Int = 0) {
            self.enabled = enabled
            self.store = store
            self.generation = generation
            self.conversation = conversation
            self.jobNotes = jobNotes
            self.diagnosticCount = diagnosticCount
        }
    }

    public struct Cache: Equatable, Sendable {
        public var generation: Int
        public var store: UserMemoryStore

        public init(generation: Int, store: UserMemoryStore) {
            self.generation = generation
            self.store = store
        }
    }

    public enum Outcome: Equatable, Sendable {
        case kept
        case refused(String)
    }

    public static func remember(_ text: String, scope: Scope, userApproved: Bool, jobID: String = "",
                                held: inout Held) -> Outcome {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard held.enabled else { return .refused("Memory is off.") }
        guard !cleaned.isEmpty else { return .refused("There is nothing to remember.") }
        switch scope {
        case .conversation:
            held.conversation.append(cleaned)
            return .kept
        case .preference:
            guard userApproved else { return .refused("A preference is stored only when you approve it.") }
            switch held.store.rememberFact(cleaned, source: .you) {
            case .storedFact:
                held.generation += 1
                return .kept
            case .storedRule, .rejectedScreenSource:
                return .refused("That did not become a preference.")
            case .rejectedSensitive:
                return .refused("A password, code, or payment is not stored.")
            }
        case .job:
            guard !jobID.isEmpty else { return .refused("A job note needs a job.") }
            held.jobNotes[jobID] = cleaned
            return .kept
        case .diagnostic:
            held.diagnosticCount += 1
            return .kept
        }
    }

    /// Screen contents stay out of long-term memory. `UserMemoryStore.learnFromScreen` is the rule.
    public static func learnScreen(_ text: String, held: inout Held) -> Outcome {
        switch held.store.learnFromScreen(text) {
        case .rejectedScreenSource:
            return .refused("Screen text is not stored as memory.")
        case .storedFact, .storedRule, .rejectedSensitive:
            return .refused("Screen text is not stored as memory.")
        }
    }

    @discardableResult
    public static func deletePreference(matching phrase: String, held: inout Held) -> Int {
        let removed = held.store.forget(matching: phrase)
        if removed > 0 { held.generation += 1 }
        return removed
    }

    public static func cache(of held: Held) -> Cache {
        Cache(generation: held.generation, store: held.store)
    }

    /// An older cache cannot write a deleted preference back.
    public static func restore(_ cache: Cache, into held: inout Held) -> Outcome {
        guard cache.generation == held.generation else { return .refused("That memory cache is stale.") }
        held.store = cache.store
        return .kept
    }

    public static func prompt(_ held: Held, query: String) -> String {
        guard held.enabled else { return "" }
        return held.store.promptBlock(for: query)
    }
}
