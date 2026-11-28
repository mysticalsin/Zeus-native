import Foundation

/// A spoken check of the to-do line, and the cards drawn while Zeus answers it.
///
/// Whether a to-do is typed, and how many suggestions are showing.
/// The words, the open count, and done items stay their own asks. Nothing is added.
public enum TodoLineAsk {
    public static let unread = "I can't read the to-do line."
    public static let drafts = ["Empty", "Typed"]

    /// True for a direct ask about the to-do line. The open count is not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["is", "the", "to", "do", "line", "empty"], ["is", "a", "to", "do", "typed"],
             ["how", "many", "to", "do", "suggestions"], ["to", "do", "line", "settings"],
             ["how", "is", "the", "to", "do", "line", "set"], ["are", "there", "to", "do", "suggestions"]:
            return true
        default:
            return false
        }
    }

    /// A known line and a suggestion count from 0 to 3 use that sentence.
    public static func line(draft: String, ideas: String) -> String {
        guard known(draft: draft, ideas: ideas), let count = Int(ideas) else { return unread }
        let typed = draft == "Typed" ? "A to-do is typed" : "The to-do line is empty"
        return "\(typed), and \(ideaLine(count))."
    }

    public static func known(draft: String, ideas: String) -> Bool {
        guard drafts.contains(draft), let count = Int(ideas), (0...3).contains(count), String(count) == ideas else { return false }
        return true
    }

    private static func ideaLine(_ count: Int) -> String {
        switch count {
        case 0: "there are no suggestions"
        case 1: "there is 1 suggestion"
        default: "there are \(count) suggestions"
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

public struct TodoLineDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// A suggestion count outside 0 to 3 draws Can't. Otherwise Line, then the field and the suggestions.
    public static func plan(draft: String, ideas: String) -> TodoLineDraw {
        guard TodoLineAsk.known(draft: draft, ideas: ideas) else { return make(lines: ["Can't"]) }
        return make(lines: ["Line: \(draft)", "Ideas: \(ideas)"])
    }

    /// The short line beside the bolt. The first beat says Line.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Line" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Line"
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

    private static func make(lines: [String]) -> TodoLineDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Line"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return TodoLineDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
