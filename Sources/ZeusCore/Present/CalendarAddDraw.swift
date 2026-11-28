import Foundation

/// A spoken check of the calendar add line, and the cards drawn while Zeus answers it.
///
/// The line is empty or typed. The note is absent, asking for a day and a time, saying access is off,
/// saying an event was added, or saying it could not add that. The words stay unspoken. Nothing is added.
public enum CalendarAddAsk {
    public static let unread = "I can't read the calendar add line."
    public static let lines = ["Empty", "Typed"]
    public static let notes = ["None", "Guide", "Access", "Added", "Problem"]

    /// True for a direct ask about the add note. The typed words are not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "does", "the", "calendar", "add", "note", "say"], ["is", "the", "calendar", "add", "note", "about", "access"],
             ["calendar", "add", "note", "settings"], ["how", "is", "the", "calendar", "add", "note", "set"],
             ["did", "the", "calendar", "add", "note", "say", "it", "was", "added"], ["is", "the", "calendar", "add", "line", "clear"]:
            return true
        default:
            return false
        }
    }

    /// An empty line with no note is clear. Any other pair names the line and the note kind.
    public static func line(field: String, note: String) -> String {
        guard known(field: field, note: note) else { return unread }
        if field == "Empty", note == "None" { return "The calendar add line is clear." }
        let typed = field == "Typed" ? "A calendar event is typed" : "The calendar add line is empty"
        return "\(typed), and \(noteLine(note))."
    }

    public static func known(field: String, note: String) -> Bool {
        lines.contains(field) && notes.contains(note)
    }

    private static func noteLine(_ note: String) -> String {
        switch note {
        case "None": "there is no note yet"
        case "Guide": "the note asks for a day and a time"
        case "Access": "the note says access is off"
        case "Added": "the note says an event was added"
        default: "the note says it could not add that"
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

public struct CalendarAddDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// An unknown note draws Can't.
    public static func plan(field: String, note: String) -> CalendarAddDraw {
        guard CalendarAddAsk.known(field: field, note: note) else { return make(lines: ["Can't"]) }
        return make(lines: ["Line: \(field)", "Note: \(note)"])
    }

    /// The short line beside the bolt. The first beat says Add.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Add" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Add"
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

    private static func make(lines: [String]) -> CalendarAddDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Add"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return CalendarAddDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
