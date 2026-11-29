import Foundation

/// A spoken check of the Home week strip, and the cards drawn while Zeus answers it.
///
/// How many of the seven days have an event, and whether today is one of them.
/// The week number, the event names, and the agenda stay their own asks. Nothing is fetched.
public enum WeekStripAsk {
    public static let unread = "I can't read the week strip."
    public static let marks = ["On", "Off"]

    /// True for a direct ask about the week strip. The week number is not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["how", "many", "days", "this", "week", "are", "busy"], ["is", "today", "a", "busy", "day"],
             ["week", "strip", "settings"], ["is", "the", "week", "strip", "on", "home"],
             ["how", "is", "the", "week", "strip", "set"], ["are", "any", "days", "this", "week", "busy"]:
            return true
        default:
            return false
        }
    }

    /// Off hides the strip. A visible week has 0...7 busy days, and today is on only when a day is busy.
    public static func line(see: String, busy: String, today: String) -> String {
        guard known(see: see, busy: busy, today: today) else { return unread }
        if see == "Off" { return "The week strip is not on Home." }
        guard let days = Int(busy) else { return unread }
        if days == 0 { return "This week has no busy days, and today is clear." }
        if days == 7 { return "Every day this week is busy." }
        let store = days == 1 ? "1 day this week is busy" : "\(days) days this week are busy"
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
            if days == 7 { return today == "On" }
            return true
        default:
            return false
        }
    }

    private static func number(_ value: String) -> Int? {
        guard let number = Int(value), (0...7).contains(number), String(number) == value else { return nil }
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

public struct WeekStripDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// A today mark that cannot happen on that count draws Can't.
    public static func plan(see: String, busy: String, today: String) -> WeekStripDraw {
        guard WeekStripAsk.known(see: see, busy: busy, today: today) else { return make(lines: ["Can't"]) }
        return make(lines: ["See: \(see)", "Busy: \(busy)", "Today: \(today)"])
    }

    /// The short line beside the bolt. The first beat says Strip.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Strip" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Strip"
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

    private static func make(lines: [String]) -> WeekStripDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Strip"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return WeekStripDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
