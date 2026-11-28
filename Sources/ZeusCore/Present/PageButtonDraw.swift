import Foundation

/// A spoken check of the Recordly window-list pager, and the cards drawn while Zeus answers it.
///
/// Previous page and Next page are hidden until the list has more than one page.
/// On the first page only Next can be pressed. On the last page only Previous can be pressed.
/// In the middle both can be pressed. Nothing is turned or reloaded.
public enum PageButtonAsk {
    public static let unread = "I can't read the recordly page button."
    public static let faces = ["Hidden", "Dim", "Ready"]

    /// Pairs the pager can actually draw. Both dim only happens when the buttons are not on screen.
    private static let pairs: Set<String> = [
        "Hidden|Hidden",
        "Dim|Ready",
        "Ready|Dim",
        "Ready|Ready",
    ]

    /// True for a direct ask about those buttons. The source list stays its own ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "does", "the", "recordly", "page", "button", "say"],
             ["is", "previous", "page", "dim", "on", "recordly"],
             ["recordly", "page", "button", "settings"],
             ["how", "is", "the", "recordly", "page", "button", "set"],
             ["is", "next", "page", "dim", "on", "recordly"],
             ["is", "the", "recordly", "page", "button", "hidden"]:
            return true
        default:
            return false
        }
    }

    /// A pair the pager can show uses that sentence. Anything else is unread.
    public static func line(back: String, next: String) -> String {
        guard known(back: back, next: next) else { return unread }
        switch (back, next) {
        case ("Hidden", "Hidden"):
            return "Previous page and Next page are hidden."
        case ("Dim", "Ready"):
            return "Previous page is dim, and Next page can be pressed."
        case ("Ready", "Dim"):
            return "Previous page can be pressed, and Next page is dim."
        default:
            return "Previous page and Next page can be pressed."
        }
    }

    public static func known(back: String, next: String) -> Bool {
        pairs.contains("\(back)|\(next)")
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

public struct PageButtonDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// An unknown pair draws Can't. Otherwise Page, then the two facts.
    public static func plan(back: String, next: String) -> PageButtonDraw {
        guard PageButtonAsk.known(back: back, next: next) else { return make(lines: ["Can't"]) }
        return make(lines: ["Previous: \(back)", "Next: \(next)"])
    }

    /// The short line beside the bolt. The first beat says Page.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Page" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Page"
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

    private static func make(lines: [String]) -> PageButtonDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Page"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return PageButtonDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
