import Foundation

/// A spoken check of the picked day's events, and the cards drawn while Zeus answers it.
///
/// How many are on that day, and how many of those are all day.
/// The next event, the agenda, and event names stay their own asks. Nothing is added or fetched.
public enum DayEventsAsk {
    public static let unread = "I can't read this day's events."
    public static let sees = ["Ready", "Waiting", "Off"]

    /// True for a direct ask about the picked day. The agenda is not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["how", "many", "events", "are", "on", "this", "day"], ["how", "many", "events", "are", "all", "day"],
             ["calendar", "day", "list", "settings"], ["is", "this", "day", "empty"],
             ["how", "is", "this", "days", "calendar", "set"], ["are", "any", "events", "all", "day"]:
            return true
        default:
            return false
        }
    }

    /// Off hides the list. An empty loaded day has no all-day count. A shown list counts both.
    public static func line(see: String, count: String, all: String) -> String {
        guard known(see: see, count: count, all: all) else { return unread }
        if see == "Off" { return "Calendar access is off, so this day's events are hidden." }
        if count == "0" {
            return see == "Ready" ? "Nothing is on this day." : "This day's events are not loaded yet."
        }
        guard let kept = Int(count), let fresh = Int(all) else { return unread }
        let store = kept == 1 ? "1 event is on this day" : "\(kept) events are on this day"
        return "\(store), and \(allLine(fresh: fresh, kept: kept))."
    }

    public static func known(see: String, count: String, all: String) -> Bool {
        guard sees.contains(see) else { return false }
        if see == "Off" { return count == "Hidden" && all == "Hidden" }
        guard let kept = number(count) else { return false }
        if kept == 0 { return all == "None" }
        guard let fresh = number(all), fresh <= kept else { return false }
        return true
    }

    private static func number(_ value: String) -> Int? {
        guard let number = Int(value), (0...99).contains(number), String(number) == value else { return nil }
        return number
    }

    private static func allLine(fresh: Int, kept: Int) -> String {
        if fresh == 0 { return kept == 1 ? "it is not all day" : "none are all day" }
        if fresh == kept { return kept == 1 ? "it is all day" : "all are all day" }
        if fresh == 1 { return "1 is all day" }
        return "\(fresh) are all day"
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

public struct DayEventsDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// A count above 99, an all-day count above the list, or a hidden list that still counts, draws Can't.
    public static func plan(see: String, count: String, all: String) -> DayEventsDraw {
        guard DayEventsAsk.known(see: see, count: count, all: all) else { return make(lines: ["Can't"]) }
        return make(lines: ["See: \(see)", "Count: \(count)", "All: \(all)"])
    }

    /// The short line beside the bolt. The first beat says Events.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Events" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Events"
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

    private static func make(lines: [String]) -> DayEventsDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Events"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return DayEventsDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
