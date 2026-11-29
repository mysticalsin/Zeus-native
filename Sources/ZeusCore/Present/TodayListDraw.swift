import Foundation

/// A spoken check of the Today list, and the cards drawn while Zeus answers it.
///
/// How many events are on today, how many things are due, and how many notes are showing.
/// Titles, the daily brief, and the brain folder stay their own asks. Nothing is scanned or opened.
public enum TodayListAsk {
    public static let unread = "I can't read today."
    public static let sees = ["Reading", "Off", "Clear", "Ready"]

    /// True for a direct ask about the Today list. The daily brief is not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["how", "many", "events", "are", "on", "today"], ["how", "many", "things", "are", "due", "today"],
             ["today", "list", "settings"], ["is", "today", "still", "loading"],
             ["how", "is", "the", "today", "list", "set"], ["are", "there", "notes", "on", "today"]:
            return true
        default:
            return false
        }
    }

    /// A list that is not ready hides the counts. A shown list has at least one event, due item, or note.
    public static func line(see: String, events: String, due: String, notes: String) -> String {
        guard known(see: see, events: events, due: due, notes: notes) else { return unread }
        switch see {
        case "Reading":
            return "Today is still being read."
        case "Off":
            return "Calendar is off, and nothing is due today."
        case "Clear":
            return "Today is clear."
        default:
            guard let meetings = Int(events), let waiting = Int(due), let pages = Int(notes) else { return unread }
            return "\(eventLine(meetings)), \(dueLine(waiting)), and \(noteLine(pages))."
        }
    }

    public static func known(see: String, events: String, due: String, notes: String) -> Bool {
        switch see {
        case "Reading", "Off", "Clear":
            return events == "Hidden" && due == "Hidden" && notes == "Hidden"
        case "Ready":
            guard let meetings = number(events), let waiting = number(due), let pages = number(notes) else { return false }
            return meetings + waiting + pages >= 1
        default:
            return false
        }
    }

    private static func eventLine(_ count: Int) -> String {
        switch count {
        case 0: "No events are on today"
        case 1: "1 event is on today"
        default: "\(count) events are on today"
        }
    }

    private static func dueLine(_ count: Int) -> String {
        switch count {
        case 0: "nothing is due"
        case 1: "1 thing is due"
        default: "\(count) things are due"
        }
    }

    private static func noteLine(_ count: Int) -> String {
        switch count {
        case 0: "no notes are showing"
        case 1: "1 note is showing"
        default: "\(count) notes are showing"
        }
    }

    private static func number(_ value: String) -> Int? {
        guard let number = Int(value), (0...99).contains(number), String(number) == value else { return nil }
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

public struct TodayListDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// An empty ready list, or a count above 99, draws Can't.
    public static func plan(see: String, events: String, due: String, notes: String) -> TodayListDraw {
        guard TodayListAsk.known(see: see, events: events, due: due, notes: notes) else { return make(lines: ["Can't"]) }
        return make(lines: ["See: \(see)", "Events: \(events)", "Due: \(due)", "Notes: \(notes)"])
    }

    /// The short line beside the bolt. The first beat says Today.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Today" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Today"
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

    private static func make(lines: [String]) -> TodayListDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Today"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return TodayListDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
