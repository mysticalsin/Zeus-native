import Foundation

/// A spoken check of the calendar side panel, and the cards drawn while Zeus answers it.
///
/// An open event is all day or timed, and it can be joined or not.
/// With no event open, the side list is hidden, clear, or showing reminders.
/// Event names, places, and reminder titles stay off the card. Nothing is opened, joined, or fetched.
public enum CalendarSideAsk {
    public static let unread = "I can't read the calendar side."
    /// The side list draws at most this many reminders.
    public static let shown = 6

    /// True for a direct ask about the side panel. The picked day is not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["is", "the", "open", "event", "all", "day"], ["can", "the", "open", "event", "be", "joined"],
             ["calendar", "side", "settings"], ["how", "many", "reminders", "are", "in", "the", "side", "list"],
             ["how", "is", "the", "calendar", "side", "set"], ["is", "the", "calendar", "side", "list", "clear"]:
            return true
        default:
            return false
        }
    }

    /// An event carries its span and join. A list is hidden, clear, complete, or cut at six.
    public static func line(pane: String, body: String, tail: String) -> String {
        guard known(pane: pane, body: body, tail: tail) else { return unread }
        switch (pane, body, tail) {
        case ("Event", "All", "Join"):
            return "An event is open. It is all day, and it can be joined."
        case ("Event", "All", "Plain"):
            return "An event is open. It is all day, and it cannot be joined."
        case ("Event", "Timed", "Join"):
            return "An event is open. It has a time, and it can be joined."
        case ("Event", "Timed", "Plain"):
            return "An event is open. It has a time, and it cannot be joined."
        case ("List", "Off", "Hidden"):
            return "No event is open. Reminders access is off, so the side list is hidden."
        case ("List", "Clear", "None"):
            return "No event is open, and the side list is clear."
        case ("List", "Part", "6"):
            return "No event is open. The side list shows 6 reminders, and more are waiting."
        case ("List", "Full", _):
            guard let count = Int(tail) else { return unread }
            let store = count == 1 ? "1 reminder is in the side list" : "\(count) reminders are in the side list"
            return "No event is open. \(store)."
        default:
            return unread
        }
    }

    public static func known(pane: String, body: String, tail: String) -> Bool {
        switch pane {
        case "Event":
            return (body == "All" || body == "Timed") && (tail == "Join" || tail == "Plain")
        case "List":
            switch body {
            case "Off": return tail == "Hidden"
            case "Clear": return tail == "None"
            case "Full":
                guard let count = number(tail) else { return false }
                return (1...shown).contains(count)
            case "Part": return tail == String(shown)
            default: return false
            }
        default:
            return false
        }
    }

    private static func number(_ value: String) -> Int? {
        guard let number = Int(value), String(number) == value else { return nil }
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

public struct CalendarSideDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// A tail that does not belong on that pane draws Can't.
    public static func plan(pane: String, body: String, tail: String) -> CalendarSideDraw {
        guard CalendarSideAsk.known(pane: pane, body: body, tail: tail) else { return make(lines: ["Can't"]) }
        return make(lines: ["Pane: \(pane)", "Body: \(body)", "Tail: \(tail)"])
    }

    /// The short line beside the bolt. The first beat says Side.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Side" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Side"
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

    private static func make(lines: [String]) -> CalendarSideDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Side"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return CalendarSideDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
