import Foundation

/// A spoken check of the agent list, and the cards drawn while Zeus answers it.
///
/// How many agents are listed, whether Stop all is showing, and whether the picker is open.
/// Names, who is working, and the picker shortcut stay their own asks. Nothing is stopped.
public enum AgentListAsk {
    public static let unread = "I can't read the agent list."
    public static let stops = ["Shown", "Hidden"]
    public static let picks = ["Open", "Closed"]

    /// True for a direct ask about the list. Who is working is not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["how", "many", "agents", "are", "listed"], ["is", "stop", "all", "showing"],
             ["agent", "list", "settings"], ["is", "the", "agent", "picker", "open"],
             ["how", "is", "the", "agent", "list", "set"], ["can", "all", "agents", "be", "stopped"]:
            return true
        default:
            return false
        }
    }

    /// A count up to 99, a known Stop all, and a known picker use that sentence.
    public static func line(count: String, stop: String, pick: String) -> String {
        guard known(count: count, stop: stop, pick: pick), let agents = Int(count) else { return unread }
        let listed: String
        switch agents {
        case 0: listed = "No agents are listed"
        case 1: listed = "1 agent is listed"
        default: listed = "\(agents) agents are listed"
        }
        let button = stop == "Shown" ? "Stop all is showing" : "Stop all is hidden"
        let picker = pick == "Open" ? "the agent picker is open" : "the agent picker is closed"
        return "\(listed). \(button), and \(picker)."
    }

    public static func known(count: String, stop: String, pick: String) -> Bool {
        number(count) != nil && stops.contains(stop) && picks.contains(pick)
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

public struct AgentListDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// A count above 99 draws Can't.
    public static func plan(count: String, stop: String, pick: String) -> AgentListDraw {
        guard AgentListAsk.known(count: count, stop: stop, pick: pick) else { return make(lines: ["Can't"]) }
        return make(lines: ["Count: \(count)", "Stop: \(stop)", "Pick: \(pick)"])
    }

    /// The short line beside the bolt. The first beat says List.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "List" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "List"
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

    private static func make(lines: [String]) -> AgentListDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "List"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return AgentListDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
