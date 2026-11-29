import Foundation

/// A spoken check of the direct connection buttons, and the cards drawn while Zeus answers it.
///
/// Save key is dim while that row's field is empty. Remove sits beside a row only after a key is saved.
/// Several rows can differ. The keys stay unspoken. Nothing is saved or removed.
public enum DirectButtonAsk {
    public static let unread = "I can't read the direct connection button."
    public static let saves = ["Away", "None", "Dim", "Ready", "Mixed"]
    public static let drops = ["Away", "None", "Hidden", "Some", "Shown"]

    /// Pairs the card can actually draw. A closed card hides both.
    private static let pairs: Set<String> = [
        "Away|Away",
        "None|None",
        "Dim|Hidden", "Dim|Some", "Dim|Shown",
        "Ready|Hidden", "Ready|Some", "Ready|Shown",
        "Mixed|Hidden", "Mixed|Some", "Mixed|Shown",
    ]

    /// True for a direct ask about those buttons. The ElevenLabs voice key stays its own ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "does", "the", "direct", "connection", "button", "say"],
             ["is", "the", "direct", "connection", "save", "button", "dim"],
             ["direct", "connection", "button", "settings"],
             ["how", "is", "the", "direct", "connection", "button", "set"],
             ["is", "remove", "on", "the", "direct", "connection", "card"],
             ["does", "the", "direct", "connection", "button", "say", "save", "key"]:
            return true
        default:
            return false
        }
    }

    /// A pair the card can show uses that sentence. Anything else is unread.
    public static func line(save: String, drop: String) -> String {
        guard known(save: save, drop: drop) else { return unread }
        switch (save, drop) {
        case ("Away", "Away"):
            return "The direct connection buttons are hidden."
        case ("None", "None"):
            return "This page has no key button."
        default:
            return "\(saveSentence(save)) \(dropSentence(drop))"
        }
    }

    public static func known(save: String, drop: String) -> Bool {
        pairs.contains("\(save)|\(drop)")
    }

    private static func saveSentence(_ save: String) -> String {
        switch save {
        case "Ready": "The button says Save key."
        case "Mixed": "Save key is ready on one row and dim on another."
        default: "The button says Save key, and it is dim."
        }
    }

    private static func dropSentence(_ drop: String) -> String {
        switch drop {
        case "Shown": "The button says Remove."
        case "Some": "Remove is on some rows."
        default: "Remove is hidden."
        }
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

public struct DirectButtonDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// An unknown pair draws Can't. Otherwise Direct, then the two facts.
    public static func plan(save: String, drop: String) -> DirectButtonDraw {
        guard DirectButtonAsk.known(save: save, drop: drop) else { return make(lines: ["Can't"]) }
        return make(lines: ["Save: \(save)", "Drop: \(drop)"])
    }

    /// The short line beside the bolt. The first beat says Direct.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Direct" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Direct"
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

    private static func make(lines: [String]) -> DirectButtonDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Direct"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return DirectButtonDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
