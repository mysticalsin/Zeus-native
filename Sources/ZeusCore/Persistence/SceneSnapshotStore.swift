import Foundation

/// Versioned scene snapshot, ordered event log, and user-edit conflict handling.
/// Raw audio and screenshots stay out unless `retainRawMedia` is explicitly set.
/// This store does not replace `ExplanationHistory`; it is the save, load, replay,
/// and conflict path for a guidance scene.
public enum SceneSnapshotStore {
    public static let currentSchema = 1
    public static let maxObjects = 64
    public static let maxEvents = 256
    public static let maxFieldLength = 500

    public struct Object: Equatable, Sendable, Codable {
        public var id: String
        public var revision: Int
        public var origin: String
        public var owner: String
        public var scope: String
        public var anchor: String
        public var fields: [String: String]
        public var userEdited: [String]

        public init(id: String, revision: Int, origin: String, owner: String, scope: String, anchor: String,
                    fields: [String: String] = [:], userEdited: [String] = []) {
            self.id = id
            self.revision = revision
            self.origin = origin
            self.owner = owner
            self.scope = scope
            self.anchor = anchor
            self.fields = fields
            self.userEdited = userEdited
        }
    }

    public struct Event: Equatable, Sendable, Codable {
        public var sequence: Int
        public var atMs: Int
        public var op: String
        public var objectID: String
        public var fields: [String: String]
        public var expectedRevision: Int?
        public var origin: String
        public var scope: String?

        public init(sequence: Int, atMs: Int, op: String, objectID: String, fields: [String: String] = [:],
                    expectedRevision: Int? = nil, origin: String, scope: String? = nil) {
            self.sequence = sequence
            self.atMs = atMs
            self.op = op
            self.objectID = objectID
            self.fields = fields
            self.expectedRevision = expectedRevision
            self.origin = origin
            self.scope = scope
        }
    }

    public struct Document: Equatable, Sendable, Codable {
        public var schemaVersion: Int
        public var sessionID: String
        public var objects: [Object]
        public var events: [Event]
        public var audioMetadataID: String?
        public var assetIDs: [String]
        public var retainRawMedia: Bool
        public var rawAudio: String?
        public var screenshot: String?
        public var undo: [[Object]]
        public var redo: [[Object]]

        public init(schemaVersion: Int = SceneSnapshotStore.currentSchema, sessionID: String, objects: [Object] = [],
                    events: [Event] = [], audioMetadataID: String? = nil, assetIDs: [String] = [],
                    retainRawMedia: Bool = false, rawAudio: String? = nil, screenshot: String? = nil,
                    undo: [[Object]] = [], redo: [[Object]] = []) {
            self.schemaVersion = schemaVersion
            self.sessionID = sessionID
            self.objects = objects
            self.events = events
            self.audioMetadataID = audioMetadataID
            self.assetIDs = assetIDs
            self.retainRawMedia = retainRawMedia
            self.rawAudio = rawAudio
            self.screenshot = screenshot
            self.undo = undo
            self.redo = redo
        }
    }

    public struct FileEnvelope: Equatable, Sendable, Codable {
        public var generation: Int
        public var document: Document

        public init(generation: Int, document: Document) {
            self.generation = generation
            self.document = document
        }
    }

    public enum ApplyResult: Equatable, Sendable {
        case applied(Document)
        case conflict(Document, preserved: [String], applied: [String])
        case rejected(String)
    }

    public enum StoreFailure: Equatable, Error, Sendable {
        case unreadable
        case incompatible
        case rawMediaRefused
        case conflict(expected: Int, found: Int)
        case failedToWrite
    }

    /// Who is applying the event. The event's own `origin` string is not authority:
    /// a model payload that says `user` does not become the owner and does not mark fields user-edited.
    public enum Actor: String, Sendable, Equatable {
        case user
        case model
    }

    public static func apply(_ event: Event, to document: Document, actor: Actor = .model) -> ApplyResult {
        var document = document
        var event = event
        event.origin = actor.rawValue
        guard document.schemaVersion == currentSchema else { return .rejected("This snapshot version cannot be edited.") }
        guard document.events.count < maxEvents, document.objects.count <= maxObjects else {
            return .rejected("The scene log is full.")
        }
        let nextSequence = (document.events.map(\.sequence).max() ?? 0) + 1
        guard event.sequence == nextSequence else { return .rejected("The event is out of order.") }
        guard event.atMs >= 0 else { return .rejected("The event time is not usable.") }
        guard validID(event.objectID) || event.op == "clearScope" else { return .rejected("The object id is not usable.") }
        for value in event.fields.values where value.count > maxFieldLength {
            return .rejected("A field is too long.")
        }
        switch event.op {
        case "upsert", "patch":
            return writeObject(event, document: &document)
        case "remove":
            guard let index = document.objects.firstIndex(where: { $0.id == event.objectID }) else {
                return .rejected("There is no object with that id.")
            }
            if let expected = event.expectedRevision, document.objects[index].revision != expected {
                return .rejected("The object changed. Reload it before removing it.")
            }
            if event.origin != "user", document.objects[index].owner == "user" {
                return .rejected("A model event cannot remove a user-owned object.")
            }
            pushUndo(&document)
            document.objects.remove(at: index)
            document.events.append(event)
            return .applied(document)
        case "clearScope":
            guard let scope = event.scope, !scope.isEmpty else { return .rejected("A clear needs a scope.") }
            let targets = document.objects.filter { $0.scope == scope }
            let trustedUser = event.origin == "user"
            if !trustedUser, !targets.isEmpty, targets.allSatisfy({ $0.owner == "user" }) {
                return .rejected("A model event cannot clear user-owned objects.")
            }
            pushUndo(&document)
            document.objects.removeAll { object in
                object.scope == scope && (trustedUser || object.owner != "user")
            }
            document.events.append(event)
            return .applied(document)
        default:
            return .rejected("That scene operation is not supported.")
        }
    }

    public static func replay(_ document: Document, through sequence: Int) -> ApplyResult {
        guard document.schemaVersion == currentSchema else { return .rejected("This snapshot version cannot be replayed.") }
        let ordered = document.events.filter { $0.sequence <= sequence }.sorted { $0.sequence < $1.sequence }
        var rebuilt = Document(sessionID: document.sessionID, audioMetadataID: document.audioMetadataID,
                               assetIDs: document.assetIDs, retainRawMedia: document.retainRawMedia)
        for event in ordered {
            // The log already carries the actor stamped at apply time. Replay must not
            // treat a stored user edit as a model write.
            let actor = Actor(rawValue: event.origin) ?? .model
            switch apply(event, to: rebuilt, actor: actor) {
            case .applied(let next), .conflict(let next, _, _):
                rebuilt = next
                rebuilt.undo = []
                rebuilt.redo = []
            case .rejected(let reason):
                return .rejected(reason)
            }
        }
        return .applied(rebuilt)
    }

    public enum Resolution: Equatable, Sendable {
        case keepUser
        case takeModel([String: String])
    }

    /// After a conflict, the person keeps their edits or explicitly takes the model fields.
    public static func resolve(_ document: Document, objectID: String, choice: Resolution) -> ApplyResult {
        guard let index = document.objects.firstIndex(where: { $0.id == objectID }) else {
            return .rejected("There is no object with that id.")
        }
        switch choice {
        case .keepUser:
            return .applied(document)
        case .takeModel(let fields):
            var document = document
            var object = document.objects[index]
            var changed = false
            for (key, value) in fields where object.userEdited.contains(key) {
                guard value.count <= maxFieldLength else { return .rejected("A field is too long.") }
                object.fields[key] = value
                object.userEdited.removeAll { $0 == key }
                changed = true
            }
            guard changed else { return .applied(document) }
            pushUndo(&document)
            object.revision += 1
            object.origin = "user"
            document.objects[index] = object
            return .applied(document)
        }
    }

    public static func undo(_ document: Document) -> Document? {
        guard let previous = document.undo.last else { return nil }
        var document = document
        document.redo.append(document.objects)
        document.undo.removeLast()
        document.objects = previous
        return document
    }

    public static func redo(_ document: Document) -> Document? {
        guard let next = document.redo.last else { return nil }
        var document = document
        document.undo.append(document.objects)
        document.redo.removeLast()
        document.objects = next
        return document
    }

    public static func encode(_ document: Document) -> Result<Data, StoreFailure> {
        if let failure = mediaFailure(document) { return .failure(failure) }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(document) else { return .failure(.failedToWrite) }
        return .success(data)
    }

    public static func decode(_ data: Data) -> Result<Document, StoreFailure> {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return .failure(.unreadable)
        }
        guard let version = object["schemaVersion"] as? Int else { return .failure(.incompatible) }
        let payload: [String: Any]
        if version == 0 {
            var migrated = object
            migrated["schemaVersion"] = currentSchema
            if migrated["events"] == nil { migrated["events"] = [] }
            if migrated["assetIDs"] == nil { migrated["assetIDs"] = [] }
            if migrated["retainRawMedia"] == nil { migrated["retainRawMedia"] = false }
            if migrated["undo"] == nil { migrated["undo"] = [] }
            if migrated["redo"] == nil { migrated["redo"] = [] }
            if migrated["objects"] == nil { migrated["objects"] = [] }
            payload = migrated
        } else if version == currentSchema {
            payload = object
        } else {
            return .failure(.incompatible)
        }
        guard JSONSerialization.isValidJSONObject(payload),
              let rewritten = try? JSONSerialization.data(withJSONObject: payload) else {
            return .failure(.unreadable)
        }
        guard let document = try? JSONDecoder().decode(Document.self, from: rewritten) else {
            return .failure(.incompatible)
        }
        if let failure = mediaFailure(document) { return .failure(failure) }
        return .success(document)
    }

    public static func load(from url: URL) -> Result<FileEnvelope, StoreFailure> {
        guard let data = try? Data(contentsOf: url) else { return .failure(.unreadable) }
        guard let envelope = try? JSONDecoder().decode(FileEnvelope.self, from: data) else {
            return .failure(.incompatible)
        }
        if let failure = mediaFailure(envelope.document) { return .failure(failure) }
        guard envelope.document.schemaVersion == currentSchema || envelope.document.schemaVersion == 0 else {
            return .failure(.incompatible)
        }
        return .success(envelope)
    }

    /// Writes the next generation. A file whose generation is not `expected` is left untouched.
    public static func save(_ document: Document, to url: URL, expecting expected: Int) -> Result<FileEnvelope, StoreFailure> {
        if let failure = mediaFailure(document) { return .failure(failure) }
        let found: Int
        if FileManager.default.fileExists(atPath: url.path) {
            switch load(from: url) {
            case .success(let envelope):
                found = envelope.generation
            case .failure(let failure):
                return .failure(failure)
            }
        } else {
            found = 0
        }
        guard found == expected else { return .failure(.conflict(expected: expected, found: found)) }
        let envelope = FileEnvelope(generation: expected + 1, document: document)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(envelope) else { return .failure(.failedToWrite) }
        guard GuidanceFile.write(data, to: url) else { return .failure(.failedToWrite) }
        return .success(envelope)
    }

    private static func writeObject(_ event: Event, document: inout Document) -> ApplyResult {
        if let index = document.objects.firstIndex(where: { $0.id == event.objectID }) {
            if let expected = event.expectedRevision, document.objects[index].revision != expected {
                return .rejected("The object changed. Reload it before editing it.")
            }
            var object = document.objects[index]
            var preserved: [String] = []
            var applied: [String] = []
            let userOwned = Set(object.userEdited)
            for (key, value) in event.fields.sorted(by: { $0.key < $1.key }) {
                if event.origin == "model", userOwned.contains(key) {
                    preserved.append(key)
                } else {
                    object.fields[key] = value
                    applied.append(key)
                    if event.origin == "user", !object.userEdited.contains(key) {
                        object.userEdited.append(key)
                    }
                }
            }
            if !applied.isEmpty {
                object.revision += 1
                object.origin = event.origin
                if event.origin == "user" { object.owner = "user" }
            }
            if applied.isEmpty, !preserved.isEmpty {
                document.events.append(event)
                return .conflict(document, preserved: preserved, applied: [])
            }
            pushUndo(&document)
            document.objects[index] = object
            document.events.append(event)
            if preserved.isEmpty { return .applied(document) }
            return .conflict(document, preserved: preserved, applied: applied)
        }
        guard event.op == "upsert" else { return .rejected("There is no object with that id.") }
        guard event.expectedRevision == nil || event.expectedRevision == 0 else {
            return .rejected("The object changed. Reload it before editing it.")
        }
        guard document.objects.count < maxObjects else { return .rejected("The scene is full.") }
        guard validID(event.objectID) else { return .rejected("The object id is not usable.") }
        pushUndo(&document)
        let userEdited = event.origin == "user" ? event.fields.keys.sorted() : []
        document.objects.append(Object(id: event.objectID, revision: 1, origin: event.origin, owner: event.origin,
                                        scope: event.scope ?? "turn", anchor: event.fields["anchor"] ?? "",
                                        fields: event.fields, userEdited: userEdited))
        document.events.append(event)
        return .applied(document)
    }

    private static func pushUndo(_ document: inout Document) {
        document.undo.append(document.objects)
        document.redo = []
    }

    private static func mediaFailure(_ document: Document) -> StoreFailure? {
        if !document.retainRawMedia, document.rawAudio != nil || document.screenshot != nil {
            return .rawMediaRefused
        }
        return nil
    }

    private static func validID(_ id: String) -> Bool {
        guard (1...80).contains(id.count) else { return false }
        return id.unicodeScalars.allSatisfy { character in
            CharacterSet.alphanumerics.contains(character) || character == "-" || character == "_"
        }
    }
}
