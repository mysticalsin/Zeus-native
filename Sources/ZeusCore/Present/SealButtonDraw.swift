import Foundation

/// A spoken check of the validate button, and the cards drawn while Zeus answers it.
///
/// Validate is on the voice provider row, and it is dim while the field is empty or a check is running.
/// Remove sits beside it only after a key is saved. The local voice hides that row.
/// Nothing is checked, tested, or removed.
public enum SealButtonAsk {
    public static let unread = "I can't read the validate button."
    public static let sees = ["Away", "Quiet", "Dim", "Ready"]
    public static let drops = ["Away", "Quiet", "Hidden", "Shown"]

    /// Pairs the voice page can actually draw. A closed page hides both, and the local voice hides the row.
    private static let pairs: Set<String> = [
        "Away|Away",
        "Quiet|Quiet",
        "Dim|Hidden",
        "Dim|Shown",
        "Ready|Hidden",
        "Ready|Shown",
    ]

    /// True for a direct ask about that button. The test voice and the key buttons stay their own asks.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "does", "the", "validate", "button", "say"],
             ["does", "the", "validate", "button", "say", "validate"],
             ["validate", "button", "settings"],
             ["how", "is", "the", "validate", "button", "set"],
             ["is", "remove", "on", "the", "voice", "provider", "row"],
             ["is", "the", "validate", "button", "hidden"]:
            return true
        default:
            return false
        }
    }

    /// A pair the page can show uses that sentence. Anything else is unread.
    public static func line(see: String, drop: String) -> String {
        guard known(see: see, drop: drop) else { return unread }
        switch (see, drop) {
        case ("Away", "Away"):
            return "The validate button is hidden."
        case ("Quiet", "Quiet"):
            return "The voice provider row is hidden, so Validate and Remove are hidden."
        case ("Dim", "Hidden"):
            return "Validate is dim, and Remove is hidden."
        case ("Dim", "Shown"):
            return "Validate is dim, and the button says Remove."
        case ("Ready", "Hidden"):
            return "The button says Validate, and Remove is hidden."
        default:
            return "The buttons say Validate and Remove."
        }
    }

    public static func known(see: String, drop: String) -> Bool {
        pairs.contains("\(see)|\(drop)")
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

public struct SealButtonDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// An unknown pair draws Can't. Otherwise Seal, then the two facts.
    public static func plan(see: String, drop: String) -> SealButtonDraw {
        guard SealButtonAsk.known(see: see, drop: drop) else { return make(lines: ["Can't"]) }
        return make(lines: ["See: \(see)", "Drop: \(drop)"])
    }

    /// The short line beside the bolt. The first beat says Seal.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Seal" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Seal"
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

    private static func make(lines: [String]) -> SealButtonDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Seal"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return SealButtonDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
