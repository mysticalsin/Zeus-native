import Foundation

/// Types shared by every "show" (a visual answer on the paper board, hologram or page stage).
///
/// Decoding is strict: model output and saved files are untrusted, so a value that breaks a bound in
/// `ShowLimits` throws instead of being trimmed. The public initialisers are for trusted code and do
/// not check string lengths or counts.

/// The bounds every show decoder enforces. Lengths are in Swift characters unless named bytes.
/// These are memory and layout safety limits; the stricter editorial rules (two labels, seven visible
/// items, 8 to 40 spoken words) belong to `ShowLint`, which needs room to see and repair a breach.
public enum ShowLimits {
    /// Largest JSON document `BoardScript.decode(json:)` will parse.
    public static let scriptBytes = 256 * 1024
    public static let beats = 12
    /// Per beat.
    public static let items = 12
    public static let relations = 16
    public static let labels = 8
    public static let facts = 16
    /// New labels one beat may add, and what stays on the sheet at once: older ones leave.
    public static let labelsPerBeat = 2
    public static let visibleItems = 9
    public static let visibleLabels = 7
    public static let moves = 8
    public static let plotSeries = 3
    public static let plotSamples = 64

    public static let identifier = 64
    public static let title = 120
    public static let subtitle = 200
    public static let topic = 500
    public static let language = 35
    public static let say = 600
    public static let itemName = 120
    public static let labelText = 60
    public static let anchorWord = 40
    public static let glyphName = 48
    public static let path = 2000
    public static let unit = 24
    public static let caption = 80
    public static let asOf = 32
    public static let source = 300
    public static let expression = 200
    public static let reason = 500
    public static let message = 500

    /// Largest magnitude a decoded number may have.
    public static let magnitude = 1e15
}

public enum ShowVerb: String, Codable, CaseIterable, Sendable { case explain, showcase, build, refine, control }

public enum ShowStageKind: String, Codable, CaseIterable, Sendable { case board, hologram, page }

/// What a `.control` intent asks of the show on screen.
public enum ShowControl: String, Codable, CaseIterable, Sendable {
    case pause, resume, slower, faster, replay, next, back, close, save
}

public struct ShowIntent: Codable, Equatable, Sendable {
    public var verb: ShowVerb
    public var stage: ShowStageKind
    public var topic: String
    public var language: String
    public var needsFreshFacts: Bool
    /// 0 to 1.
    public var confidence: Double
    /// Which control was asked for; set only when `verb` is `.control`. Added to the plan's fields,
    /// which otherwise could not tell "pause" from "close".
    public var control: ShowControl?

    public init(verb: ShowVerb, stage: ShowStageKind, topic: String, language: String = "en",
                needsFreshFacts: Bool = false, confidence: Double, control: ShowControl? = nil) {
        self.verb = verb
        self.stage = stage
        self.topic = topic
        self.language = language
        self.needsFreshFacts = needsFreshFacts
        self.confidence = confidence.isFinite ? min(1, max(0, confidence)) : 0
        self.control = control
    }

    private enum CodingKeys: String, CodingKey {
        case verb, stage, topic, language, needsFreshFacts, confidence, control
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        verb = try c.decode(ShowVerb.self, forKey: .verb)
        stage = try c.decode(ShowStageKind.self, forKey: .stage)
        topic = try c.showString(.topic, max: ShowLimits.topic)
        language = try c.showString(.language, max: ShowLimits.language, default: "en")
        needsFreshFacts = try c.decodeIfPresent(Bool.self, forKey: .needsFreshFacts) ?? false
        confidence = try c.showNumber(.confidence)
        guard (0...1).contains(confidence) else {
            throw DecodingError.dataCorruptedError(forKey: .confidence, in: c, debugDescription: "confidence is not 0...1")
        }
        control = try c.decodeIfPresent(ShowControl.self, forKey: .control)
    }
}

/// How a show ended. Encoded as `{"kind": "failed", "reason": "..."}`.
public enum ShowOutcome: Codable, Equatable, Sendable {
    case played
    case spokenOnly
    /// `reason` is one plain sentence that can be shown to the user.
    case failed(reason: String)
    case cancelled

    private enum CodingKeys: String, CodingKey { case kind, reason }
    private enum Kind: String, Codable { case played, spokenOnly, failed, cancelled }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        switch try c.decode(Kind.self, forKey: .kind) {
        case .played: self = .played
        case .spokenOnly: self = .spokenOnly
        case .failed: self = .failed(reason: try c.showString(.reason, max: ShowLimits.reason, allowEmpty: false))
        case .cancelled: self = .cancelled
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .played: try c.encode(Kind.played, forKey: .kind)
        case .spokenOnly: try c.encode(Kind.spokenOnly, forKey: .kind)
        case .failed(let reason):
            try c.encode(Kind.failed, forKey: .kind)
            try c.encode(reason, forKey: .reason)
        case .cancelled: try c.encode(Kind.cancelled, forKey: .kind)
        }
    }
}

// MARK: - Bounded decoding

extension KeyedDecodingContainer {
    /// A string no longer than `max`. A missing key yields `default`, or throws when there is none.
    func showString(_ key: Key, max: Int, allowEmpty: Bool = true, default fallback: String? = nil) throws -> String {
        let value: String
        if let fallback {
            value = try decodeIfPresent(String.self, forKey: key) ?? fallback
        } else {
            value = try decode(String.self, forKey: key)
        }
        guard value.count <= max, allowEmpty || !value.isEmpty else {
            throw DecodingError.dataCorruptedError(forKey: key, in: self,
                                                   debugDescription: "string is empty or longer than \(max)")
        }
        return value
    }

    func showOptionalString(_ key: Key, max: Int) throws -> String? {
        guard contains(key), try !decodeNil(forKey: key) else { return nil }
        return try showString(key, max: max)
    }

    /// A finite number no larger than `ShowLimits.magnitude`.
    func showNumber(_ key: Key) throws -> Double {
        let value = try decode(Double.self, forKey: key)
        guard value.isFinite, abs(value) <= ShowLimits.magnitude else {
            throw DecodingError.dataCorruptedError(forKey: key, in: self, debugDescription: "number is not finite or too large")
        }
        return value
    }

    /// At most `max` elements, checked one by one so an oversized array is never fully built.
    /// A missing key is an empty array unless `required`.
    func showArray<T: Decodable>(_ type: T.Type, _ key: Key, max: Int, required: Bool = false) throws -> [T] {
        if !required, try !contains(key) || decodeNil(forKey: key) { return [] }
        var list = try nestedUnkeyedContainer(forKey: key)
        var result: [T] = []
        while !list.isAtEnd {
            guard result.count < max else {
                throw DecodingError.dataCorruptedError(forKey: key, in: self, debugDescription: "more than \(max) elements")
            }
            result.append(try list.decode(T.self))
        }
        return result
    }
}
