import Foundation

/// A spoken check of the Polyglot banner buttons, and the cards drawn while Zeus answers it.
///
/// Download is on when a language pack is needed and not already downloading.
/// Open Settings is on when a notice can open a permission pane. The two can be on separately.
/// Language names stay unspoken. Nothing is downloaded or opened.
public enum LangButtonAsk {
    public static let unread = "I can't read the Polyglot banner button."
    public static let packs = ["Away", "Hidden", "Download"]
    public static let panes = ["Away", "Hidden", "Shown"]

    /// Pairs the page can actually draw. A closed page hides both.
    private static let pairs: Set<String> = [
        "Away|Away",
        "Hidden|Hidden",
        "Hidden|Shown",
        "Download|Hidden",
        "Download|Shown",
    ]

    /// True for a direct ask about those buttons. Whether a pack is needed stays its own ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "does", "the", "polyglot", "banner", "button", "say"],
             ["does", "the", "polyglot", "banner", "button", "say", "download"],
             ["polyglot", "banner", "button", "settings"],
             ["how", "is", "the", "polyglot", "banner", "button", "set"],
             ["does", "the", "polyglot", "banner", "button", "say", "open", "settings"],
             ["is", "the", "polyglot", "banner", "button", "hidden"]:
            return true
        default:
            return false
        }
    }

    /// A pair the page can show uses that sentence. Anything else is unread.
    public static func line(pack: String, pane: String) -> String {
        guard known(pack: pack, pane: pane) else { return unread }
        switch (pack, pane) {
        case ("Away", "Away"):
            return "The Polyglot banner buttons are hidden."
        case ("Hidden", "Hidden"):
            return "Download is hidden, and Open Settings is hidden."
        case ("Download", "Hidden"):
            return "The button says Download. Open Settings is hidden."
        case ("Hidden", "Shown"):
            return "Download is hidden, and the button says Open Settings."
        default:
            return "The button says Download, and the button says Open Settings."
        }
    }

    public static func known(pack: String, pane: String) -> Bool {
        pairs.contains("\(pack)|\(pane)")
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

public struct LangButtonDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// An unknown pair draws Can't. Otherwise Lang, then the two facts.
    public static func plan(pack: String, pane: String) -> LangButtonDraw {
        guard LangButtonAsk.known(pack: pack, pane: pane) else { return make(lines: ["Can't"]) }
        return make(lines: ["Pack: \(pack)", "Pane: \(pane)"])
    }

    /// The short line beside the bolt. The first beat says Lang.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Lang" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Lang"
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

    private static func make(lines: [String]) -> LangButtonDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Lang"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return LangButtonDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
