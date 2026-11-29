import Foundation

/// A spoken check of the monthly-limit buttons, and the cards drawn while Zeus answers it.
///
/// Set limit is dim until the field is a real amount. Remove sits beside it only while a limit is saved.
/// The amount stays unspoken. Nothing is saved or removed.
public enum LimitButtonAsk {
    public static let unread = "I can't read the limit button."
    public static let sets = ["Away", "Dim", "Ready"]
    public static let drops = ["Away", "Hidden", "Shown"]

    /// Pairs the limit row can actually draw. Remove needs a saved limit.
    private static let pairs: Set<String> = [
        "Away|Away",
        "Dim|Hidden",
        "Ready|Hidden",
        "Dim|Shown",
        "Ready|Shown",
    ]

    /// True for a direct ask about those buttons. Whether a limit is set stays its own ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "does", "the", "limit", "button", "say"],
             ["does", "the", "limit", "button", "say", "set", "limit"],
             ["limit", "button", "settings"],
             ["how", "is", "the", "limit", "button", "set"],
             ["does", "the", "limit", "button", "say", "remove"],
             ["is", "the", "limit", "button", "hidden"]:
            return true
        default:
            return false
        }
    }

    /// A pair the limit row can show uses that sentence. Anything else is unread.
    public static func line(set: String, drop: String) -> String {
        guard known(set: set, drop: drop) else { return unread }
        switch (set, drop) {
        case ("Away", "Away"):
            return "The limit buttons are hidden."
        case ("Dim", "Hidden"):
            return "Set limit is dim, and Remove is hidden."
        case ("Ready", "Hidden"):
            return "The button says Set limit, and Remove is hidden."
        case ("Dim", "Shown"):
            return "Set limit is dim, and the button says Remove."
        case ("Ready", "Shown"):
            return "The buttons say Set limit and Remove."
        default:
            return unread
        }
    }

    public static func known(set: String, drop: String) -> Bool {
        pairs.contains("\(set)|\(drop)")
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

public struct LimitButtonDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// An unknown pair draws Can't. Otherwise Limit, then the two facts.
    public static func plan(set: String, drop: String) -> LimitButtonDraw {
        guard LimitButtonAsk.known(set: set, drop: drop) else { return make(lines: ["Can't"]) }
        return make(lines: ["Set: \(set)", "Drop: \(drop)"])
    }

    /// The short line beside the bolt. The first beat says Limit.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Limit" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Limit"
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

    private static func make(lines: [String]) -> LimitButtonDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Limit"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return LimitButtonDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
