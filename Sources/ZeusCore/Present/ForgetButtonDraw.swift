import Foundation

/// A spoken check of the forget-meeting buttons, and the cards drawn while Zeus answers it.
///
/// Forget this meeting is on a Memory page that learned from a meeting. Forget and Cancel are
/// on only while that ask is open. The meeting name stays unspoken. Nothing is forgotten.
public enum ForgetButtonAsk {
    public static let unread = "I can't read the forget meeting button."
    public static let meets = ["Away", "Hidden", "Shown"]
    public static let asks = ["Away", "Hidden", "Shown"]

    /// Pairs a Memory page can actually draw. A closed page hides both.
    private static let pairs: Set<String> = [
        "Away|Away",
        "Hidden|Hidden",
        "Hidden|Shown",
        "Shown|Hidden",
        "Shown|Shown",
    ]

    /// True for a direct ask about those buttons. Pin, Export, and the graph stay their own asks.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "does", "the", "forget", "meeting", "button", "say"],
             ["does", "the", "forget", "meeting", "button", "say", "forget", "this", "meeting"],
             ["forget", "meeting", "button", "settings"],
             ["how", "is", "the", "forget", "meeting", "button", "set"],
             ["does", "the", "forget", "meeting", "button", "say", "cancel"],
             ["is", "the", "forget", "meeting", "button", "hidden"]:
            return true
        default:
            return false
        }
    }

    /// A pair the page can show uses that sentence. Anything else is unread.
    public static func line(meet: String, ask: String) -> String {
        guard known(meet: meet, ask: ask) else { return unread }
        switch (meet, ask) {
        case ("Away", "Away"):
            return "The forget meeting buttons are hidden."
        case ("Hidden", "Hidden"):
            return "Forget this meeting is hidden, and Cancel is hidden."
        case ("Shown", "Hidden"):
            return "The button says Forget this meeting. Cancel is hidden."
        case ("Hidden", "Shown"):
            return "Forget this meeting is hidden. The buttons say Forget and Cancel."
        default:
            return "The button says Forget this meeting. The buttons say Forget and Cancel."
        }
    }

    public static func known(meet: String, ask: String) -> Bool {
        pairs.contains("\(meet)|\(ask)")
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

public struct ForgetButtonDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// An unknown pair draws Can't. Otherwise Recall, then the two facts.
    public static func plan(meet: String, ask: String) -> ForgetButtonDraw {
        guard ForgetButtonAsk.known(meet: meet, ask: ask) else { return make(lines: ["Can't"]) }
        return make(lines: ["Meet: \(meet)", "Ask: \(ask)"])
    }

    /// The short line beside the bolt. The first beat says Recall.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Recall" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Recall"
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

    private static func make(lines: [String]) -> ForgetButtonDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Recall"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return ForgetButtonDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
