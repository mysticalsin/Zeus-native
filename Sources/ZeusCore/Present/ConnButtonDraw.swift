import Foundation

/// A spoken check of the connection buttons, and the cards drawn while Zeus answers it.
///
/// Reset filters is on the open connections sheet, and it is dim until a filter is set.
/// Dismiss is on only while a notice is waiting. Done stays beside them. Nothing is reset or dismissed.
public enum ConnButtonAsk {
    public static let unread = "I can't read the connection button."
    public static let resets = ["Away", "Dim", "Ready"]
    public static let drops = ["Away", "Hidden", "Shown"]

    /// Pairs the sheet can actually draw. A closed sheet hides both.
    private static let pairs: Set<String> = [
        "Away|Away",
        "Dim|Hidden",
        "Dim|Shown",
        "Ready|Hidden",
        "Ready|Shown",
    ]

    /// True for a direct ask about those buttons. The Memory bar and the page actions stay their own asks.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "does", "the", "connection", "button", "say"],
             ["is", "reset", "filters", "dim"],
             ["connection", "button", "settings"],
             ["how", "is", "the", "connection", "button", "set"],
             ["does", "the", "connection", "button", "say", "dismiss"],
             ["is", "the", "connection", "button", "hidden"]:
            return true
        default:
            return false
        }
    }

    /// A pair the sheet can show uses that sentence. Anything else is unread.
    public static func line(reset: String, drop: String) -> String {
        guard known(reset: reset, drop: drop) else { return unread }
        if reset == "Away" { return "The connection buttons are hidden." }
        let first = reset == "Dim" ? "Reset filters is dim" : "The button says Reset filters"
        let second = drop == "Shown" ? "the button says Dismiss" : "Dismiss is hidden"
        return "\(first), and \(second). The button says Done."
    }

    public static func known(reset: String, drop: String) -> Bool {
        pairs.contains("\(reset)|\(drop)")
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

public struct ConnButtonDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// An unknown pair draws Can't. Otherwise Link, then the two facts.
    public static func plan(reset: String, drop: String) -> ConnButtonDraw {
        guard ConnButtonAsk.known(reset: reset, drop: drop) else { return make(lines: ["Can't"]) }
        return make(lines: ["Reset: \(reset)", "Dismiss: \(drop)"])
    }

    /// The short line beside the bolt. The first beat says Link.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Link" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Link"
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

    private static func make(lines: [String]) -> ConnButtonDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Link"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return ConnButtonDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
