import Foundation

/// A spoken check of the reminder buttons, and the cards drawn while Zeus answers it.
///
/// Before access, the button says Allow Reminders or Open Settings. Once reminders are open,
/// each reminder says Flag or Unflag, and Complete is on each one. An empty list hides those.
/// Titles stay unspoken. Nothing is allowed, flagged, or completed.
public enum ReminderButtonAsk {
    public static let unread = "I can't read the reminder buttons."
    public static let gates = ["Ask", "Settings", "Open"]
    public static let flags = ["Hidden", "Flag", "Mixed", "Unflag"]

    /// True for a direct ask about those buttons. The open count and the new line are not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "does", "the", "reminders", "button", "say"], ["is", "allow", "reminders", "on", "the", "page"],
             ["reminders", "button", "settings"], ["how", "is", "the", "reminders", "button", "set"],
             ["does", "a", "reminder", "say", "unflag"], ["is", "complete", "on", "each", "reminder"]:
            return true
        default:
            return false
        }
    }

    /// A button the reminders page can draw uses that sentence. Anything else is unread.
    public static func line(gate: String, flag: String) -> String {
        guard known(gate: gate, flag: flag) else { return unread }
        switch gate {
        case "Ask": return "The button says Allow Reminders."
        case "Settings": return "The button says Open Settings."
        default:
            break
        }
        switch flag {
        case "Flag": return "Every reminder says Flag, and Complete is on each reminder."
        case "Unflag": return "Every reminder says Unflag, and Complete is on each reminder."
        case "Mixed": return "Flag and Unflag are both on the list, and Complete is on each reminder."
        default: return "Reminders are open, and Flag and Complete are hidden."
        }
    }

    public static func known(gate: String, flag: String) -> Bool {
        guard gates.contains(gate), flags.contains(flag) else { return false }
        if gate == "Ask" || gate == "Settings" { return flag == "Hidden" }
        return true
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

public struct ReminderButtonDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// Allow with a flag word draws Can't. Otherwise Remind, then the two facts.
    public static func plan(gate: String, flag: String) -> ReminderButtonDraw {
        guard ReminderButtonAsk.known(gate: gate, flag: flag) else { return make(lines: ["Can't"]) }
        return make(lines: ["Gate: \(gate)", "Flag: \(flag)"])
    }

    /// The short line beside the bolt. The first beat says Remind.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Remind" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Remind"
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

    private static func make(lines: [String]) -> ReminderButtonDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Remind"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return ReminderButtonDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
