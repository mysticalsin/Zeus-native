import Foundation

/// A spoken check of the focus ring, and the cards drawn while Zeus answers it.
///
/// The word in the ring, and how far around the ring has gone.
/// The saved lengths, the rounds finished today, and the time left stay their own asks. Nothing is started.
public enum FocusRingAsk {
    public static let unread = "I can't read the focus ring."
    public static let words = ["Ready", "Focus", "Break", "Paused"]

    /// True for a direct ask about the ring. Starting a round is not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "does", "the", "focus", "ring", "say"], ["how", "far", "around", "is", "the", "focus", "ring"],
             ["focus", "ring", "settings"], ["is", "the", "focus", "ring", "empty"],
             ["how", "is", "the", "focus", "ring", "set"], ["is", "a", "break", "on", "the", "focus", "ring"]:
            return true
        default:
            return false
        }
    }

    /// Ready leaves the ring empty. A focus round, a break, or a pause carries a percent from 0 to 100.
    public static func line(word: String, around: String) -> String {
        guard known(word: word, around: around) else { return unread }
        if word == "Ready" { return "Focus is ready, and the ring is empty." }
        guard let percent = Int(around) else { return unread }
        return "\(lead(word)), and \(place(percent))."
    }

    public static func known(word: String, around: String) -> Bool {
        guard words.contains(word) else { return false }
        if word == "Ready" { return around == "None" }
        return number(around) != nil
    }

    private static func lead(_ word: String) -> String {
        switch word {
        case "Focus": "Focus is running"
        case "Break": "A break is on"
        default: "Focus is paused"
        }
    }

    private static func place(_ percent: Int) -> String {
        switch percent {
        case 0: "the ring is at the start"
        case 100: "the ring is full"
        case 1: "the ring is 1 percent around"
        default: "the ring is \(percent) percent around"
        }
    }

    private static func number(_ value: String) -> Int? {
        guard let number = Int(value), (0...100).contains(number), String(number) == value else { return nil }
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

public struct FocusRingDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// A percent on a ready ring, or a percent above 100, draws Can't.
    public static func plan(word: String, around: String) -> FocusRingDraw {
        guard FocusRingAsk.known(word: word, around: around) else { return make(lines: ["Can't"]) }
        return make(lines: ["Word: \(word)", "Around: \(around)"])
    }

    /// The short line beside the bolt. The first beat says Ring.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Ring" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Ring"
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

    private static func make(lines: [String]) -> FocusRingDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Ring"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return FocusRingDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
