import Foundation

/// A spoken check of the stickies, and the cards drawn while Zeus answers it.
///
/// How many are saved, and how many are tucked on a screen edge. The rest float.
/// A note's words stay off the card. Nothing is created, opened, or deleted.
public enum StickyBoardAsk {
    public static let unread = "I can't read the stickies."

    /// True for a direct ask about the saved stickies. The second brain is not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["how", "many", "stickies", "are", "saved"], ["are", "any", "stickies", "on", "the", "edge"],
             ["sticky", "note", "settings"], ["how", "are", "stickies", "set"],
             ["is", "a", "sticky", "tucked", "away"], ["how", "many", "stickies", "are", "floating"]:
            return true
        default:
            return false
        }
    }

    /// Two counts from 0 to 999, with the edge count no higher than the saved count.
    public static func line(saved: String, edge: String) -> String {
        guard known(saved: saved, edge: edge), let notes = Int(saved), let tucked = Int(edge) else { return unread }
        if notes == 0 { return "No stickies are saved." }
        let kept = notes == 1 ? "1 sticky is saved" : "\(notes) stickies are saved"
        return "\(kept), and \(place(notes: notes, tucked: tucked))."
    }

    public static func known(saved: String, edge: String) -> Bool {
        guard let notes = count(saved), let tucked = count(edge), tucked <= notes else { return false }
        return true
    }

    private static func count(_ value: String) -> Int? {
        guard let number = Int(value), (0...999).contains(number), String(number) == value else { return nil }
        return number
    }

    private static func place(notes: Int, tucked: Int) -> String {
        if tucked == 0 { return notes == 1 ? "it is floating" : "all are floating" }
        if tucked == notes { return notes == 1 ? "it is tucked on a screen edge" : "all are tucked on a screen edge" }
        if tucked == 1 { return "1 is tucked on a screen edge" }
        return "\(tucked) are tucked on a screen edge"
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

public struct StickyBoardDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// A count outside 0 to 999, or an edge count above the saved count, draws Can't.
    public static func plan(saved: String, edge: String) -> StickyBoardDraw {
        guard StickyBoardAsk.known(saved: saved, edge: edge) else { return make(lines: ["Can't"]) }
        return make(lines: ["Saved: \(saved)", "Edge: \(edge)"])
    }

    /// The short line beside the bolt. The first beat says Stickies.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Stickies" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Stickies"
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

    private static func make(lines: [String]) -> StickyBoardDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Stickies"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return StickyBoardDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
