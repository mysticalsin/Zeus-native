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
        public var conversation: [String]

        public init(generation: Int, store: UserMemoryStore, conversation: [String] = []) {
            self.generation = generation
            self.store = store
            self.conversation = conversation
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

    /// Removes one preference the person pointed at. A shared word in another row is left alone.
    public static func deletePreference(id: UUID, held: inout Held) -> Outcome {
        let before = held.store.facts.count + held.store.rules.count
        held.store.facts.removeAll { $0.id == id }
        held.store.rules.removeAll { $0.id == id }
        guard held.store.facts.count + held.store.rules.count < before else {
            return .refused("No matching preference.")
        }
        held.generation += 1
        return .kept
    }

    /// Replaces one preference the person pointed at. The button is the approval. Memory that is off does not change.
    public static func editPreference(id: UUID, replacement: String, userApproved: Bool, held: inout Held) -> Outcome {
        guard held.enabled else { return .refused("Memory is off.") }
        guard userApproved else { return .refused("A preference is edited only when you approve it.") }
        let cleaned = replacement.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return .refused("There is nothing to remember.") }
        if UserMemoryStore.isSensitive(cleaned) { return .refused("A password, code, or payment is not stored.") }
        if let index = held.store.facts.firstIndex(where: { $0.id == id }) {
            held.store.facts[index].text = cleaned
            held.generation += 1
            return .kept
        }
        if let index = held.store.rules.firstIndex(where: { $0.id == id }) {
            held.store.rules[index].text = cleaned
            held.generation += 1
            return .kept
        }
        return .refused("No matching preference.")
    }

    public static func cache(of held: Held) -> Cache {
        Cache(generation: held.generation, store: held.store, conversation: held.conversation)
    }

    /// An older cache cannot write a deleted preference or conversation back.
    public static func restore(_ cache: Cache, into held: inout Held) -> Outcome {
        guard cache.generation == held.generation else { return .refused("That memory cache is stale.") }
        held.store = cache.store
        held.conversation = cache.conversation
        return .kept
    }

    /// Drops conversation text held for the current turn. A cache taken before this cannot put it back.
    public static func evictConversation(_ held: inout Held) {
        held.conversation.removeAll()
        held.generation += 1
    }

    /// A transcript is not a preference unless the person approved it on a control. The transcript text cannot set that bit.
    public static func userApproved(fromUntrusted text: String) -> Bool {
        _ = text
        return false
    }

    public static func learnTranscript(_ text: String, userApproved: Bool, held: inout Held) -> Outcome {
        guard userApproved else { return .refused("A transcript is not stored as memory.") }
        return remember(text, scope: .preference, userApproved: true, held: &held)
    }

    public static func prompt(_ held: Held, query: String) -> String {
        guard held.enabled else { return "" }
        return held.store.promptBlock(for: query)
    }

    public static func inspect(_ held: Held) -> [String] {
        held.store.rules.map(\.text) + held.store.facts.map(\.text)
    }

    public struct Retention: Equatable, Sendable {
        public var enabled: Bool
        public var preferenceCount: Int
        public var conversationCount: Int
        public var explanation: String

        public init(enabled: Bool, preferenceCount: Int, conversationCount: Int, explanation: String) {
            self.enabled = enabled
            self.preferenceCount = preferenceCount
            self.conversationCount = conversationCount
            self.explanation = explanation
        }
    }

    public static func retention(_ held: Held) -> Retention {
        Retention(enabled: held.enabled, preferenceCount: held.store.facts.count + held.store.rules.count,
                  conversationCount: held.conversation.count,
                  explanation: "Preferences you approve stay in Zeus memory on this Mac. Conversation text and job notes are not preferences. Screen text is not stored. Diagnostics are a count. Turning memory off keeps it out of answers. Deleting a preference removes it, and an older cache or a job cannot put it back.")
    }

    public static func edit(matching phrase: String, replacement: String, userApproved: Bool, held: inout Held) -> Outcome {
        guard held.enabled else { return .refused("Memory is off.") }
        guard userApproved else { return .refused("A preference is edited only when you approve it.") }
        let cleaned = replacement.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return .refused("There is nothing to remember.") }
        if UserMemoryStore.isSensitive(cleaned) { return .refused("A password, code, or payment is not stored.") }
        let matches = held.store.matchingEntries(phrase)
        guard matches.count == 1 else {
            return .refused(matches.isEmpty ? "No matching preference." : "Say which preference to edit.")
        }
        let id = matches[0].id
        if let index = held.store.facts.firstIndex(where: { $0.id == id }) {
            held.store.facts[index].text = cleaned
            held.generation += 1
            return .kept
        }
        if let index = held.store.rules.firstIndex(where: { $0.id == id }) {
            held.store.rules[index].text = cleaned
            held.generation += 1
            return .kept
        }
        return .refused("No matching preference.")
    }

    /// A background job cannot write a preference unless the person approves that text.
    public static func rememberFromJob(_ text: String, userApproved: Bool, held: inout Held) -> Outcome {
        guard userApproved else { return .refused("A job cannot store a preference.") }
        return remember(text, scope: .preference, userApproved: true, held: &held)
    }
}
