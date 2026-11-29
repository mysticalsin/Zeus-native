import Foundation

/// A spoken check of the Memory page buttons, and the cards drawn while Zeus answers it.
///
/// With no page open, Pin, Export, and Delete are hidden. An open page says Pin or Unpin.
/// A global page says Make personal. A personal page says Promote to global, dim while a promotion
/// is open or the page still needs review. Export is dim while that review is waiting.
/// Nothing is pinned, exported, promoted, or deleted.
public enum WikiButtonAsk {
    public static let unread = "I can't read the memory page button."
    public static let pins = ["Away", "Pin", "Unpin"]
    public static let hands = ["Away", "Own", "Soft", "Lift", "Wait", "Send", "Hold"]

    /// True for a direct ask about those buttons. The Scribe memory window stays its own ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "does", "the", "memory", "page", "button", "say"],
             ["does", "the", "memory", "page", "button", "say", "unpin"],
             ["memory", "page", "button", "settings"],
             ["how", "is", "the", "memory", "page", "button", "set"],
             ["does", "the", "memory", "page", "button", "say", "export"],
             ["is", "the", "memory", "page", "button", "hidden"]:
            return true
        default:
            return false
        }
    }

    /// A pair the Memory page can show uses that sentence. Anything else is unread.
    public static func line(pin: String, hand: String) -> String {
        guard known(pin: pin, hand: hand) else { return unread }
        if pin == "Away" { return "The memory page buttons are hidden." }
        let word = pin == "Unpin" ? "Unpin" : "Pin"
        switch hand {
        case "Own":
            return "The button says \(word), the button says Make personal, and the button says Export\u{2026}. Delete is on the page."
        case "Soft":
            return "The button says \(word), the button says Make personal, and Export\u{2026} is dim. Delete is on the page."
        case "Lift":
            return "The button says \(word), the button says Promote to global\u{2026}, and the button says Export\u{2026}. Delete is on the page."
        case "Wait":
            return "The button says \(word), Promote to global\u{2026} is dim, and the button says Export\u{2026}. Promote with these acknowledged is dim, and Cancel is beside it. Delete is on the page."
        case "Send":
            return "The button says \(word), Promote to global\u{2026} is dim, and the button says Export\u{2026}. The button says Promote with these acknowledged, and Cancel is beside it. Delete is on the page."
        default:
            return "The button says \(word), Promote to global\u{2026} is dim, and Export\u{2026} is dim. The button says I've reviewed this. Delete is on the page."
        }
    }

    public static func known(pin: String, hand: String) -> Bool {
        if pin == "Away" || hand == "Away" { return pin == "Away" && hand == "Away" }
        return pins.contains(pin) && hands.contains(hand)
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

public struct WikiButtonDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// An unknown pair draws Can't. Otherwise Page, then the two facts.
    public static func plan(pin: String, hand: String) -> WikiButtonDraw {
        guard WikiButtonAsk.known(pin: pin, hand: hand) else { return make(lines: ["Can't"]) }
        return make(lines: ["Pin: \(pin)", "Hand: \(hand)"])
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

    private static func make(lines: [String]) -> WikiButtonDraw {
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
        return WikiButtonDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
