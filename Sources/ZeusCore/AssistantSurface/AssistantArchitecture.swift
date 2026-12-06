import Foundation

/// Seams from the product path. Playback clocks, scene protocol, and the policy ledger stay in their own modules.
/// These types are the missing conversation, input, context, model, speech, scene, overlay, memory, job, routine, and telemetry edges.

public struct AssistantConversationRecord: Equatable, Sendable {
    public var id: String
    public var revision: Int
    public var messages: [String]
    public var suggestions: [String]

    public init(id: String, revision: Int = 0, messages: [String] = [], suggestions: [String] = []) {
        self.id = id
        self.revision = revision
        self.messages = messages
        self.suggestions = suggestions
    }
}

public struct AssistantMemoryRecord: Equatable, Sendable {
    public enum Scope: String, Equatable, Sendable { case conversation, preference, job, diagnostic }
    public var scope: Scope
    public var key: String
    public var value: String

    public init(scope: Scope, key: String, value: String) {
        self.scope = scope
        self.key = key
        self.value = value
    }
}

public protocol AssistantConversationStoring: Sendable {
    func records() -> [AssistantConversationRecord]
    func save(_ record: AssistantConversationRecord) -> String?
}

public protocol AssistantSpeechInputProviding: Sendable {
    func transcribe(partial: String, final: String?) -> String
}

public protocol AssistantContextProviding: Sendable {
    func cursorHint() -> String?
}

public protocol AssistantModelProviding: Sendable {
    func reply(to prompt: String) -> AssistantModelReply
}

public struct AssistantModelReply: Equatable, Sendable {
    public var text: String
    public var partial: Bool
    public var speech: String?

    public init(text: String, partial: Bool, speech: String?) {
        self.text = text
        self.partial = partial
        self.speech = speech
    }
}

public protocol AssistantSpeechOutputProviding: Sendable {
    func synthesize(_ text: String) -> String?
}

public struct AssistantSceneObject: Equatable, Sendable {
    public var id: String
    public var revision: Int
    public var owner: String

    public init(id: String, revision: Int, owner: String) {
        self.id = id
        self.revision = revision
        self.owner = owner
    }
}

public enum AssistantSceneValidator {
    public static func admit(_ object: AssistantSceneObject) -> String? {
        if object.id.isEmpty || object.id.count > 64 { return "The scene object id is invalid." }
        if object.revision < 1 { return "The scene object revision is invalid." }
        if object.owner != "assistant" && object.owner != "user" { return "The scene object owner is invalid." }
        return nil
    }
}

public struct AssistantSceneReducer {
    public private(set) var objects: [AssistantSceneObject]

    public init(objects: [AssistantSceneObject] = []) { self.objects = objects }

    public mutating func upsert(_ object: AssistantSceneObject) -> String? {
        if let reason = AssistantSceneValidator.admit(object) { return reason }
        if let index = objects.firstIndex(where: { $0.id == object.id }) {
            guard object.revision == objects[index].revision + 1 else {
                return "That edit expected revision \(objects[index].revision + 1)."
            }
            if objects[index].owner == "user" && object.owner != "user" {
                return "A user edit takes precedence."
            }
            objects[index] = object
        } else {
            objects.append(object)
        }
        return nil
    }
}

public struct AssistantTelemetry: Equatable, Sendable {
    public static let categories: Set<String> = [
        "activation", "capture", "transcript", "plan", "audio", "cueLate", "frameDrop", "cancel", "failure", "asset",
    ]
    public private(set) var counts: [String: Int]

    public init(counts: [String: Int] = [:]) { self.counts = counts }

    /// Counts a category. Transcript text, audio, and screenshots are not accepted.
    public mutating func record(_ category: String) -> String? {
        guard Self.categories.contains(category) else {
            return "Telemetry accepts a category, not content."
        }
        counts[category, default: 0] += 1
        return nil
    }
}

public struct AssistantMemoryStore: Equatable, Sendable {
    public private(set) var enabled: Bool
    public private(set) var items: [AssistantMemoryRecord]
    private var generation: Int

    public init(enabled: Bool = true, items: [AssistantMemoryRecord] = [], generation: Int = 0) {
        self.enabled = enabled
        self.items = items
        self.generation = generation
    }

    public mutating func remember(_ record: AssistantMemoryRecord) -> String? {
        guard enabled else { return "Memory is off." }
        guard record.scope == .preference else { return "Only an approved preference is stored." }
        guard !record.key.isEmpty, record.key.count <= 64, record.value.count <= 280 else {
            return "That preference is empty or too long."
        }
        items.removeAll { $0.scope == .preference && $0.key == record.key }
        items.append(record)
        generation += 1
        return nil
    }

    public mutating func disable() {
        enabled = false
        generation += 1
    }

    public mutating func delete(key: String) {
        items.removeAll { $0.key == key }
        generation += 1
    }

    /// An older snapshot cannot put a deleted preference back.
    public mutating func restore(snapshot: AssistantMemoryStore) -> String? {
        guard snapshot.generation >= generation else {
            return "An older memory cache cannot restore deleted data."
        }
        self = snapshot
        return nil
    }
}

public final class AssistantConversationMemory: AssistantConversationStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var saved: [String: AssistantConversationRecord] = [:]
    public init() {}
    public func records() -> [AssistantConversationRecord] {
        lock.lock(); defer { lock.unlock() }
        return saved.values.sorted { $0.id < $1.id }
    }
    public func save(_ record: AssistantConversationRecord) -> String? {
        guard !record.id.isEmpty else { return "A conversation needs an id." }
        lock.lock(); saved[record.id] = record; lock.unlock()
        return nil
    }
}
