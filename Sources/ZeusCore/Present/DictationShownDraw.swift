import Foundation

/// A spoken check of the dictation history list, and the cards drawn while Zeus answers it.
///
/// How many dictations are saved, and whether the history shows every one.
/// The words, today's count, and how long they are kept stay their own asks. Nothing is copied or deleted.
public enum DictationShownAsk {
    public static let unread = "I can't read the dictation history."
    public static let lists = ["All", "Some"]
    /// The history draws at most this many dictations.
    public static let shown = 20

    /// True for a direct ask about the visible history. The saved-today count is not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["does", "the", "dictation", "history", "show", "every", "one"], ["how", "many", "dictations", "are", "on", "the", "history", "list"],
             ["dictation", "history", "settings"], ["is", "the", "dictation", "history", "cut", "off"],
             ["how", "is", "the", "dictation", "history", "set"], ["does", "the", "history", "leave", "dictations", "out"]:
            return true
        default:
            return false
        }
    }

    /// A count up to 20 shows every dictation. A higher count, up to 999, shows the first twenty.
    public static func line(saved: String, list: String) -> String {
        guard known(saved: saved, list: list), let kept = Int(saved) else { return unread }
        if kept == 0 { return "No dictations are in the history." }
        let store = kept == 1 ? "1 dictation is in the history" : "\(kept) dictations are in the history"
        if list == "All" {
            return kept == 1 ? "\(store), and the list shows it." : "\(store), and the list shows all of them."
        }
        return "\(store), and the list shows \(shown) of them."
    }

    public static func known(saved: String, list: String) -> Bool {
        guard lists.contains(list), let kept = number(saved) else { return false }
        return kept > shown ? list == "Some" : list == "All"
    }

    private static func number(_ value: String) -> Int? {
        guard let number = Int(value), (0...999).contains(number), String(number) == value else { return nil }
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

public struct DictationShownDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// A count above 999, or a list word that does not match how many fit, draws Can't.
    public static func plan(saved: String, list: String) -> DictationShownDraw {
        guard DictationShownAsk.known(saved: saved, list: list) else { return make(lines: ["Can't"]) }
        return make(lines: ["Saved: \(saved)", "List: \(list)"])
    }

    /// The short line beside the bolt. The first beat says History.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "History" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "History"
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

    private static func make(lines: [String]) -> DictationShownDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "History"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return DictationShownDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
