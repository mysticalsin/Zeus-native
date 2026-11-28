import Foundation

/// A spoken check of the transcript block buttons, and the cards drawn while Zeus answers it.
///
/// Reassign this block to and Assign selected words to are in the menu when speaker tools are on.
/// Each one can be open on its own. Names and the words stay unspoken. Nothing is reassigned.
public enum BlockButtonAsk {
    public static let unread = "I can't read the transcript block button."
    public static let faces = ["Away", "Closed", "Open"]

    /// Pairs the transcript can actually draw. A block without tools hides both.
    private static let pairs: Set<String> = [
        "Away|Away",
        "Closed|Closed",
        "Open|Closed",
        "Closed|Open",
        "Open|Open",
    ]

    /// True for a direct ask about those buttons. The meeting copy stays its own ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "does", "the", "transcript", "block", "button", "say"],
             ["is", "reassign", "this", "block", "on", "the", "transcript"],
             ["transcript", "block", "button", "settings"],
             ["how", "is", "the", "transcript", "block", "button", "set"],
             ["is", "assign", "selected", "words", "on", "the", "transcript"],
             ["is", "the", "transcript", "block", "button", "hidden"]:
            return true
        default:
            return false
        }
    }

    /// A pair the transcript can show uses that sentence. Anything else is unread.
    public static func line(reassign: String, words: String) -> String {
        guard known(reassign: reassign, words: words) else { return unread }
        if reassign == "Away" { return "The transcript block buttons are hidden." }
        switch (reassign, words) {
        case ("Closed", "Closed"):
            return "The menu says Reassign this block to, and Assign selected words to."
        case ("Open", "Closed"):
            return "Reassign this block to is open, and Assign selected words to is in the menu."
        case ("Closed", "Open"):
            return "Reassign this block to is in the menu, and Assign selected words to is open."
        default:
            return "Reassign this block to is open, and Assign selected words to is open."
        }
    }

    public static func known(reassign: String, words: String) -> Bool {
        pairs.contains("\(reassign)|\(words)")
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

public struct BlockButtonDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// An unknown pair draws Can't. Otherwise Block, then the two facts.
    public static func plan(reassign: String, words: String) -> BlockButtonDraw {
        guard BlockButtonAsk.known(reassign: reassign, words: words) else { return make(lines: ["Can't"]) }
        return make(lines: ["Reassign: \(reassign)", "Words: \(words)"])
    }

    /// The short line beside the bolt. The first beat says Block.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Block" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Block"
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

    private static func make(lines: [String]) -> BlockButtonDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Block"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return BlockButtonDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
