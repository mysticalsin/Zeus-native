import Foundation

/// A spoken check of the done to-do buttons, and the cards drawn while Zeus answers it.
///
/// With nothing done, Show done and Clear done are hidden. With a finished to-do, the button
/// says Show done or Hide done, and Clear done is on the page. Titles stay unspoken.
/// Nothing is shown, hidden, or cleared.
public enum TodoClearAsk {
    public static let unread = "I can't read the done to-do buttons."
    public static let haves = ["None", "Some"]
    public static let words = ["Hidden", "Show", "Hide"]
    public static let clears = ["Hidden", "Shown"]

    /// True for a direct ask about those buttons. Whether done to-dos are listed is not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "does", "the", "done", "to", "do", "button", "say"], ["is", "clear", "done", "on", "the", "to", "do", "page"],
             ["done", "to", "do", "button", "settings"], ["how", "is", "the", "done", "to", "do", "button", "set"],
             ["does", "the", "to", "do", "button", "say", "show", "done"], ["does", "the", "to", "do", "button", "say", "hide", "done"]:
            return true
        default:
            return false
        }
    }

    /// A footer the to-do page can draw uses that sentence. Anything else is unread.
    public static func line(have: String, word: String, clear: String) -> String {
        guard known(have: have, word: word, clear: clear) else { return unread }
        if have == "None" { return "No to-do is done, so Show done and Clear done are hidden." }
        let said = word == "Hide" ? "Hide done" : "Show done"
        return "The button says \(said), and Clear done is on the page."
    }

    public static func known(have: String, word: String, clear: String) -> Bool {
        guard haves.contains(have), words.contains(word), clears.contains(clear) else { return false }
        if have == "None" { return word == "Hidden" && clear == "Hidden" }
        return (word == "Show" || word == "Hide") && clear == "Shown"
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

public struct TodoClearDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// Clear on a page with no finished to-do draws Can't when a word is filled. Otherwise Clear, then the three facts.
    public static func plan(have: String, word: String, clear: String) -> TodoClearDraw {
        guard TodoClearAsk.known(have: have, word: word, clear: clear) else { return make(lines: ["Can't"]) }
        return make(lines: ["Have: \(have)", "Word: \(word)", "Clear: \(clear)"])
    }

    /// The short line beside the bolt. The first beat says Clear.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Clear" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Clear"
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

    private static func make(lines: [String]) -> TodoClearDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Clear"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return TodoClearDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
