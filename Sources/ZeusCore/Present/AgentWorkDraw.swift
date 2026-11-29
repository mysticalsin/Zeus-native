import Foundation

/// A spoken check of the agent queue, and the cards drawn while Zeus answers it.
///
/// How many agents are working, and how many need you.
/// Names stay off the card. Who is running stays its own ask. Nothing is started or stopped.
public enum AgentWorkAsk {
    public static let unread = "I can't read the agent queue."

    /// True for a direct ask about the queue. Who is running is not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["how", "many", "agents", "are", "working"], ["how", "many", "agents", "need", "me"],
             ["agent", "work", "settings"], ["how", "is", "the", "agent", "work", "set"],
             ["are", "any", "agents", "waiting", "on", "me"], ["how", "many", "agents", "need", "you"]:
            return true
        default:
            return false
        }
    }

    /// Two counts from 0 to 99 use that sentence. Anything else is unread.
    public static func line(work: String, need: String) -> String {
        guard known(work: work, need: need), let working = Int(work), let waiting = Int(need) else { return unread }
        return "\(workLine(working)), and \(needLine(waiting))."
    }

    public static func known(work: String, need: String) -> Bool {
        count(work) != nil && count(need) != nil
    }

    private static func count(_ value: String) -> Int? {
        guard let number = Int(value), (0...99).contains(number), String(number) == value else { return nil }
        return number
    }

    private static func workLine(_ count: Int) -> String {
        switch count {
        case 0: "No agents are working"
        case 1: "1 agent is working"
        default: "\(count) agents are working"
        }
    }

    private static func needLine(_ count: Int) -> String {
        switch count {
        case 0: "none need you"
        case 1: "1 needs you"
        default: "\(count) need you"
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

public struct AgentWorkDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// A count outside 0 to 99 draws Can't. Otherwise Queue, then who is working and who needs you.
    public static func plan(work: String, need: String) -> AgentWorkDraw {
        guard AgentWorkAsk.known(work: work, need: need) else { return make(lines: ["Can't"]) }
        return make(lines: ["Work: \(work)", "Need: \(need)"])
    }

    /// The short line beside the bolt. The first beat says Queue.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Queue" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Queue"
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

    private static func make(lines: [String]) -> AgentWorkDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Queue"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return AgentWorkDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
