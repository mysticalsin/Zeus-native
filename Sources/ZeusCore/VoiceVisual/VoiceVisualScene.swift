import Foundation
#if canImport(Darwin)
import CoreFoundation
#endif

/// Versioned visual-scene contract for one Zeus turn (Tony t89u §10).
///
/// The model may propose objects and operations. It may not supply executable
/// code, a URL, a file path, a shader, or permission to click or send.
/// Timing on a cue is trusted only after a playback clock resolves it.
/// `ExplanationProtocol` remains the older drawing wire. This type is the
/// contract later overlay, fixture, and scheduler work extends. Kinds are a
/// closed list: add a case here rather than forking a second schema.
/// Freehand ink, sticky notes, and geometric strokes are cases on this list.
/// They share one scene with explain-draw marks. The transparent overlay host
/// reads that scene. This file does not open a window.
public enum VoiceVisualLimits {
    public static let version = 1
    public static let maxIdLength = 64
    public static let maxTextLength = 240
    public static let maxPoints = 64
    public static let maxValues = 32
    public static let maxOps = 16
    public static let maxObjects = 64
    public static let maxSequence = 4096
    public static let maxDurationMs = 10_000
    public static let maxStrokeWidthPt = 12.0
    public static let minStrokeWidthPt = 0.5
    public static let maxCornerRadiusPt = 80.0
    public static let maxEventBytes = 65_536
    /// How many sequences a receiver may hold before it must ask for a snapshot.
    public static let reorderCapacity = 4
}

public enum VoiceVisualFailure: Error, Equatable, Sendable {
    case unknownVersion
    case unknownType
    case unknownOperation
    case unknownKind
    case unknownField(String)
    case missingField(String)
    case nonfinite
    case outOfRange(String)
    case unauthorizedAsset
    case revisionConflict
    case userEditKept
    case sequenceGap
    case conflictingDuplicate
    case staleGeneration
    case staleIdentity
    case oversized(String)
    case invalidColor
    case executableContent
    case completed
}

public enum VoiceVisualProvenance {
    public static let all: Set<String> = ["userProvided", "onScreen", "example"]
}

public enum VoiceVisualOwner: String, Codable, Equatable, Sendable {
    case assistant
    case user
}

public enum VoiceVisualScope: String, Codable, Equatable, Sendable {
    case turn
    case persistent
}

public enum VoiceVisualKind: String, Codable, Equatable, Sendable, CaseIterable {
    case point, ring, frame, highlight, path, underline, arrow, connector
    case label, badge, pill, card, chart, image
    case box, sphere, cylinder, cone, plane
    /// User or assistant ink on the shared overlay. Points are normalized, origin top-left.
    case freehand
    /// A short note pinned to an anchor. Text is data, not a script or a URL.
    case sticky
    /// A closed or straight stroke. The `shape` field says which.
    case shape
}

public enum VoiceVisualShape: String, Codable, Equatable, Sendable, CaseIterable {
    case rectangle, ellipse, triangle, line
}

/// Normalized width and height, each in (0, 1]. Used by rectangle and ellipse strokes.
public struct VoiceVisualSize: Equatable, Sendable {
    public var width: Double
    public var height: Double
    public init(width: Double, height: Double) {
        self.width = width
        self.height = height
    }
}

public struct VoiceVisualPoint: Equatable, Sendable {
    public var u: Double
    public var v: Double
    public init(u: Double, v: Double) {
        self.u = u
        self.v = v
    }
}

public struct VoiceVisualAnchor: Equatable, Sendable {
    public enum Kind: String, Equatable, Sendable { case target, normalized }
    public var kind: Kind
    public var targetId: String?
    public var captureRevision: Int?
    public var u: Double?
    public var v: Double?
    public init(kind: Kind, targetId: String? = nil, captureRevision: Int? = nil, u: Double? = nil, v: Double? = nil) {
        self.kind = kind
        self.targetId = targetId
        self.captureRevision = captureRevision
        self.u = u
        self.v = v
    }
}

public struct VoiceVisualStyle: Equatable, Sendable {
    public var stroke: String
    public var strokeWidthPt: Double
    public var cornerRadiusPt: Double
    public var opacity: Double
    public init(stroke: String, strokeWidthPt: Double, cornerRadiusPt: Double, opacity: Double = 1) {
        self.stroke = stroke
        self.strokeWidthPt = strokeWidthPt
        self.cornerRadiusPt = cornerRadiusPt
        self.opacity = opacity
    }
}

public struct VoiceVisualTransform: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var z: Double
    public var rotation: Double
    public var scale: Double
    public init(x: Double, y: Double, z: Double = 0, rotation: Double = 0, scale: Double = 1) {
        self.x = x
        self.y = y
        self.z = z
        self.rotation = rotation
        self.scale = scale
    }
}

public struct VoiceVisualMotion: Equatable, Sendable {
    public var name: String
    public var durationMs: Int
    public var scale: Double?
    public init(name: String, durationMs: Int, scale: Double? = nil) {
        self.name = name
        self.durationMs = durationMs
        self.scale = scale
    }
}

public struct VoiceVisualObject: Equatable, Sendable {
    public var id: String
    public var revision: Int
    public var owner: VoiceVisualOwner
    public var scope: VoiceVisualScope
    public var kind: VoiceVisualKind
    public var anchor: VoiceVisualAnchor?
    public var style: VoiceVisualStyle?
    public var text: String?
    public var points: [VoiceVisualPoint]?
    public var values: [Double]?
    public var units: String?
    public var assetId: String?
    /// Chart data source. Required for `chart`. Never invented by the reducer.
    public var provenance: String?
    /// True when an image was generated rather than a documentary photo.
    public var generated: Bool
    public var transform: VoiceVisualTransform?
    public var zOrder: Int
    public var accessibleDescription: String
    public var motion: VoiceVisualMotion?
    /// Present only for `kind == .shape`.
    public var shape: VoiceVisualShape?
    /// Present only for a rectangle or ellipse stroke.
    public var size: VoiceVisualSize?
    /// Path-length or fade progress in 0...1. The model wire leaves this at 1.
    /// The cue bridge sets it from the playback clock.
    public var reveal: Double
    public init(id: String, revision: Int, owner: VoiceVisualOwner, scope: VoiceVisualScope, kind: VoiceVisualKind,
                anchor: VoiceVisualAnchor? = nil, style: VoiceVisualStyle? = nil, text: String? = nil,
                points: [VoiceVisualPoint]? = nil, values: [Double]? = nil, units: String? = nil,
                assetId: String? = nil, provenance: String? = nil, generated: Bool = false,
                transform: VoiceVisualTransform? = nil, zOrder: Int = 0,
                accessibleDescription: String, motion: VoiceVisualMotion? = nil,
                shape: VoiceVisualShape? = nil, size: VoiceVisualSize? = nil, reveal: Double = 1) {
        self.id = id
        self.revision = revision
        self.owner = owner
        self.scope = scope
        self.kind = kind
        self.anchor = anchor
        self.style = style
        self.text = text
        self.points = points
        self.values = values
        self.units = units
        self.assetId = assetId
        self.provenance = provenance
        self.generated = generated
        self.transform = transform
        self.zOrder = zOrder
        self.accessibleDescription = accessibleDescription
        self.motion = motion
        self.shape = shape
        self.size = size
        self.reveal = reveal
    }
}

public enum VoiceVisualOp: Equatable, Sendable {
    case upsert(VoiceVisualObject)
    case patch(id: String, expectedRevision: Int, text: String?, stroke: String?, strokeWidthPt: Double?, cornerRadiusPt: Double?, opacity: Double?)
    case remove(id: String, expectedRevision: Int)
    case clearScope(VoiceVisualScope)
    case reveal(objectId: String, durationMs: Int)
    case fade(objectId: String, durationMs: Int)
    case move(objectId: String, durationMs: Int)
    case rotate(objectId: String, durationMs: Int)
    case scale(objectId: String, durationMs: Int, factor: Double)
    case pulse(objectId: String, durationMs: Int)
}

public struct VoiceVisualCue: Equatable, Sendable {
    public var cueId: String
    /// Semantic phrase, such as "ramp-jump". Milliseconds come from the playback clock.
    public var phraseId: String?
    /// `turnAudioMs` is the only clock. `atMs` is trusted playback time, not a model guess.
    public var atMs: Int
    public var durationMs: Int
    public var ops: [VoiceVisualOp]
    public init(cueId: String, phraseId: String? = nil, atMs: Int, durationMs: Int, ops: [VoiceVisualOp]) {
        self.cueId = cueId
        self.phraseId = phraseId
        self.atMs = atMs
        self.durationMs = durationMs
        self.ops = ops
    }
}

public enum VoiceVisualEventType: String, Equatable, Sendable, CaseIterable {
    case turnStart, transcriptPartial, transcriptFinal, textSegment, visualPlan, groundedTarget
    case audioMetadata, audioReference, alignment, visualCue, assetStatus, approvalState
    case completion, cancellation, recoverableError
}

/// Typed payload. Model text and scene ops stay separate from trusted ids and from audio bytes.
public enum VoiceVisualPayload: Equatable, Sendable {
    case none
    case text(String, phraseId: String?)
    case groundedTarget(id: String, captureRevision: Int)
    case audioMetadata(phraseId: String, sampleRate: Int, sampleCount: Int)
    case audioReference(assetId: String)
    case alignment(phraseId: String, startSample: Int, sampleCount: Int)
    case cue(VoiceVisualCue)
    case assetStatus(assetId: String, status: String)
    case approval(state: String)
    case error(code: String)
}

/// Schema rules for version 1. Credentials are not part of the event.
public enum VoiceVisualSchema {
    public static let version = VoiceVisualLimits.version
    public static let clock = "turnAudioMs"
    public static let audioEncoding = "pcm-s16le-mono"
    public static let credentialsInAppBundle = false
    /// A different version fails closed. This wire is not a rewrite of `ExplanationProtocol`.
    public static let migration = "reject-unknown-version"
    public static let transport = "in-process JSON, or the existing explanation stream. Audio bytes stay behind an asset id."
    public static let approvalStates: Set<String> = ["proposed", "awaitingApproval", "denied", "expired", "failed", "outcomeUnknown"]
    public static let assetStates: Set<String> = ["ready", "failed", "placeholder"]
    public static let errorCodes: Set<String> = ["schema", "provider", "permission", "asset", "clock"]
}

public struct VoiceVisualEvent: Equatable, Sendable {
    public var version: Int
    public var sessionId: String
    public var turnId: String
    public var generationId: String
    public var sequence: Int
    public var type: VoiceVisualEventType
    public var payload: VoiceVisualPayload
    public var cue: VoiceVisualCue? {
        if case .cue(let cue) = payload { return cue }
        return nil
    }
    public init(version: Int = VoiceVisualLimits.version, sessionId: String, turnId: String, generationId: String,
                sequence: Int, type: VoiceVisualEventType, payload: VoiceVisualPayload = .none) {
        self.version = version
        self.sessionId = sessionId
        self.turnId = turnId
        self.generationId = generationId
        self.sequence = sequence
        self.type = type
        self.payload = payload
    }
}

public struct VoiceVisualScene: Equatable, Sendable {
    public var sessionId: String
    public var turnId: String
    public var generationId: String
    public var objects: [String: VoiceVisualObject]
    public var nextSequence: Int
    public var cancelled: Bool
    public var completed: Bool
    /// Events already accepted, in sequence order. An identical retry is inert.
    public var applied: [VoiceVisualEvent]
    public init(sessionId: String, turnId: String, generationId: String, nextSequence: Int = 0) {
        self.sessionId = sessionId
        self.turnId = turnId
        self.generationId = generationId
        self.objects = [:]
        self.nextSequence = nextSequence
        self.cancelled = false
        self.completed = false
        self.applied = []
    }
}

public enum VoiceVisualSceneReducer {
    /// Returns the next scene. A thrown error leaves the caller's scene untouched.
    public static func apply(_ event: VoiceVisualEvent, to scene: VoiceVisualScene) throws -> VoiceVisualScene {
        var next = scene
        try next.consume(event)
        return next
    }

    /// Writes one user whiteboard stroke. The model wire cannot call this.
    /// An assistant object with the same id is replaced. A user object stays
    /// unless `object.revision` is exactly one past the stored revision.
    /// Turn cancellation does not block a later user stroke.
    public static func applyUserStroke(_ object: VoiceVisualObject, to scene: VoiceVisualScene) throws -> VoiceVisualScene {
        try checkedWhiteboard(object)
        guard object.owner == .user else { throw VoiceVisualFailure.outOfRange("owner") }
        guard object.reveal.isFinite, object.reveal >= 0, object.reveal <= 1 else {
            throw VoiceVisualFailure.outOfRange("reveal")
        }
        var next = scene
        if let existing = scene.objects[object.id] {
            guard object.revision == existing.revision + 1 else { throw VoiceVisualFailure.revisionConflict }
        } else {
            guard object.revision == 1 else { throw VoiceVisualFailure.revisionConflict }
            guard scene.objects.count < VoiceVisualLimits.maxObjects else { throw VoiceVisualFailure.oversized("objects") }
        }
        next.objects[object.id] = object
        return next
    }

    /// Sets stroke progress on one assistant whiteboard object. This is presentation
    /// state from the playback clock. It does not bump the revision and it does not
    /// touch a user-owned object.
    public static func setReveal(_ reveal: Double, of id: String, in scene: VoiceVisualScene) throws -> VoiceVisualScene {
        guard reveal.isFinite, reveal >= 0, reveal <= 1 else { throw VoiceVisualFailure.outOfRange("reveal") }
        guard var object = scene.objects[id] else { throw VoiceVisualFailure.missingField(id) }
        guard object.owner != .user else { throw VoiceVisualFailure.userEditKept }
        guard object.kind == .freehand || object.kind == .sticky || object.kind == .shape else {
            throw VoiceVisualFailure.unknownKind
        }
        object.reveal = reveal
        var next = scene
        next.objects[id] = object
        return next
    }

    private static func checkedWhiteboard(_ object: VoiceVisualObject) throws {
        guard object.kind == .freehand || object.kind == .sticky || object.kind == .shape else {
            throw VoiceVisualFailure.unknownKind
        }
        _ = try VoiceVisualDecoder.event(from: VoiceVisualEncoder.probeJSON(object))
    }
}

extension VoiceVisualScene {
    fileprivate mutating func consume(_ event: VoiceVisualEvent) throws {
        guard event.version == VoiceVisualLimits.version else { throw VoiceVisualFailure.unknownVersion }
        guard event.sessionId == sessionId, event.turnId == turnId else { throw VoiceVisualFailure.staleIdentity }
        guard event.generationId == generationId else { throw VoiceVisualFailure.staleGeneration }
        guard event.sequence >= 0, event.sequence <= VoiceVisualLimits.maxSequence else {
            throw VoiceVisualFailure.outOfRange("seq")
        }
        if event.sequence < nextSequence {
            guard applied.indices.contains(event.sequence), applied[event.sequence] == event else {
                throw VoiceVisualFailure.conflictingDuplicate
            }
            return
        }
        if cancelled || completed { throw VoiceVisualFailure.completed }
        guard event.sequence == nextSequence else { throw VoiceVisualFailure.sequenceGap }
        switch event.type {
        case .visualCue:
            guard let cue = event.cue else { throw VoiceVisualFailure.missingField("payload") }
            try apply(cue)
        case .cancellation:
            objects = objects.filter { $0.value.scope != .turn || $0.value.owner == .user }
            cancelled = true
        case .completion:
            completed = true
        case .turnStart, .transcriptPartial, .transcriptFinal, .textSegment, .visualPlan, .groundedTarget,
             .audioMetadata, .audioReference, .alignment, .assetStatus, .approvalState, .recoverableError:
            break
        }
        applied.append(event)
        nextSequence += 1
    }

    private mutating func apply(_ cue: VoiceVisualCue) throws {
        for op in cue.ops {
            switch op {
            case .upsert(let object):
                try upsert(object)
            case .patch(let id, let expected, let text, let stroke, let width, let radius, let opacity):
                try patch(id: id, expectedRevision: expected, text: text, stroke: stroke, strokeWidthPt: width, cornerRadiusPt: radius, opacity: opacity)
            case .remove(let id, let expected):
                try remove(id: id, expectedRevision: expected)
            case .clearScope(let scope):
                objects = objects.filter { $0.value.scope != scope || $0.value.owner == .user }
            case .reveal(let id, let duration):
                try motion(id: id, name: "reveal", durationMs: duration, factor: nil)
            case .fade(let id, let duration):
                try motion(id: id, name: "fade", durationMs: duration, factor: nil)
            case .move(let id, let duration):
                try motion(id: id, name: "move", durationMs: duration, factor: nil)
            case .rotate(let id, let duration):
                try motion(id: id, name: "rotate", durationMs: duration, factor: nil)
            case .scale(let id, let duration, let factor):
                try motion(id: id, name: "scale", durationMs: duration, factor: factor)
            case .pulse(let id, let duration):
                try motion(id: id, name: "pulse", durationMs: duration, factor: nil)
            }
        }
    }

    /// A cue is an assistant write. Trusting `owner` from the wire would mint
    /// `user` on freehand, sticky, and shape, and clear/cancel keep those marks.
    /// The stored owner stays the writer. A local user stroke uses `applyUserStroke`.
    private mutating func upsert(_ object: VoiceVisualObject) throws {
        guard object.owner == .assistant else { throw VoiceVisualFailure.outOfRange("owner") }
        if let existing = objects[object.id] {
            if existing.owner == .user { throw VoiceVisualFailure.userEditKept }
            guard object.revision == existing.revision + 1 else { throw VoiceVisualFailure.revisionConflict }
        } else {
            guard object.revision == 1 else { throw VoiceVisualFailure.revisionConflict }
            guard objects.count < VoiceVisualLimits.maxObjects else { throw VoiceVisualFailure.oversized("objects") }
        }
        var stored = object
        stored.owner = .assistant
        objects[object.id] = stored
    }

    private mutating func patch(id: String, expectedRevision: Int, text: String?, stroke: String?, strokeWidthPt: Double?, cornerRadiusPt: Double?, opacity: Double?) throws {
        guard var object = objects[id] else { throw VoiceVisualFailure.missingField(id) }
        if object.owner == .user { throw VoiceVisualFailure.userEditKept }
        guard object.revision == expectedRevision else { throw VoiceVisualFailure.revisionConflict }
        if let text { object.text = text }
        if stroke != nil || strokeWidthPt != nil || cornerRadiusPt != nil || opacity != nil {
            var style = object.style ?? VoiceVisualStyle(stroke: "#000000", strokeWidthPt: 2, cornerRadiusPt: 0)
            if let stroke { style.stroke = stroke }
            if let strokeWidthPt { style.strokeWidthPt = strokeWidthPt }
            if let cornerRadiusPt { style.cornerRadiusPt = cornerRadiusPt }
            if let opacity { style.opacity = opacity }
            object.style = style
        }
        object.revision += 1
        objects[id] = object
    }

    private mutating func remove(id: String, expectedRevision: Int) throws {
        guard let object = objects[id] else { throw VoiceVisualFailure.missingField(id) }
        if object.owner == .user { throw VoiceVisualFailure.userEditKept }
        guard object.revision == expectedRevision else { throw VoiceVisualFailure.revisionConflict }
        objects[id] = nil
    }

    private mutating func motion(id: String, name: String, durationMs: Int, factor: Double?) throws {
        guard var object = objects[id] else { throw VoiceVisualFailure.missingField(id) }
        if object.owner == .user { throw VoiceVisualFailure.userEditKept }
        object.motion = VoiceVisualMotion(name: name, durationMs: durationMs, scale: factor)
        objects[id] = object
    }
}

/// A scene asset id is a file name, not a path. `..`, a trailing dot, a slash, or a dot or
/// slash written with a lookalike character is refused. A single dot inside the name stays.
public enum VoiceVisualAssetId {
    public static func admits(_ raw: String) -> Bool {
        let folded = fold(raw)
        guard folded == raw else { return false }
        guard raw.range(of: #"^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$"#, options: .regularExpression) != nil else {
            return false
        }
        if raw.contains("..") || raw.hasSuffix(".") { return false }
        return true
    }

    /// Map fullwidth and other dot and slash lookalikes onto ASCII so they cannot spell `..` or a separator.
    static func fold(_ raw: String) -> String {
        var out = ""
        for scalar in raw.unicodeScalars {
            switch scalar.value {
            case 0xFF0E, 0x2024, 0xFE52, 0x3002:
                out.append(".")
            case 0xFF0F, 0x2215, 0x2044, 0x29F8, 0xFF3C:
                out.append("/")
            default:
                out.append(String(scalar))
            }
        }
        return out
    }
}

public enum VoiceVisualDecoder {
    public static func event(from json: String) throws -> VoiceVisualEvent {
        let data = Data(json.utf8)
        guard data.count <= VoiceVisualLimits.maxEventBytes else { throw VoiceVisualFailure.oversized("event") }
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw VoiceVisualFailure.missingField("event")
        }
        try allow(root, keys: ["v", "sessionId", "turnId", "generationId", "seq", "type", "payload"])
        let version = try integer(root["v"], name: "v")
        guard version == VoiceVisualLimits.version else { throw VoiceVisualFailure.unknownVersion }
        let sessionId = try identifier(root["sessionId"], name: "sessionId")
        let turnId = try identifier(root["turnId"], name: "turnId")
        let generationId = try identifier(root["generationId"], name: "generationId")
        let sequence = try integer(root["seq"], name: "seq")
        guard (0...VoiceVisualLimits.maxSequence).contains(sequence) else { throw VoiceVisualFailure.outOfRange("seq") }
        guard let typeName = root["type"] as? String, let type = VoiceVisualEventType(rawValue: typeName) else {
            throw VoiceVisualFailure.unknownType
        }
        let payload = root["payload"] as? [String: Any] ?? [:]
        if root["payload"] != nil, !(root["payload"] is [String: Any]) { throw VoiceVisualFailure.missingField("payload") }
        let body = try decodePayload(type, payload)
        return VoiceVisualEvent(version: version, sessionId: sessionId, turnId: turnId, generationId: generationId,
                                 sequence: sequence, type: type, payload: body)
    }

    private static func decodePayload(_ type: VoiceVisualEventType, _ payload: [String: Any]) throws -> VoiceVisualPayload {
        switch type {
        case .turnStart, .completion:
            try allow(payload, keys: [])
            return .none
        case .transcriptPartial, .transcriptFinal:
            try allow(payload, keys: ["text"])
            return .text(try boundedText(payload["text"], name: "text"), phraseId: nil)
        case .textSegment, .visualPlan:
            try allow(payload, keys: ["text", "phraseId"])
            return .text(try boundedText(payload["text"], name: "text"), phraseId: try optionalIdentifier(payload["phraseId"], name: "phraseId"))
        case .groundedTarget:
            try allow(payload, keys: ["targetId", "captureRevision"])
            let revision = try integer(payload["captureRevision"], name: "captureRevision")
            guard revision >= 0 else { throw VoiceVisualFailure.outOfRange("captureRevision") }
            return .groundedTarget(id: try identifier(payload["targetId"], name: "targetId"), captureRevision: revision)
        case .audioMetadata:
            try allow(payload, keys: ["phraseId", "sampleRate", "sampleCount"])
            let rate = try integer(payload["sampleRate"], name: "sampleRate")
            let count = try integer(payload["sampleCount"], name: "sampleCount")
            guard (8_000...96_000).contains(rate), count > 0 else { throw VoiceVisualFailure.outOfRange("sampleRate") }
            return .audioMetadata(phraseId: try identifier(payload["phraseId"], name: "phraseId"), sampleRate: rate, sampleCount: count)
        case .audioReference:
            try allow(payload, keys: ["assetId"])
            return .audioReference(assetId: try asset(payload["assetId"]))
        case .alignment:
            try allow(payload, keys: ["phraseId", "startSample", "sampleCount"])
            let start = try integer(payload["startSample"], name: "startSample")
            let count = try integer(payload["sampleCount"], name: "sampleCount")
            guard start >= 0, count > 0 else { throw VoiceVisualFailure.outOfRange("sampleCount") }
            return .alignment(phraseId: try identifier(payload["phraseId"], name: "phraseId"), startSample: start, sampleCount: count)
        case .visualCue:
            return .cue(try decodeCue(payload))
        case .assetStatus:
            try allow(payload, keys: ["assetId", "status"])
            let status = try identifier(payload["status"], name: "status")
            guard VoiceVisualSchema.assetStates.contains(status) else { throw VoiceVisualFailure.outOfRange("status") }
            return .assetStatus(assetId: try asset(payload["assetId"]), status: status)
        case .approvalState:
            try allow(payload, keys: ["state"])
            let state = try identifier(payload["state"], name: "state")
            guard VoiceVisualSchema.approvalStates.contains(state) else { throw VoiceVisualFailure.outOfRange("state") }
            return .approval(state: state)
        case .cancellation:
            try allow(payload, keys: ["reason"])
            if payload["reason"] == nil { return .none }
            return .text(try boundedText(payload["reason"], name: "reason"), phraseId: nil)
        case .recoverableError:
            try allow(payload, keys: ["code"])
            let code = try identifier(payload["code"], name: "code")
            guard VoiceVisualSchema.errorCodes.contains(code) else { throw VoiceVisualFailure.outOfRange("code") }
            return .error(code: code)
        }
    }

    private static func asset(_ value: Any?) throws -> String {
        guard let raw = try optionalAsset(value) else { throw VoiceVisualFailure.unauthorizedAsset }
        return raw
    }

    private static func decodeCue(_ payload: [String: Any]) throws -> VoiceVisualCue {
        try allow(payload, keys: ["cueId", "phraseId", "clock", "atMs", "durationMs", "ops"])
        let cueId = try identifier(payload["cueId"], name: "cueId")
        let phraseId = try optionalIdentifier(payload["phraseId"], name: "phraseId")
        guard (payload["clock"] as? String) == "turnAudioMs" else { throw VoiceVisualFailure.outOfRange("clock") }
        let atMs = try integer(payload["atMs"], name: "atMs")
        let durationMs = try integer(payload["durationMs"], name: "durationMs")
        guard atMs >= 0, (0...VoiceVisualLimits.maxDurationMs).contains(durationMs) else {
            throw VoiceVisualFailure.outOfRange("durationMs")
        }
        guard let rawOps = payload["ops"] as? [Any], rawOps.count <= VoiceVisualLimits.maxOps else {
            throw VoiceVisualFailure.oversized("ops")
        }
        let ops = try rawOps.map { raw -> VoiceVisualOp in
            guard let object = raw as? [String: Any] else { throw VoiceVisualFailure.missingField("op") }
            return try decodeOp(object)
        }
        return VoiceVisualCue(cueId: cueId, phraseId: phraseId, atMs: atMs, durationMs: durationMs, ops: ops)
    }

    private static func decodeOp(_ object: [String: Any]) throws -> VoiceVisualOp {
        guard let name = object["op"] as? String else { throw VoiceVisualFailure.missingField("op") }
        switch name {
        case "upsert":
            try allow(object, keys: ["op", "object"])
            guard let body = object["object"] as? [String: Any] else { throw VoiceVisualFailure.missingField("object") }
            return .upsert(try decodeObject(body))
        case "patch":
            try allow(object, keys: ["op", "id", "expectedRevision", "text", "stroke", "strokeWidthPt", "cornerRadiusPt", "opacity"])
            let id = try identifier(object["id"], name: "id")
            let expected = try integer(object["expectedRevision"], name: "expectedRevision")
            let text = try optionalText(object["text"])
            let stroke = try optionalColor(object["stroke"])
            let width = try optionalUnit(object["strokeWidthPt"], name: "strokeWidthPt", min: VoiceVisualLimits.minStrokeWidthPt, max: VoiceVisualLimits.maxStrokeWidthPt)
            let radius = try optionalUnit(object["cornerRadiusPt"], name: "cornerRadiusPt", min: 0, max: VoiceVisualLimits.maxCornerRadiusPt)
            let opacity = try optionalUnit(object["opacity"], name: "opacity", min: 0, max: 1)
            guard text != nil || stroke != nil || width != nil || radius != nil || opacity != nil else {
                throw VoiceVisualFailure.missingField("patch")
            }
            return .patch(id: id, expectedRevision: expected, text: text, stroke: stroke, strokeWidthPt: width, cornerRadiusPt: radius, opacity: opacity)
        case "remove":
            try allow(object, keys: ["op", "id", "expectedRevision"])
            return .remove(id: try identifier(object["id"], name: "id"), expectedRevision: try integer(object["expectedRevision"], name: "expectedRevision"))
        case "clearScope":
            try allow(object, keys: ["op", "scope"])
            guard let raw = object["scope"] as? String, let scope = VoiceVisualScope(rawValue: raw) else {
                throw VoiceVisualFailure.outOfRange("scope")
            }
            return .clearScope(scope)
        case "reveal", "fade", "move", "rotate", "pulse":
            try allow(object, keys: ["op", "objectId", "durationMs"])
            let id = try identifier(object["objectId"], name: "objectId")
            let duration = try duration(object["durationMs"])
            switch name {
            case "reveal": return .reveal(objectId: id, durationMs: duration)
            case "fade": return .fade(objectId: id, durationMs: duration)
            case "move": return .move(objectId: id, durationMs: duration)
            case "rotate": return .rotate(objectId: id, durationMs: duration)
            default: return .pulse(objectId: id, durationMs: duration)
            }
        case "scale":
            try allow(object, keys: ["op", "objectId", "durationMs", "factor"])
            return .scale(objectId: try identifier(object["objectId"], name: "objectId"),
                          durationMs: try duration(object["durationMs"]),
                          factor: try unit(object["factor"], name: "factor", min: 0.05, max: 8))
        default:
            throw VoiceVisualFailure.unknownOperation
        }
    }

    private static func decodeObject(_ body: [String: Any]) throws -> VoiceVisualObject {
        try allow(body, keys: ["id", "revision", "owner", "scope", "kind", "anchor", "style", "text", "points", "values", "units", "assetId", "provenance", "generated", "transform", "zOrder", "accessibleDescription", "shape", "size"])
        let id = try identifier(body["id"], name: "id")
        let revision = try integer(body["revision"], name: "revision")
        guard revision >= 1 else { throw VoiceVisualFailure.revisionConflict }
        // Parsed so a snapshot and a local probe can still name a user stroke.
        // A visualCue does not store this value: `upsert` requires assistant and
        // writes assistant, so a wire `owner: user` cannot mint a sticky mark.
        guard let ownerName = body["owner"] as? String, let owner = VoiceVisualOwner(rawValue: ownerName) else {
            throw VoiceVisualFailure.outOfRange("owner")
        }
        guard let scopeName = body["scope"] as? String, let scope = VoiceVisualScope(rawValue: scopeName) else {
            throw VoiceVisualFailure.outOfRange("scope")
        }
        guard let kindName = body["kind"] as? String, let kind = VoiceVisualKind(rawValue: kindName) else {
            throw VoiceVisualFailure.unknownKind
        }
        let anchor = try optionalAnchor(body["anchor"])
        let style = try optionalStyle(body["style"])
        let text = try optionalText(body["text"])
        let points = try optionalPoints(body["points"])
        let values = try optionalValues(body["values"])
        let units = try optionalText(body["units"])
        let assetId = try optionalAsset(body["assetId"])
        let provenance = try optionalToken(body["provenance"], allowed: VoiceVisualProvenance.all, name: "provenance")
        let generated = try optionalBool(body["generated"], name: "generated") ?? false
        let transform = try optionalTransform(body["transform"])
        let zOrder = body["zOrder"] == nil ? 0 : try integer(body["zOrder"], name: "zOrder")
        guard (-100...100).contains(zOrder) else { throw VoiceVisualFailure.outOfRange("zOrder") }
        let accessible = try optionalText(body["accessibleDescription"]) ?? "\(kind.rawValue) \(id)"
        let shape = try optionalShape(body["shape"])
        let size = try optionalSize(body["size"])
        try validateKind(kind, anchor: anchor, text: text, points: points, values: values, units: units, assetId: assetId, provenance: provenance, transform: transform, shape: shape, size: size, style: style)
        return VoiceVisualObject(id: id, revision: revision, owner: owner, scope: scope, kind: kind, anchor: anchor, style: style,
                                  text: text, points: points, values: values, units: units, assetId: assetId, provenance: provenance,
                                  generated: generated, transform: transform, zOrder: zOrder, accessibleDescription: accessible,
                                  shape: shape, size: size)
    }

    public static let chartProvenance = VoiceVisualProvenance.all

    private static func validateKind(_ kind: VoiceVisualKind, anchor: VoiceVisualAnchor?, text: String?, points: [VoiceVisualPoint]?, values: [Double]?, units: String?, assetId: String?, provenance: String?, transform: VoiceVisualTransform?, shape: VoiceVisualShape?, size: VoiceVisualSize?, style: VoiceVisualStyle?) throws {
        if kind != .shape, shape != nil { throw VoiceVisualFailure.outOfRange("shape") }
        if kind != .shape, size != nil { throw VoiceVisualFailure.outOfRange("size") }
        switch kind {
        case .point, .ring, .frame, .highlight:
            guard anchor != nil else { throw VoiceVisualFailure.missingField("anchor") }
        case .label, .badge, .pill:
            guard anchor != nil else { throw VoiceVisualFailure.missingField("anchor") }
            guard text != nil else { throw VoiceVisualFailure.missingField("text") }
        case .path, .underline:
            guard let points, points.count >= 2 else { throw VoiceVisualFailure.missingField("points") }
        case .arrow, .connector:
            guard let points, points.count == 2 else { throw VoiceVisualFailure.missingField("points") }
        case .card:
            guard text != nil else { throw VoiceVisualFailure.missingField("text") }
        case .chart:
            guard let values, !values.isEmpty, units != nil else { throw VoiceVisualFailure.missingField("values") }
            guard let provenance, VoiceVisualProvenance.all.contains(provenance) else {
                throw VoiceVisualFailure.missingField("provenance")
            }
        case .image:
            guard assetId != nil else { throw VoiceVisualFailure.unauthorizedAsset }
        case .box, .sphere, .cylinder, .cone, .plane:
            guard transform != nil else { throw VoiceVisualFailure.missingField("transform") }
        case .freehand:
            guard style != nil else { throw VoiceVisualFailure.missingField("style") }
            guard text == nil, values == nil, assetId == nil, transform == nil else {
                throw VoiceVisualFailure.outOfRange("freehand")
            }
            try requireStroke(points, minimum: 2)
        case .sticky:
            guard anchor != nil else { throw VoiceVisualFailure.missingField("anchor") }
            guard text != nil else { throw VoiceVisualFailure.missingField("text") }
            guard points == nil, values == nil, assetId == nil, transform == nil else {
                throw VoiceVisualFailure.outOfRange("sticky")
            }
        case .shape:
            guard style != nil else { throw VoiceVisualFailure.missingField("style") }
            guard text == nil, values == nil, assetId == nil, transform == nil else {
                throw VoiceVisualFailure.outOfRange("shape")
            }
            guard let shape else { throw VoiceVisualFailure.missingField("shape") }
            switch shape {
            case .rectangle, .ellipse:
                guard anchor != nil else { throw VoiceVisualFailure.missingField("anchor") }
                guard let size, size.width > 0, size.height > 0 else { throw VoiceVisualFailure.missingField("size") }
                guard points == nil else { throw VoiceVisualFailure.outOfRange("points") }
            case .triangle:
                try requireStroke(points, minimum: 3, exact: 3)
                guard size == nil else { throw VoiceVisualFailure.outOfRange("size") }
                guard let points, triangleArea(points) != 0 else { throw VoiceVisualFailure.outOfRange("points") }
            case .line:
                try requireStroke(points, minimum: 2, exact: 2)
                guard size == nil else { throw VoiceVisualFailure.outOfRange("size") }
            }
        }
    }

    private static func requireStroke(_ points: [VoiceVisualPoint]?, minimum: Int, exact: Int? = nil) throws {
        guard let points else { throw VoiceVisualFailure.missingField("points") }
        if let exact {
            guard points.count == exact else { throw VoiceVisualFailure.outOfRange("points") }
        } else {
            guard points.count >= minimum else { throw VoiceVisualFailure.missingField("points") }
        }
        guard zip(points, points.dropFirst()).contains(where: { $0 != $1 }) else {
            throw VoiceVisualFailure.outOfRange("points")
        }
    }

    /// Twice the signed area. Zero means the three points are collinear.
    private static func triangleArea(_ points: [VoiceVisualPoint]) -> Double {
        let a = points[0], b = points[1], c = points[2]
        return (b.u - a.u) * (c.v - a.v) - (b.v - a.v) * (c.u - a.u)
    }

    private static func optionalShape(_ value: Any?) throws -> VoiceVisualShape? {
        guard let value else { return nil }
        guard let raw = value as? String, let shape = VoiceVisualShape(rawValue: raw) else {
            throw VoiceVisualFailure.outOfRange("shape")
        }
        return shape
    }

    private static func optionalSize(_ value: Any?) throws -> VoiceVisualSize? {
        guard let value else { return nil }
        guard let body = value as? [String: Any] else { throw VoiceVisualFailure.missingField("size") }
        try allow(body, keys: ["width", "height"])
        let width = try unit(body["width"], name: "width", min: 0, max: 1)
        let height = try unit(body["height"], name: "height", min: 0, max: 1)
        guard width > 0, height > 0 else { throw VoiceVisualFailure.outOfRange("size") }
        return VoiceVisualSize(width: width, height: height)
    }

    private static func optionalAnchor(_ value: Any?) throws -> VoiceVisualAnchor? {
        guard let value else { return nil }
        guard let body = value as? [String: Any] else { throw VoiceVisualFailure.missingField("anchor") }
        try allow(body, keys: ["kind", "targetId", "captureRevision", "u", "v"])
        guard let kindName = body["kind"] as? String else { throw VoiceVisualFailure.missingField("anchor.kind") }
        switch kindName {
        case "target":
            let targetId = try identifier(body["targetId"], name: "targetId")
            let revision = try integer(body["captureRevision"], name: "captureRevision")
            guard revision >= 0 else { throw VoiceVisualFailure.outOfRange("captureRevision") }
            return VoiceVisualAnchor(kind: .target, targetId: targetId, captureRevision: revision)
        case "normalized":
            let u = try unit(body["u"], name: "u", min: 0, max: 1)
            let v = try unit(body["v"], name: "v", min: 0, max: 1)
            return VoiceVisualAnchor(kind: .normalized, u: u, v: v)
        default:
            throw VoiceVisualFailure.unknownKind
        }
    }

    private static func optionalStyle(_ value: Any?) throws -> VoiceVisualStyle? {
        guard let value else { return nil }
        guard let body = value as? [String: Any] else { throw VoiceVisualFailure.missingField("style") }
        try allow(body, keys: ["stroke", "strokeWidthPt", "cornerRadiusPt", "opacity"])
        let stroke = try color(body["stroke"])
        let width = try unit(body["strokeWidthPt"], name: "strokeWidthPt", min: VoiceVisualLimits.minStrokeWidthPt, max: VoiceVisualLimits.maxStrokeWidthPt)
        let radius = try unit(body["cornerRadiusPt"], name: "cornerRadiusPt", min: 0, max: VoiceVisualLimits.maxCornerRadiusPt)
        let opacity = body["opacity"] == nil ? 1 : try unit(body["opacity"], name: "opacity", min: 0, max: 1)
        return VoiceVisualStyle(stroke: stroke, strokeWidthPt: width, cornerRadiusPt: radius, opacity: opacity)
    }

    private static func optionalPoints(_ value: Any?) throws -> [VoiceVisualPoint]? {
        guard let value else { return nil }
        guard let raw = value as? [Any], raw.count <= VoiceVisualLimits.maxPoints else { throw VoiceVisualFailure.oversized("points") }
        return try raw.map { item in
            guard let pair = item as? [String: Any] else { throw VoiceVisualFailure.missingField("points") }
            try allow(pair, keys: ["u", "v"])
            return VoiceVisualPoint(u: try unit(pair["u"], name: "u", min: 0, max: 1), v: try unit(pair["v"], name: "v", min: 0, max: 1))
        }
    }

    private static func optionalValues(_ value: Any?) throws -> [Double]? {
        guard let value else { return nil }
        guard let raw = value as? [Any], raw.count <= VoiceVisualLimits.maxValues, !raw.isEmpty else {
            throw VoiceVisualFailure.oversized("values")
        }
        return try raw.map { try unit($0, name: "value", min: -1_000_000, max: 1_000_000) }
    }

    private static func optionalTransform(_ value: Any?) throws -> VoiceVisualTransform? {
        guard let value else { return nil }
        guard let body = value as? [String: Any] else { throw VoiceVisualFailure.missingField("transform") }
        try allow(body, keys: ["x", "y", "z", "rotation", "scale"])
        let scale = body["scale"] == nil ? 1 : try unit(body["scale"], name: "scale", min: 0.01, max: 20)
        return VoiceVisualTransform(x: try unit(body["x"], name: "x", min: -10_000, max: 10_000),
                                     y: try unit(body["y"], name: "y", min: -10_000, max: 10_000),
                                     z: body["z"] == nil ? 0 : try unit(body["z"], name: "z", min: -10_000, max: 10_000),
                                     rotation: body["rotation"] == nil ? 0 : try unit(body["rotation"], name: "rotation", min: -100, max: 100),
                                     scale: scale)
    }

    private static func optionalIdentifier(_ value: Any?, name: String) throws -> String? {
        guard let value else { return nil }
        return try identifier(value, name: name)
    }

    private static func optionalToken(_ value: Any?, allowed: Set<String>, name: String) throws -> String? {
        guard let value else { return nil }
        guard let raw = value as? String, allowed.contains(raw) else { throw VoiceVisualFailure.outOfRange(name) }
        return raw
    }

    private static func optionalBool(_ value: Any?, name: String) throws -> Bool? {
        guard let value else { return nil }
        guard let number = value as? NSNumber else { throw VoiceVisualFailure.nonfinite }
        let code = String(cString: number.objCType)
        guard code == "c" || code == "B" else { throw VoiceVisualFailure.outOfRange(name) }
        return number.boolValue
    }

    private static func optionalAsset(_ value: Any?) throws -> String? {
        guard let value else { return nil }
        guard let raw = value as? String else { throw VoiceVisualFailure.unauthorizedAsset }
        try rejectExecutable(raw)
        guard VoiceVisualAssetId.admits(raw) else {
            throw VoiceVisualFailure.unauthorizedAsset
        }
        return raw
    }

    private static func optionalColor(_ value: Any?) throws -> String? {
        guard let value else { return nil }
        return try color(value)
    }

    private static func color(_ value: Any?) throws -> String {
        guard let raw = value as? String, raw.range(of: #"^#[0-9A-Fa-f]{6}$"#, options: .regularExpression) != nil else {
            throw VoiceVisualFailure.invalidColor
        }
        return raw
    }

    private static func optionalText(_ value: Any?) throws -> String? {
        guard let value else { return nil }
        return try boundedText(value, name: "text")
    }

    private static func boundedText(_ value: Any?, name: String) throws -> String {
        guard let raw = value as? String, !raw.isEmpty else { throw VoiceVisualFailure.missingField(name) }
        guard raw.count <= VoiceVisualLimits.maxTextLength else { throw VoiceVisualFailure.oversized(name) }
        try rejectExecutable(raw)
        return raw
    }

    private static func identifier(_ value: Any?, name: String) throws -> String {
        guard let raw = value as? String, !raw.isEmpty, raw.count <= VoiceVisualLimits.maxIdLength else {
            throw VoiceVisualFailure.missingField(name)
        }
        try rejectExecutable(raw)
        return raw
    }

    private static func duration(_ value: Any?) throws -> Int {
        let number = try integer(value, name: "durationMs")
        guard (0...VoiceVisualLimits.maxDurationMs).contains(number) else { throw VoiceVisualFailure.outOfRange("durationMs") }
        return number
    }

    private static func optionalUnit(_ value: Any?, name: String, min: Double, max: Double) throws -> Double? {
        guard let value else { return nil }
        return try unit(value, name: name, min: min, max: max)
    }

    private static func unit(_ value: Any?, name: String, min: Double, max: Double) throws -> Double {
        guard let number = finite(value) else { throw VoiceVisualFailure.nonfinite }
        guard number >= min, number <= max else { throw VoiceVisualFailure.outOfRange(name) }
        return number
    }

    private static func integer(_ value: Any?, name: String) throws -> Int {
        guard let number = finite(value) else { throw VoiceVisualFailure.nonfinite }
        guard number.rounded() == number, number >= Double(Int.min), number <= Double(Int.max) else {
            throw VoiceVisualFailure.outOfRange(name)
        }
        return Int(number)
    }

    private static func finite(_ value: Any?) -> Double? {
        // Linux `is Bool` is true for the integer 0, so the boolean check is the
        // number's type code. JSON true uses "c". The integer 0 uses "i".
        guard let number = value as? NSNumber else { return nil }
        #if canImport(Darwin)
        if CFGetTypeID(number) == CFBooleanGetTypeID() { return nil }
        #else
        let code = String(cString: number.objCType)
        if code == "c" || code == "B" { return nil }
        #endif
        let double = number.doubleValue
        return double.isFinite ? double : nil
    }

    private static func allow(_ object: [String: Any], keys: Set<String>) throws {
        for key in object.keys where !keys.contains(key) {
            throw VoiceVisualFailure.unknownField(key)
        }
    }

    private static func rejectExecutable(_ text: String) throws {
        let folded = text.lowercased()
        if folded.contains("://") || folded.contains("javascript:") || folded.contains("<script") || text.contains("\u{0000}") {
            throw VoiceVisualFailure.executableContent
        }
    }
}

extension VoiceVisualEvent: Codable {
    public init(from decoder: Decoder) throws {
        let value = try JSONValue(from: decoder)
        let data = try JSONEncoder().encode(value)
        guard let json = String(data: data, encoding: .utf8) else { throw VoiceVisualFailure.missingField("event") }
        self = try VoiceVisualDecoder.event(from: json)
    }

    public func encode(to encoder: Encoder) throws {
        let value = try JSONDecoder().decode(JSONValue.self, from: Data(VoiceVisualEncoder.json(self).utf8))
        try value.encode(to: encoder)
    }
}

