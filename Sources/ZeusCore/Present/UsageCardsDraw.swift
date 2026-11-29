import Foundation

/// A spoken check of the usage cards, and the cards drawn while Zeus answers it.
///
/// How many agent cards are showing, and how many have sessions this week.
/// Token counts, costs, and plan names stay their own asks. Nothing is scanned.
public enum UsageCardsAsk {
    public static let unread = "I can't read the usage cards."

    /// True for a direct ask about the cards. Today's tokens are not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["is", "usage", "still", "loading"], ["how", "many", "usage", "cards", "are", "showing"],
             ["usage", "card", "settings"], ["do", "any", "usage", "cards", "have", "sessions"],
             ["how", "is", "the", "usage", "card", "list", "set"], ["how", "many", "agents", "have", "usage", "this", "week"]:
            return true
        default:
            return false
        }
    }

    /// Zero cards means the page is still reading. A shown card has sessions or not, and that count cannot be higher.
    public static func line(shown: String, week: String) -> String {
        guard known(shown: shown, week: week), let cards = Int(shown), let ready = Int(week) else { return unread }
        if cards == 0 { return "Usage is still loading." }
        let store = cards == 1 ? "1 usage card is showing" : "\(cards) usage cards are showing"
        return "\(store), and \(weekLine(ready, of: cards))."
    }

    public static func known(shown: String, week: String) -> Bool {
        guard let cards = count(shown), let ready = count(week), ready <= cards else { return false }
        return true
    }

    private static func count(_ value: String) -> Int? {
        guard let number = Int(value), (0...99).contains(number), String(number) == value else { return nil }
        return number
    }

    private static func weekLine(_ ready: Int, of cards: Int) -> String {
        if ready == 0 { return cards == 1 ? "it has no sessions this week" : "none have sessions this week" }
        if ready == cards { return cards == 1 ? "it has sessions this week" : "all have sessions this week" }
        if ready == 1 { return "1 has sessions this week" }
        return "\(ready) have sessions this week"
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

public struct UsageCardsDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// A count above 99, or more cards with sessions than cards showing, draws Can't.
    public static func plan(shown: String, week: String) -> UsageCardsDraw {
        guard UsageCardsAsk.known(shown: shown, week: week) else { return make(lines: ["Can't"]) }
        return make(lines: ["Shown: \(shown)", "Week: \(week)"])
    }

    /// The short line beside the bolt. The first beat says Cards.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Cards" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Cards"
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

    private static func make(lines: [String]) -> UsageCardsDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Cards"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return UsageCardsDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
