import Foundation

/// A spoken check of the clipboard search, and the cards drawn while Zeus answers it.
///
/// Whether a search is typed, and whether it keeps every clip, some, or none.
/// The search words, the clip text, and the kind chips stay their own asks. Nothing is copied or cleared.
public enum ClipSearchAsk {
    public static let unread = "I can't read the clipboard search."
    public static let fields = ["Empty", "Typed"]
    public static let reaches = ["All", "Some", "None"]

    /// True for a direct ask about the search field. The kind chips are not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["is", "the", "clipboard", "search", "empty"], ["is", "a", "clipboard", "search", "typed"],
             ["clipboard", "search", "settings"], ["does", "the", "clipboard", "search", "narrow", "the", "list"],
             ["how", "is", "the", "clipboard", "search", "set"], ["is", "the", "clipboard", "search", "narrowing"]:
            return true
        default:
            return false
        }
    }

    /// An empty field shows everything. A typed field can keep all, some, or none.
    public static func line(field: String, reach: String) -> String {
        guard known(field: field, reach: reach) else { return unread }
        if field == "Empty" { return "The clipboard search is empty, and it is not narrowing the list." }
        switch reach {
        case "All": return "A clipboard search is typed, and every clip still matches."
        case "Some": return "A clipboard search is typed, and only some clips match."
        case "None": return "A clipboard search is typed, and nothing matches."
        default: return unread
        }
    }

    public static func known(field: String, reach: String) -> Bool {
        guard fields.contains(field), reaches.contains(reach) else { return false }
        return field == "Typed" || reach == "All"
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

public struct ClipSearchDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// An empty field that narrows the list draws Can't. Otherwise Search, then the field and the reach.
    public static func plan(field: String, reach: String) -> ClipSearchDraw {
        guard ClipSearchAsk.known(field: field, reach: reach) else { return make(lines: ["Can't"]) }
        return make(lines: ["Field: \(field)", "Reach: \(reach)"])
    }

    /// The short line beside the bolt. The first beat says Search.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Search" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Search"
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

    private static func make(lines: [String]) -> ClipSearchDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Search"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return ClipSearchDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
