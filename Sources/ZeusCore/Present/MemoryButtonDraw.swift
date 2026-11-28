import Foundation

/// A spoken check of the Scribe memory window buttons, and the cards drawn while Zeus answers it.
///
/// What Zeus learned is on the open window. Clear search is on only while a search is typed.
/// With is on only while a person can still be picked. Names and the search stay unspoken.
/// Nothing is opened, cleared, or filtered.
public enum MemoryButtonAsk {
    public static let unread = "I can't read the memory window button."
    public static let faces = ["Away", "Hidden", "Shown"]

    /// Pairs the window can actually draw. A closed window hides both.
    private static let pairs: Set<String> = [
        "Away|Away",
        "Hidden|Hidden",
        "Shown|Hidden",
        "Hidden|Shown",
        "Shown|Shown",
    ]

    /// True for a direct ask about those buttons. The saved pages stay their own ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "does", "the", "memory", "window", "button", "say"],
             ["is", "clear", "search", "on", "the", "memory", "window"],
             ["memory", "window", "button", "settings"],
             ["how", "is", "the", "memory", "window", "button", "set"],
             ["is", "with", "on", "the", "memory", "window"],
             ["is", "the", "memory", "window", "button", "hidden"]:
            return true
        default:
            return false
        }
    }

    /// A pair the window can show uses that sentence. Anything else is unread.
    public static func line(clear: String, with: String) -> String {
        guard known(clear: clear, with: with) else { return unread }
        if clear == "Away" { return "The memory window is closed, so Clear search and With are hidden." }
        switch (clear, with) {
        case ("Hidden", "Hidden"):
            return "The button says What Zeus learned, and Clear search and With are hidden."
        case ("Shown", "Hidden"):
            return "The button says What Zeus learned, and Clear search is on the page. With is hidden."
        case ("Hidden", "Shown"):
            return "The button says What Zeus learned, and Clear search is hidden. The menu says With."
        default:
            return "The button says What Zeus learned, and Clear search is on the page. The menu says With."
        }
    }

    public static func known(clear: String, with: String) -> Bool {
        pairs.contains("\(clear)|\(with)")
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

public struct MemoryButtonDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// An unknown pair draws Can't. Otherwise Memory, then the two facts.
    public static func plan(clear: String, with: String) -> MemoryButtonDraw {
        guard MemoryButtonAsk.known(clear: clear, with: with) else { return make(lines: ["Can't"]) }
        return make(lines: ["Clear: \(clear)", "With: \(with)"])
    }

    /// The short line beside the bolt. The first beat says Memory.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Memory" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Memory"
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

    private static func make(lines: [String]) -> MemoryButtonDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Memory"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return MemoryButtonDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
