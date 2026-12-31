import Foundation

/// What a drawing page says about itself: its beats and how long each lasts. It is read out of the page as JSON, so it
/// is untrusted; a value that breaks a bound is refused with the change the model has to make.
public struct DrawingManifest: Equatable, Sendable {
    public struct Beat: Equatable, Sendable {
        /// The one sentence spoken during the beat.
        public var say: String
        public var seconds: Double
        /// The id of the part the sentence is about.
        public var focus: String
        /// True when the values that drive the drawing change during the beat, so the picture has to change too.
        public var moves: Bool
    }

    public enum Problem: Error, Equatable, Sendable {
        case tooLarge
        case unreadable
        case beatCount(Int)
        /// Counted from zero.
        case beat(Int, reason: String)
        case duration(said: Double, beats: Double)

        /// One plain sentence that tells the model what to change.
        public var repairLine: String {
            switch self {
            case .tooLarge: "window.beats is too large. Keep only say, seconds, from, to and focus in each beat."
            case .unreadable: "window.beats must be a list of {say, seconds, from, to, focus} and window.duration a number."
            case .beatCount(let count):
                "There are \(count) beats. Write \(DrawingManifest.beatCount.lowerBound) to \(DrawingManifest.beatCount.upperBound)."
            case .beat(let index, let reason): "In beat \(index + 1), \(reason)."
            case .duration(let said, let beats): "window.duration is \(said) but the beats add up to \(beats) seconds. Make them equal."
            }
        }
    }

    public static let maxBytes = 32 * 1024
    public static let beatCount = 5...7
    /// The prompt asks for 22. A few more is not worth a second try.
    public static let sayWords = 30
    public static let sayCharacters = 300
    public static let beatSeconds = 0.5...20.0

    public var beats: [Beat]
    /// The beats added up, in seconds.
    public var duration: Double

    public func start(ofBeat index: Int) -> Double {
        beats.prefix(max(0, index)).reduce(0) { $0 + $1.seconds }
    }

    public static func decode(json: String) throws -> DrawingManifest {
        guard json.utf8.count <= maxBytes else { throw Problem.tooLarge }
        guard let raw = try? JSONDecoder().decode(Raw.self, from: Data(json.utf8)) else { throw Problem.unreadable }
        guard beatCount.contains(raw.beats.count) else { throw Problem.beatCount(raw.beats.count) }

        let beats = try raw.beats.enumerated().map { index, beat in
            let say = beat.say.trimmingCharacters(in: .whitespacesAndNewlines)
            func require(_ condition: Bool, _ reason: String) throws {
                if !condition { throw Problem.beat(index, reason: reason) }
            }
            try require(!say.isEmpty, "say is empty")
            try require(!say.unicodeScalars.contains { $0.properties.generalCategory == .control }, "say holds control characters")
            try require(say.unicodeScalars.count <= sayCharacters && say.split(whereSeparator: \.isWhitespace).count <= sayWords,
                        "say is too long: use one sentence of at most 22 words")
            try require(beatSeconds.contains(beat.seconds), "seconds must be from \(beatSeconds.lowerBound) to \(Int(beatSeconds.upperBound))")
            try require(beat.focus.range(of: "^[A-Za-z][A-Za-z0-9_-]{0,63}$", options: .regularExpression) != nil,
                        "focus must be the id of one part, made of letters, digits, - and _")
            return Beat(say: say, seconds: beat.seconds, focus: beat.focus, moves: beat.from != beat.to)
        }
        let total = beats.reduce(0) { $0 + $1.seconds }
        guard abs(total - raw.duration) <= 0.05 else { throw Problem.duration(said: raw.duration, beats: total) }
        return DrawingManifest(beats: beats, duration: total)
    }

    private struct Raw: Decodable {
        struct Beat: Decodable {
            var say: String
            var seconds: Double
            var from: Value
            var to: Value
            var focus: String
        }
        var duration: Double
        var beats: [Beat]
    }

    /// Any JSON value. Only ever compared.
    private enum Value: Decodable, Equatable {
        case null, flag(Bool), number(Double), text(String), list([Value]), record([String: Value])

        init(from decoder: Decoder) throws {
            let value = try decoder.singleValueContainer()
            if value.decodeNil() {
                self = .null
            } else if let flag = try? value.decode(Bool.self) {
                self = .flag(flag)
            } else if let number = try? value.decode(Double.self) {
                self = .number(number)
            } else if let text = try? value.decode(String.self) {
                self = .text(text)
            } else if let list = try? value.decode([Value].self) {
                self = .list(list)
            } else {
                self = .record(try value.decode([String: Value].self))
            }
        }
    }
}
