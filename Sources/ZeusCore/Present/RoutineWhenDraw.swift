import Foundation

/// A spoken check of when routines run, and the cards drawn while Zeus answers it.
///
/// Days are every day, weekdays, or mixed. The times are morning, afternoon, evening, or split.
/// An empty list and an unreadable file hide the times. Names, prompts, and clock times stay unspoken.
/// Nothing is added or run.
public enum RoutineWhenAsk {
    public static let unread = "I can't read the routine schedule."
    public static let days = ["Empty", "Daily", "Week", "Mixed", "Unread"]
    public static let whens = ["Hidden", "Morning", "Afternoon", "Evening", "Split"]

    /// True for a direct ask about the schedule. The saved count and the history are not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["are", "routines", "set", "for", "weekdays"], ["when", "do", "routines", "run"],
             ["routine", "schedule", "settings"], ["how", "is", "the", "routine", "schedule", "set"],
             ["do", "routines", "run", "every", "day"], ["do", "the", "routine", "times", "split"]:
            return true
        default:
            return false
        }
    }

    /// A schedule the page can show uses that sentence. Anything else is unread.
    public static func line(days: String, when: String) -> String {
        guard known(days: days, when: when) else { return unread }
        switch days {
        case "Unread":
            return "The routine schedule could not be read."
        case "Empty":
            return "No routines are saved, so there is no schedule."
        default:
            return "\(dayLine(days)), and \(whenLine(when))."
        }
    }

    public static func known(days: String, when: String) -> Bool {
        guard Self.days.contains(days), whens.contains(when) else { return false }
        if days == "Empty" || days == "Unread" { return when == "Hidden" }
        return when != "Hidden"
    }

    private static func dayLine(_ days: String) -> String {
        switch days {
        case "Daily": "Every saved routine runs every day"
        case "Week": "Every saved routine runs on weekdays"
        default: "The routine days are mixed"
        }
    }

    private static func whenLine(_ when: String) -> String {
        switch when {
        case "Morning": "they all run in the morning"
        case "Afternoon": "they all run in the afternoon"
        case "Evening": "they all run in the evening"
        default: "the times are split"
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

public struct RoutineWhenDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// A time band on an empty list draws Can't. Otherwise When, then the days and the time of day.
    public static func plan(days: String, when: String) -> RoutineWhenDraw {
        guard RoutineWhenAsk.known(days: days, when: when) else { return make(lines: ["Can't"]) }
        return make(lines: ["Days: \(days)", "When: \(when)"])
    }

    /// The short line beside the bolt. The first beat says When.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "When" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "When"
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

    private static func make(lines: [String]) -> RoutineWhenDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "When"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return RoutineWhenDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
