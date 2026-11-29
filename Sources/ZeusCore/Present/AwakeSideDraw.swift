import Foundation

/// A spoken check of the keep-awake side rows, and the cards drawn while Zeus answers it.
///
/// How many apps are frozen, whether a hotspot is unset, idle, trying, or online, and whether a nudge is off.
/// Names, the hotspot name, and the nudge text stay unspoken. Nothing is started.
public enum AwakeSideAsk {
    public static let unread = "I can't read the keep awake side."
    public static let spots = ["Unset", "Idle", "Trying", "Online", "Other"]
    public static let nudges = ["Off", "Waiting", "Sent"]

    /// True for a direct ask about these rows. The battery, the ending, and the length menu are not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["how", "many", "apps", "are", "frozen", "for", "keep", "awake"], ["is", "the", "keep", "awake", "hotspot", "set"],
             ["keep", "awake", "side", "settings"], ["how", "is", "the", "keep", "awake", "side", "set"],
             ["is", "the", "keep", "awake", "nudge", "off"], ["is", "the", "keep", "awake", "hotspot", "trying"]:
            return true
        default:
            return false
        }
    }

    /// A frozen count from 0 to 99 and known hotspot and nudge rows use that sentence.
    public static func line(freeze: String, spot: String, nudge: String) -> String {
        guard known(freeze: freeze, spot: spot, nudge: nudge), let count = Int(freeze) else { return unread }
        return "\(freezeLine(count)), \(spotLine(spot)), and \(nudgeLine(nudge))."
    }

    public static func known(freeze: String, spot: String, nudge: String) -> Bool {
        number(freeze) != nil && spots.contains(spot) && nudges.contains(nudge)
    }

    private static func freezeLine(_ count: Int) -> String {
        switch count {
        case 0: "No apps are frozen"
        case 1: "1 app is frozen"
        default: "\(count) apps are frozen"
        }
    }

    private static func spotLine(_ spot: String) -> String {
        switch spot {
        case "Unset": "the hotspot is not set"
        case "Idle": "the hotspot is not needed"
        case "Trying": "the hotspot is trying"
        case "Online": "the hotspot is online"
        default: "the hotspot has a note"
        }
    }

    private static func nudgeLine(_ nudge: String) -> String {
        switch nudge {
        case "Waiting": "a nudge has not been sent"
        case "Sent": "a nudge has been sent"
        default: "the nudge is off"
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

public struct AwakeSideDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// A bad count draws Can't. Otherwise Side, then the three facts.
    public static func plan(freeze: String, spot: String, nudge: String) -> AwakeSideDraw {
        guard AwakeSideAsk.known(freeze: freeze, spot: spot, nudge: nudge) else { return make(lines: ["Can't"]) }
        return make(lines: ["Freeze: \(freeze)", "Spot: \(spot)", "Nudge: \(nudge)"])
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

    private static func make(lines: [String]) -> AwakeSideDraw {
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
        return AwakeSideDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
