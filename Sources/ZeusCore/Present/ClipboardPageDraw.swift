import Foundation

/// A spoken check of the clipboard page, and the cards drawn while Zeus answers it.
///
/// An empty clipboard hides Clear and says the page is empty. When clips are kept, Clear stays
/// on the page even if the chip and the search leave the visible list empty.
/// The words on a clip stay unspoken. Nothing is copied or cleared.
public enum ClipboardPageAsk {
    public static let unread = "I can't read the clipboard page."
    public static let stores = ["Empty", "Holding"]
    public static let lists = ["Hidden", "Full", "Narrow"]
    public static let clears = ["Hidden", "Shown"]

    /// True for a direct ask about the page. The count, the chip, and the search field are not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["is", "the", "clear", "clipboard", "button", "on", "the", "page"], ["does", "the", "clipboard", "page", "say", "it", "is", "empty"],
             ["clipboard", "page", "settings"], ["how", "is", "the", "clipboard", "page", "set"],
             ["is", "the", "clipboard", "list", "empty", "while", "clips", "are", "kept"], ["is", "the", "clipboard", "page", "holding", "clips"]:
            return true
        default:
            return false
        }
    }

    /// A page the clipboard can show uses that sentence. Anything else is unread.
    public static func line(store: String, list: String, clear: String) -> String {
        guard known(store: store, list: list, clear: clear) else { return unread }
        switch list {
        case "Hidden":
            return "The clipboard page says it is empty, and Clear is hidden."
        case "Narrow":
            return "Clips are kept, the visible list is empty, and Clear is on the page."
        default:
            return "The clipboard page is showing clips, and Clear is on the page."
        }
    }

    public static func known(store: String, list: String, clear: String) -> Bool {
        guard stores.contains(store), lists.contains(list), clears.contains(clear) else { return false }
        if store == "Empty" { return list == "Hidden" && clear == "Hidden" }
        return (list == "Full" || list == "Narrow") && clear == "Shown"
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

public struct ClipboardPageDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// Clear on an empty clipboard draws Can't. Otherwise Page, then the three facts.
    public static func plan(store: String, list: String, clear: String) -> ClipboardPageDraw {
        guard ClipboardPageAsk.known(store: store, list: list, clear: clear) else { return make(lines: ["Can't"]) }
        return make(lines: ["Store: \(store)", "List: \(list)", "Clear: \(clear)"])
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

    private static func make(lines: [String]) -> ClipboardPageDraw {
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
        return ClipboardPageDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
