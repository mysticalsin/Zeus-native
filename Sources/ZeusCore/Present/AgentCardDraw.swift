import Foundation

/// A spoken check of the Home agents card, and the cards drawn while Zeus answers it.
///
/// The card is off Home, or it says nobody is running, or it names how many are listed and how many are working.
/// Names stay unspoken. Nothing is stopped.
public enum AgentCardAsk {
    public static let unread = "I can't read the agents card."
    public static let sees = ["Off", "On"]
    /// A printed count stays inside this many agents.
    public static let limit = 99

    /// True for a direct ask about the agents card. The agent list is not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["is", "the", "agents", "card", "on", "home"], ["what", "does", "the", "agents", "card", "say"],
             ["agents", "card", "settings"], ["how", "is", "the", "agents", "card", "set"],
             ["are", "any", "agents", "working", "on", "the", "home", "card"], ["does", "the", "agents", "card", "say", "nobody", "is", "running"]:
            return true
        default:
            return false
        }
    }

    /// Off hides the counts. Zero listed means nobody is running. Working never exceeds the listed count.
    public static func line(see: String, listed: String, work: String) -> String {
        guard known(see: see, listed: listed, work: work) else { return unread }
        if see == "Off" { return "The agents card is not on Home." }
        guard let agents = Int(listed), let working = Int(work) else { return unread }
        if agents == 0 { return "The agents card says no agents are running." }
        let store = agents == 1 ? "1 agent" : "\(agents) agents"
        return "The agents card says \(store), and \(workLine(working: working, listed: agents))."
    }

    public static func known(see: String, listed: String, work: String) -> Bool {
        switch see {
        case "Off":
            return listed == "Hidden" && work == "Hidden"
        case "On":
            guard let agents = number(listed), let working = number(work), working <= agents else { return false }
            return true
        default:
            return false
        }
    }

    private static func workLine(working: Int, listed: Int) -> String {
        switch working {
        case 0: return "none are working"
        case 1: return listed == 1 ? "that one is working" : "1 is working"
        case listed: return "all of them are working"
        default: return "\(working) are working"
        }
    }

    private static func number(_ value: String) -> Int? {
        guard let number = Int(value), (0...limit).contains(number), String(number) == value else { return nil }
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

public struct AgentCardDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// More workers than listed agents draws Can't.
    public static func plan(see: String, listed: String, work: String) -> AgentCardDraw {
        guard AgentCardAsk.known(see: see, listed: listed, work: work) else { return make(lines: ["Can't"]) }
        return make(lines: ["See: \(see)", "Listed: \(listed)", "Work: \(work)"])
    }

    /// The short line beside the bolt. The first beat says Crew.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Crew" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Crew"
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

    private static func make(lines: [String]) -> AgentCardDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Crew"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return AgentCardDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
