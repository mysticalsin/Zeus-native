import Foundation

/// A spoken check of the lock-chime volume, and the cards drawn while Zeus answers it.
///
/// How loud the chimes are, and whether sound feedback lets them play.
/// The on switch and the chosen files stay their own ask. Nothing is played.
public enum ChimeLoudAsk {
    public static let unread = "I can't read the lock chime volume."
    public static let hears = ["On", "Off"]

    /// True for a direct ask about the chime volume. The cue volume is not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["how", "loud", "are", "the", "lock", "chimes"], ["what", "is", "the", "lock", "chime", "volume"],
             ["lock", "chime", "volume", "settings"], ["how", "loud", "is", "the", "wake", "chime"],
             ["can", "the", "lock", "chimes", "play"], ["how", "is", "the", "chime", "volume", "set"]:
            return true
        default:
            return false
        }
    }

    /// A percent from 0 to 100 and a known sound-feedback switch use that sentence.
    public static func line(loud: String, hear: String) -> String {
        guard known(loud: loud, hear: hear), let percent = Int(loud) else { return unread }
        let gate = hear == "On" ? "sound feedback lets them play" : "sound feedback keeps them quiet"
        return "The lock chimes are at \(percent) percent, and \(gate)."
    }

    public static func known(loud: String, hear: String) -> Bool {
        guard let percent = Int(loud), (0...100).contains(percent), String(percent) == loud else { return false }
        return hears.contains(hear)
    }

    private static func words(in text: String) -> [String] {
        var folded = text.replacingOccurrences(of: "\u{2019}", with: "'")
            .replacingOccurrences(of: "\u{2018}", with: "'")
            .lowercased()
        folded = folded.replacingOccurrences(of: "how's", with: "how is")
        folded = folded.replacingOccurrences(of: "hows", with: "how is")
        folded = folded.replacingOccurrences(of: "what's", with: "what is")
        folded = folded.replacingOccurrences(of: "whats", with: "what is")
        let raw = folded.split { !$0.isLetter && !$0.isNumber && $0 != "'" }.map { String($0).replacingOccurrences(of: "'", with: "") }
        var words = raw.filter { !$0.isEmpty }
        let lead: Set<String> = ["hey", "hi", "ok", "okay", "zeus", "please", "um", "uh"]
        let tail: Set<String> = ["please", "now", "thanks"]
        while let first = words.first, lead.contains(first), words.count > 1 { words.removeFirst() }
        while let last = words.last, tail.contains(last), words.count > 1 { words.removeLast() }
        return words
    }
}

public struct ChimeLoudDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// A percent outside 0 to 100 draws Can't. Otherwise Chime, then the volume and sound feedback.
    public static func plan(loud: String, hear: String) -> ChimeLoudDraw {
        guard ChimeLoudAsk.known(loud: loud, hear: hear) else { return make(lines: ["Can't"]) }
        return make(lines: ["Loud: \(loud)", "Hear: \(hear)"])
    }

    /// The short line beside the bolt. The first beat says Chime.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Chime" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Chime"
    }

    /// Where the bolt sits: the ring first, then the newest card.
    public func guideBolt(at elapsed: TimeInterval) -> TalkDraw.Point? {
        let shown = Set(schedule.revealed(at: elapsed))
        let marks = draw.marks.filter { shown.contains($0.at) }
        guard let beat = marks.map(\.at).max() else { return nil }
        let placed = marks.filter { $0.at == beat }.compactMap { mark -> (Int, TalkDraw.Point)? in
            guard let point = Self.anchor(of: mark) else { return nil }
            return (Self.preference(mark), point)
        }
        return placed.min { $0.0 < $1.0 }?.1
    }

    private static func make(lines: [String]) -> ChimeLoudDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Chime"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return ChimeLoudDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
    }

    private static func preference(_ mark: TalkDraw.Mark) -> Int {
        switch mark.shape {
        case .ring: return 0
        case .arrow: return 1
        case .ink: return 2
        case .card: return 3
        }
    }

    private static func anchor(of mark: TalkDraw.Mark) -> TalkDraw.Point? {
        switch mark.shape {
        case .ring(let center, let radius):
            guard radius.isFinite, radius > 0, center.x.isFinite, center.y.isFinite else { return nil }
            return center
        case .arrow(let from, let to):
            let point = TalkDraw.Point(x: (from.x + to.x) / 2, y: (from.y + to.y) / 2)
            guard point.x.isFinite, point.y.isFinite else { return nil }
            return point
        case .ink(let points):
            return points.last
        case .card(let origin, _):
            guard origin.x.isFinite, origin.y.isFinite else { return nil }
            return origin
        }
    }
}
