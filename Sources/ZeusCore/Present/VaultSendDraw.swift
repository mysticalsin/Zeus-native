import Foundation

/// A spoken check of the vault export buttons, and the cards drawn while Zeus answers it.
///
/// Close becomes Stop while an export is running. Otherwise the sheet says Review export,
/// Back and Export selected, New selection, or Check result. Export selected is dim until
/// the preview's sensitive items are acknowledged. Nothing is sent or stopped.
public enum VaultSendAsk {
    public static let unread = "I can't read the vault export button."
    public static let lefts = ["Away", "Close", "Stop"]
    public static let sides = ["Away", "None", "Pick", "Review", "Send", "Wait", "New", "Check", "Retry", "Ask"]

    /// Pairs the sheet can actually draw. Stop hides the other buttons.
    private static let pairs: Set<String> = [
        "Away|Away",
        "Stop|None",
        "Close|Pick",
        "Close|Review",
        "Close|Send",
        "Close|Wait",
        "Close|New",
        "Close|Check",
        "Close|Retry",
        "Close|Ask",
    ]

    /// True for a direct ask about those buttons. The second-brain page and Recordly export stay their own asks.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "does", "the", "vault", "export", "button", "say"],
             ["does", "the", "vault", "export", "button", "say", "stop"],
             ["vault", "export", "button", "settings"],
             ["how", "is", "the", "vault", "export", "button", "set"],
             ["does", "the", "vault", "export", "button", "say", "review", "export"],
             ["is", "the", "vault", "export", "button", "hidden"]:
            return true
        default:
            return false
        }
    }

    /// A pair the sheet can show uses that sentence. Anything else is unread.
    public static func line(left: String, side: String) -> String {
        guard known(left: left, side: side) else { return unread }
        if left == "Away" { return "The vault export buttons are hidden." }
        if left == "Stop" { return "The button says Stop." }
        switch side {
        case "Pick": return "The button says Close, and Review export is dim."
        case "Review": return "The button says Close, and the button says Review export."
        case "Send": return "The button says Close, the button says Back, and the button says Export selected."
        case "Wait": return "The button says Close, the button says Back, and Export selected is dim."
        case "New": return "The button says Close, and the button says New selection."
        case "Check": return "The button says Close, the button says Abandon recovery\u{2026}, and the button says Check result."
        case "Retry": return "The button says Close, the button says Abandon recovery\u{2026}, the button says Check result, and the button says Retry same export."
        default: return "The buttons say Abandon recovery and Keep recovery."
        }
    }

    public static func known(left: String, side: String) -> Bool {
        pairs.contains("\(left)|\(side)")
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

public struct VaultSendDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// An unknown pair draws Can't. Otherwise Send, then the two facts.
    public static func plan(left: String, side: String) -> VaultSendDraw {
        guard VaultSendAsk.known(left: left, side: side) else { return make(lines: ["Can't"]) }
        return make(lines: ["Left: \(left)", "Side: \(side)"])
    }

    /// The short line beside the bolt. The first beat says Send.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Send" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Send"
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

    private static func make(lines: [String]) -> VaultSendDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Send"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return VaultSendDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
