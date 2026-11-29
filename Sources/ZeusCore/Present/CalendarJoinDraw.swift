import Foundation

/// A spoken check of Join on the day's events, and the cards drawn while Zeus answers it.
///
/// An empty day hides Join. Otherwise no event, some events, or every event says Join.
/// The selected row can be one of those, a plain event, or none. Titles and links stay unspoken.
/// The open event's side panel stays its own ask. Nothing is joined or opened.
public enum CalendarJoinAsk {
    public static let unread = "I can't read Join on this day."
    public static let rows = ["Empty", "None", "Some", "All"]
    public static let marks = ["Hidden", "Plain", "Join"]

    /// True for a direct ask about those buttons. The open event and the day's count stay their own asks.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["does", "an", "event", "this", "day", "say", "join"], ["is", "join", "on", "every", "event", "this", "day"],
             ["calendar", "day", "join", "settings"], ["how", "is", "the", "calendar", "day", "join", "set"],
             ["is", "the", "selected", "event", "saying", "join"], ["is", "join", "hidden", "on", "this", "day"]:
            return true
        default:
            return false
        }
    }

    /// A day the list can draw uses that sentence. Anything else is unread.
    public static func line(row: String, mark: String) -> String {
        guard known(row: row, mark: mark) else { return unread }
        if row == "Empty" { return "No event is on this day, so Join is hidden." }
        if row == "None" {
            return mark == "Plain"
                ? "No event on this day says Join, and the selected one is plain."
                : "No event on this day says Join."
        }
        if row == "All" {
            return mark == "Join"
                ? "Every event this day says Join, and the selected one says Join."
                : "Every event this day says Join, and no row is selected."
        }
        switch mark {
        case "Join": return "Join is on some events this day, and the selected one says Join."
        case "Plain": return "Join is on some events this day, and the selected one does not say Join."
        default: return "Join is on some events this day, and no row is selected."
        }
    }

    public static func known(row: String, mark: String) -> Bool {
        guard rows.contains(row), marks.contains(mark) else { return false }
        switch row {
        case "Empty": return mark == "Hidden"
        case "None": return mark == "Hidden" || mark == "Plain"
        case "All": return mark == "Hidden" || mark == "Join"
        case "Some": return true
        default: return false
        }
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

public struct CalendarJoinDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// Every event saying Join while the selected one is plain draws Can't. Otherwise Join, then the two facts.
    public static func plan(row: String, mark: String) -> CalendarJoinDraw {
        guard CalendarJoinAsk.known(row: row, mark: mark) else { return make(lines: ["Can't"]) }
        return make(lines: ["Row: \(row)", "Mark: \(mark)"])
    }

    /// The short line beside the bolt. The first beat says Join.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Join" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Join"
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

    private static func make(lines: [String]) -> CalendarJoinDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Join"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return CalendarJoinDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
