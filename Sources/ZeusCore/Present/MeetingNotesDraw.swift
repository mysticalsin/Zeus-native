import Foundation

/// A spoken check of the open meeting notes, and the cards drawn while Zeus answers it.
///
/// How many decisions and how many action items are on the notes that are showing.
/// The words, the saved-meeting count, and a live recording stay their own asks. Nothing is started or deleted.
public enum MeetingNotesAsk {
    public static let unread = "I can't read the meeting notes."
    public static let sees = ["Hidden", "Writing", "Ready"]

    /// True for a direct ask about the open notes. A saved-meeting count is not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["how", "many", "meeting", "decisions"], ["how", "many", "meeting", "action", "items"],
             ["meeting", "notes", "settings"], ["are", "there", "meeting", "decisions"],
             ["how", "are", "the", "meeting", "notes", "set"], ["are", "there", "meeting", "action", "items"]:
            return true
        default:
            return false
        }
    }

    /// Hidden and still-writing notes have no counts. Ready notes count both lists from 0 to 99.
    public static func line(see: String, decisions: String, actions: String) -> String {
        guard known(see: see, decisions: decisions, actions: actions) else { return unread }
        switch see {
        case "Hidden": return "No meeting notes are open."
        case "Writing": return "Meeting notes are still being written."
        default:
            guard let choices = Int(decisions), let tasks = Int(actions) else { return unread }
            return "The meeting notes have \(decisionLine(choices)) and \(actionLine(tasks))."
        }
    }

    public static func known(see: String, decisions: String, actions: String) -> Bool {
        guard sees.contains(see) else { return false }
        if see != "Ready" { return decisions == "Hidden" && actions == "Hidden" }
        return count(decisions) != nil && count(actions) != nil
    }

    private static func count(_ value: String) -> Int? {
        guard let number = Int(value), (0...99).contains(number), String(number) == value else { return nil }
        return number
    }

    private static func decisionLine(_ count: Int) -> String {
        switch count {
        case 0: "no decisions"
        case 1: "1 decision"
        default: "\(count) decisions"
        }
    }

    private static func actionLine(_ count: Int) -> String {
        switch count {
        case 0: "no action items"
        case 1: "1 action item"
        default: "\(count) action items"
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

public struct MeetingNotesDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// A count above 99, or a count while the notes are hidden, draws Can't.
    public static func plan(see: String, decisions: String, actions: String) -> MeetingNotesDraw {
        guard MeetingNotesAsk.known(see: see, decisions: decisions, actions: actions) else { return make(lines: ["Can't"]) }
        return make(lines: ["See: \(see)", "Decisions: \(decisions)", "Actions: \(actions)"])
    }

    /// The short line beside the bolt. The first beat says Notes.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Notes" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Notes"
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

    private static func make(lines: [String]) -> MeetingNotesDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Notes"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return MeetingNotesDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
