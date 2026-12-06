import Foundation
#if canImport(Darwin)
import CoreFoundation
#endif

/// Version-1 whiteboard document for sticky notes and ink.
///
/// Ink becomes a persistent `freehand` stroke. A sticky becomes a persistent
/// `sticky` stroke. Both stay when a turn is cancelled. The document has no
/// owner field, so it cannot mint a user-owned mark. `atMs` is copied onto the
/// cue as `turnAudioMs`. This type does not estimate speech, open a window,
/// or read the screen.
public struct StickyInkBoard: Equatable, Sendable {
    public var sessionId: String
    public var turnId: String
    public var generationId: String
    public var marks: [StickyInkMark]
    public init(sessionId: String, turnId: String, generationId: String, marks: [StickyInkMark]) {
        self.sessionId = sessionId
        self.turnId = turnId
        self.generationId = generationId
        self.marks = marks
    }
}

public enum StickyInkMark: Equatable, Sendable {
    case ink(id: String, points: [VoiceVisualPoint], stroke: String, strokeWidthPt: Double, atMs: Int, durationMs: Int)
    case sticky(id: String, text: String, u: Double, v: Double, atMs: Int, durationMs: Int)

    public var id: String {
        switch self {
        case .ink(let id, _, _, _, _, _), .sticky(let id, _, _, _, _, _):
            return id
        }
    }

    public var atMs: Int {
        switch self {
        case .ink(_, _, _, _, let atMs, _), .sticky(_, _, _, _, let atMs, _):
            return atMs
        }
    }
}

public enum StickyInkSceneWire {
    public static let version = 1
    public static let board = "whiteboard"
    public static let maxMarks = 32

    public static func decode(_ json: String) throws -> StickyInkBoard {
        let data = Data(json.utf8)
        guard data.count <= VoiceVisualLimits.maxEventBytes else { throw VoiceVisualFailure.oversized("board") }
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw VoiceVisualFailure.missingField("board")
        }
        try allow(root, keys: ["v", "board", "sessionId", "turnId", "generationId", "marks"])
        let version = try integer(root["v"], name: "v")
        guard version == Self.version else { throw VoiceVisualFailure.unknownVersion }
        guard (root["board"] as? String) == Self.board else { throw VoiceVisualFailure.outOfRange("board") }
        let sessionId = try identifier(root["sessionId"], name: "sessionId")
        let turnId = try identifier(root["turnId"], name: "turnId")
        let generationId = try identifier(root["generationId"], name: "generationId")
        guard let rawMarks = root["marks"] as? [Any] else { throw VoiceVisualFailure.missingField("marks") }
        guard rawMarks.count <= maxMarks else { throw VoiceVisualFailure.oversized("marks") }
        let marks = try rawMarks.map { try decodeMark($0) }
        let board = StickyInkBoard(sessionId: sessionId, turnId: turnId, generationId: generationId, marks: marks)
        try validate(board)
        return board
    }

    public static func encode(_ board: StickyInkBoard) throws -> String {
        try validate(board)
        let marks = try board.marks.map { try encodeMark($0) }.joined(separator: ",")
        let json = "{\"board\":\(try quoted(Self.board)),\"generationId\":\(try quoted(board.generationId)),\"marks\":[\(marks)],\"sessionId\":\(try quoted(board.sessionId)),\"turnId\":\(try quoted(board.turnId)),\"v\":\(Self.version)}"
        guard Data(json.utf8).count <= VoiceVisualLimits.maxEventBytes else { throw VoiceVisualFailure.oversized("board") }
        return json
    }

    /// One visual cue per mark, in document order. Sequence starts at `sequence`.
    public static func events(_ board: StickyInkBoard, sequence: Int = 0) throws -> [VoiceVisualEvent] {
        try validate(board)
        guard sequence >= 0 else { throw VoiceVisualFailure.outOfRange("seq") }
        guard sequence <= VoiceVisualLimits.maxSequence - board.marks.count else {
            throw VoiceVisualFailure.outOfRange("seq")
        }
        return try board.marks.enumerated().map { offset, mark in
            let object = try object(for: mark)
            let cue = VoiceVisualCue(cueId: mark.id, atMs: mark.atMs, durationMs: duration(of: mark), ops: [.upsert(object)])
            return VoiceVisualEvent(sessionId: board.sessionId, turnId: board.turnId, generationId: board.generationId,
                                     sequence: sequence + offset, type: .visualCue, payload: .cue(cue))
        }
    }

    /// Applies every mark, or leaves `scene` unchanged when a mark is refused.
    public static func apply(_ board: StickyInkBoard, to scene: VoiceVisualScene) throws -> VoiceVisualScene {
        var next = scene
        for event in try events(board, sequence: scene.nextSequence) {
            next = try VoiceVisualSceneReducer.apply(event, to: next)
        }
        return next
    }

    private static func validate(_ board: StickyInkBoard) throws {
        _ = try identifier(board.sessionId, name: "sessionId")
        _ = try identifier(board.turnId, name: "turnId")
        _ = try identifier(board.generationId, name: "generationId")
        guard board.marks.count <= maxMarks else { throw VoiceVisualFailure.oversized("marks") }
        var seen: Set<String> = []
        var lastAt = -1
        for mark in board.marks {
            let id = try identifier(mark.id, name: "id")
            guard seen.insert(id).inserted else { throw VoiceVisualFailure.conflictingDuplicate }
            guard mark.atMs >= lastAt else { throw VoiceVisualFailure.outOfRange("atMs") }
            lastAt = mark.atMs
            let span = duration(of: mark)
            guard (0...VoiceVisualLimits.maxDurationMs).contains(span) else {
                throw VoiceVisualFailure.outOfRange("durationMs")
            }
            switch mark {
            case .ink(_, let points, let stroke, let width, _, _):
                guard points.count >= 2 else { throw VoiceVisualFailure.missingField("points") }
                guard points.count <= VoiceVisualLimits.maxPoints else { throw VoiceVisualFailure.oversized("points") }
                guard inkLength(points) > 0 else { throw VoiceVisualFailure.outOfRange("points") }
                for point in points {
                    guard point.u.isFinite, point.v.isFinite else { throw VoiceVisualFailure.nonfinite }
                    guard (0...1).contains(point.u), (0...1).contains(point.v) else {
                        throw VoiceVisualFailure.outOfRange("points")
                    }
                }
                guard stroke.range(of: #"^#[0-9A-Fa-f]{6}$"#, options: .regularExpression) != nil else {
                    throw VoiceVisualFailure.invalidColor
                }
                guard width.isFinite else { throw VoiceVisualFailure.nonfinite }
                guard width >= VoiceVisualLimits.minStrokeWidthPt, width <= VoiceVisualLimits.maxStrokeWidthPt else {
                    throw VoiceVisualFailure.outOfRange("strokeWidthPt")
                }
            case .sticky(_, let text, let u, let v, _, _):
                guard !text.isEmpty, text.count <= VoiceVisualLimits.maxTextLength else {
                    throw text.isEmpty ? VoiceVisualFailure.missingField("text") : VoiceVisualFailure.oversized("text")
                }
                try rejectExecutable(text)
                guard u.isFinite, v.isFinite else { throw VoiceVisualFailure.nonfinite }
                guard (0...1).contains(u), (0...1).contains(v) else { throw VoiceVisualFailure.outOfRange("anchor") }
            }
        }
    }

    private static func object(for mark: StickyInkMark) throws -> VoiceVisualObject {
        let draft: VoiceVisualObject
        switch mark {
        case .ink(let id, let points, let stroke, let width, _, _):
            draft = VoiceVisualObject(id: id, revision: 1, owner: .assistant, scope: .persistent, kind: .freehand,
                                       style: VoiceVisualStyle(stroke: stroke, strokeWidthPt: width, cornerRadiusPt: 0),
                                       points: points, accessibleDescription: "ink \(id)")
        case .sticky(let id, let text, let u, let v, _, _):
            draft = VoiceVisualObject(id: id, revision: 1, owner: .assistant, scope: .persistent, kind: .sticky,
                                       anchor: VoiceVisualAnchor(kind: .normalized, u: u, v: v),
                                       text: text, accessibleDescription: "sticky \(id)")
        }
        let event = try VoiceVisualDecoder.event(from: VoiceVisualEncoder.probeJSON(draft))
        guard let op = event.cue?.ops.first, case .upsert(let decoded) = op else {
            throw VoiceVisualFailure.missingField("object")
        }
        return decoded
    }

    private static func duration(of mark: StickyInkMark) -> Int {
        switch mark {
        case .ink(_, _, _, _, _, let durationMs), .sticky(_, _, _, _, _, let durationMs):
            return durationMs
        }
    }

    private static func inkLength(_ points: [VoiceVisualPoint]) -> Double {
        var length = 0.0
        for index in points.indices.dropFirst() {
            let dx = points[index].u - points[index - 1].u
            let dy = points[index].v - points[index - 1].v
            length += (dx * dx + dy * dy).squareRoot()
        }
        return length
    }

    private static func decodeMark(_ value: Any) throws -> StickyInkMark {
        guard let body = value as? [String: Any] else { throw VoiceVisualFailure.missingField("mark") }
        guard let role = body["role"] as? String else { throw VoiceVisualFailure.missingField("role") }
        switch role {
        case "ink":
            try allow(body, keys: ["id", "role", "points", "stroke", "strokeWidthPt", "atMs", "durationMs"])
            let id = try identifier(body["id"], name: "id")
            let points = try points(body["points"])
            let stroke = try color(body["stroke"])
            let width = try unit(body["strokeWidthPt"], name: "strokeWidthPt", min: VoiceVisualLimits.minStrokeWidthPt, max: VoiceVisualLimits.maxStrokeWidthPt)
            return .ink(id: id, points: points, stroke: stroke, strokeWidthPt: width,
                        atMs: try at(body["atMs"]), durationMs: try duration(body["durationMs"]))
        case "sticky":
            try allow(body, keys: ["id", "role", "text", "u", "v", "atMs", "durationMs"])
            let id = try identifier(body["id"], name: "id")
            let text = try boundedText(body["text"], name: "text")
            let u = try unit(body["u"], name: "u", min: 0, max: 1)
            let v = try unit(body["v"], name: "v", min: 0, max: 1)
            return .sticky(id: id, text: text, u: u, v: v, atMs: try at(body["atMs"]), durationMs: try duration(body["durationMs"]))
        default:
            throw VoiceVisualFailure.unknownKind
        }
    }

    private static func encodeMark(_ mark: StickyInkMark) throws -> String {
        switch mark {
        case .ink(let id, let points, let stroke, let width, let atMs, let durationMs):
            let pairs = try points.map { "{\"u\":\(try num($0.u)),\"v\":\(try num($0.v))}" }.joined(separator: ",")
            return "{\"atMs\":\(atMs),\"durationMs\":\(durationMs),\"id\":\(try quoted(id)),\"points\":[\(pairs)],\"role\":\"ink\",\"stroke\":\(try quoted(stroke)),\"strokeWidthPt\":\(try num(width))}"
        case .sticky(let id, let text, let u, let v, let atMs, let durationMs):
            return "{\"atMs\":\(atMs),\"durationMs\":\(durationMs),\"id\":\(try quoted(id)),\"role\":\"sticky\",\"text\":\(try quoted(text)),\"u\":\(try num(u)),\"v\":\(try num(v))}"
        }
    }

    private static func points(_ value: Any?) throws -> [VoiceVisualPoint] {
        guard let raw = value as? [Any] else { throw VoiceVisualFailure.missingField("points") }
        guard raw.count <= VoiceVisualLimits.maxPoints else { throw VoiceVisualFailure.oversized("points") }
        return try raw.map { item in
            guard let pair = item as? [String: Any] else { throw VoiceVisualFailure.missingField("points") }
            try allow(pair, keys: ["u", "v"])
            return VoiceVisualPoint(u: try unit(pair["u"], name: "u", min: 0, max: 1), v: try unit(pair["v"], name: "v", min: 0, max: 1))
        }
    }

    private static func at(_ value: Any?) throws -> Int {
        let number = try integer(value, name: "atMs")
        guard number >= 0 else { throw VoiceVisualFailure.outOfRange("atMs") }
        return number
    }

    private static func duration(_ value: Any?) throws -> Int {
        let number = try integer(value, name: "durationMs")
        guard (0...VoiceVisualLimits.maxDurationMs).contains(number) else { throw VoiceVisualFailure.outOfRange("durationMs") }
        return number
    }

    private static func quoted(_ value: String) throws -> String {
        let data = try JSONSerialization.data(withJSONObject: [value])
        let text = String(decoding: data, as: UTF8.self)
        guard text.first == "[", text.last == "]" else { throw VoiceVisualFailure.missingField("text") }
        return String(text.dropFirst().dropLast())
    }

    private static func num(_ value: Double) throws -> String {
        guard value.isFinite else { throw VoiceVisualFailure.nonfinite }
        if value.rounded() == value, abs(value) <= Double(Int.max) {
            return String(Int(value))
        }
        return String(value)
    }

    private static func identifier(_ value: Any?, name: String) throws -> String {
        guard let raw = value as? String, !raw.isEmpty, raw.count <= VoiceVisualLimits.maxIdLength else {
            throw VoiceVisualFailure.missingField(name)
        }
        try rejectExecutable(raw)
        return raw
    }

    private static func boundedText(_ value: Any?, name: String) throws -> String {
        guard let raw = value as? String, !raw.isEmpty else { throw VoiceVisualFailure.missingField(name) }
        guard raw.count <= VoiceVisualLimits.maxTextLength else { throw VoiceVisualFailure.oversized(name) }
        try rejectExecutable(raw)
        return raw
    }

    private static func color(_ value: Any?) throws -> String {
        guard let raw = value as? String, raw.range(of: #"^#[0-9A-Fa-f]{6}$"#, options: .regularExpression) != nil else {
            throw VoiceVisualFailure.invalidColor
        }
        return raw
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
