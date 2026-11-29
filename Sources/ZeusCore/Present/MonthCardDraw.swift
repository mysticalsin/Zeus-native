import Foundation

/// A spoken check of the Home month card, and the cards drawn while Zeus answers it.
///
/// How many days on the card have an event, and whether today is one of them.
/// The month name, the week strip, and event names stay their own asks. Nothing is fetched.
public enum MonthCardAsk {
    public static let unread = "I can't read the month card."
    public static let marks = ["On", "Off"]

    /// True for a direct ask about the month card. The calendar page is not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["how", "many", "days", "on", "the", "month", "card", "are", "busy"], ["is", "today", "busy", "on", "the", "month", "card"],
             ["month", "card", "settings"], ["is", "the", "month", "card", "on", "home"],
             ["how", "is", "the", "month", "card", "set"], ["does", "the", "month", "card", "mark", "today"]:
            return true
        default:
            return false
        }
    }

    /// Off hides the card. A visible month has up to 42 busy days, and today is on only when a day is busy.
    public static func line(see: String, busy: String, today: String) -> String {
        guard known(see: see, busy: busy, today: today) else { return unread }
        if see == "Off" { return "The month card is not on Home." }
        guard let days = Int(busy) else { return unread }
        if days == 0 { return "The month card has no busy days, and today is clear." }
        let store = days == 1 ? "1 day on the month card is busy" : "\(days) days on the month card are busy"
        let mark = today == "On" ? (days == 1 ? "today is that day" : "today is one of them") : "today is clear"
        return "\(store), and \(mark)."
    }

    public static func known(see: String, busy: String, today: String) -> Bool {
        switch see {
        case "Off":
            return busy == "Hidden" && today == "Hidden"
        case "Ready":
            guard let days = number(busy), marks.contains(today) else { return false }
            if days == 0 { return today == "Off" }
            return true
        default:
            return false
        }
    }

    private static func number(_ value: String) -> Int? {
        guard let number = Int(value), (0...42).contains(number), String(number) == value else { return nil }
        return number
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

public struct MonthCardDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// A today mark on an empty month draws Can't.
    public static func plan(see: String, busy: String, today: String) -> MonthCardDraw {
        guard MonthCardAsk.known(see: see, busy: busy, today: today) else { return make(lines: ["Can't"]) }
        return make(lines: ["See: \(see)", "Busy: \(busy)", "Today: \(today)"])
    }

    /// The short line beside the bolt. The first beat says Month.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Month" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Month"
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

    private static func make(lines: [String]) -> MonthCardDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Month"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return MonthCardDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
