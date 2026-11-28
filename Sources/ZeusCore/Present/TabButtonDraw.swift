import Foundation

/// A spoken check of the top bar tab buttons, and the cards drawn while Zeus answers it.
///
/// Move earlier and Move later are on a tab that is in the row, except Home.
/// A tab that is off can be turned on until the row is full, and then that switch is dim.
/// Tab names stay unspoken. Nothing is moved or switched.
public enum TabButtonAsk {
    public static let unread = "I can't read the tab move button."
    public static let moves = ["Away", "Hidden", "Shown"]
    public static let waits = ["Away", "Ready", "Dim"]

    /// Pairs the tab card can actually draw. A full row still has a tab to move.
    private static let pairs: Set<String> = [
        "Away|Away",
        "Hidden|Ready",
        "Shown|Ready",
        "Shown|Dim",
    ]

    /// True for a direct ask about those buttons. Which tabs are on stays its own ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "does", "the", "tab", "move", "button", "say"],
             ["is", "move", "earlier", "on", "a", "top", "bar", "tab"],
             ["tab", "move", "button", "settings"],
             ["how", "is", "the", "tab", "move", "button", "set"],
             ["is", "a", "top", "bar", "tab", "switch", "dim"],
             ["is", "the", "tab", "move", "button", "hidden"]:
            return true
        default:
            return false
        }
    }

    /// A pair the tab card can show uses that sentence. Anything else is unread.
    public static func line(move: String, wait: String) -> String {
        guard known(move: move, wait: wait) else { return unread }
        if move == "Away" { return "The tab move buttons are hidden." }
        let first = move == "Shown"
            ? "The buttons say Move earlier and Move later"
            : "Move earlier and Move later are hidden"
        let second = wait == "Dim" ? "a tab switch is dim" : "a tab switch can be turned on"
        return "\(first), and \(second)."
    }

    public static func known(move: String, wait: String) -> Bool {
        pairs.contains("\(move)|\(wait)")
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

public struct TabButtonDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// An unknown pair draws Can't. Otherwise Move, then the two facts.
    public static func plan(move: String, wait: String) -> TabButtonDraw {
        guard TabButtonAsk.known(move: move, wait: wait) else { return make(lines: ["Can't"]) }
        return make(lines: ["Move: \(move)", "Wait: \(wait)"])
    }

    /// The short line beside the bolt. The first beat says Move.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Move" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Move"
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

    private static func make(lines: [String]) -> TabButtonDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Move"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return TabButtonDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
