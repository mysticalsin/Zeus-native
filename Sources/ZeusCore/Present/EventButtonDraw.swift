import Foundation

/// A spoken check of the calendar add button, and the cards drawn while Zeus answers it.
///
/// Add is dim until an event is typed. Calendar access off replaces the month arrows with Open Settings.
/// Previous month, Today, and Next month are on the page otherwise. The typed words stay unspoken.
/// Nothing is added or opened.
public enum EventButtonAsk {
    public static let unread = "I can't read the add event button."
    public static let adds = ["Away", "Dim", "Ready"]
    public static let sides = ["Away", "Settings", "Month"]

    /// Pairs the calendar page can actually draw.
    private static let pairs: Set<String> = [
        "Away|Away",
        "Dim|Settings", "Ready|Settings",
        "Dim|Month", "Ready|Month",
    ]

    /// True for a direct ask about those buttons. The add note stays its own ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "does", "the", "add", "event", "button", "say"],
             ["is", "the", "add", "event", "button", "dim"],
             ["add", "event", "button", "settings"],
             ["how", "is", "the", "add", "event", "button", "set"],
             ["does", "the", "calendar", "say", "open", "settings"],
             ["is", "previous", "month", "on", "the", "calendar"]:
            return true
        default:
            return false
        }
    }

    /// A pair the calendar page can show uses that sentence. Anything else is unread.
    public static func line(add: String, side: String) -> String {
        guard known(add: add, side: side) else { return unread }
        if add == "Away" { return "The add event button is hidden." }
        let first = add == "Dim" ? "The add event button is dim" : "The button says Add"
        let second = side == "Settings"
            ? "the button says Open Settings"
            : "Previous month, Today, and Next month are on the page"
        return "\(first), and \(second)."
    }

    public static func known(add: String, side: String) -> Bool {
        pairs.contains("\(add)|\(side)")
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

public struct EventButtonDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// An unknown pair draws Can't. Otherwise Event, then the two facts.
    public static func plan(add: String, side: String) -> EventButtonDraw {
        guard EventButtonAsk.known(add: add, side: side) else { return make(lines: ["Can't"]) }
        return make(lines: ["Add: \(add)", "Side: \(side)"])
    }

    /// The short line beside the bolt. The first beat says Event.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Event" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Event"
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

    private static func make(lines: [String]) -> EventButtonDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Event"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return EventButtonDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
