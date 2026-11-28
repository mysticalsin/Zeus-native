import Foundation

/// A spoken check of the sticky buttons, and the cards drawn while Zeus answers it.
///
/// With no sticky open, Edit and Tuck are hidden. An open sticky says Edit or Preview, and
/// Tuck into screen edge or Float. Notes can disagree. The words on a note stay unspoken.
/// Nothing is edited, tucked, or floated.
public enum StickyButtonAsk {
    public static let unread = "I can't read the sticky buttons."
    public static let looks = ["Away", "Edit", "Preview", "Mixed"]
    public static let places = ["Away", "Tuck", "Float", "Mixed"]

    /// True for a direct ask about those buttons. How many stickies are saved stays its own ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "does", "the", "sticky", "button", "say"],
             ["does", "the", "sticky", "button", "say", "preview"],
             ["sticky", "button", "settings"],
             ["how", "is", "the", "sticky", "button", "set"],
             ["does", "the", "sticky", "button", "say", "float"],
             ["is", "tuck", "on", "a", "sticky"]:
            return true
        default:
            return false
        }
    }

    /// A pair the open stickies can show uses that sentence. Anything else is unread.
    public static func line(look: String, place: String) -> String {
        guard known(look: look, place: place) else { return unread }
        if look == "Away" { return "No sticky is open, so Edit and Tuck are hidden." }
        return "\(lookWord(look)), and \(placeWord(place))."
    }

    public static func known(look: String, place: String) -> Bool {
        guard looks.contains(look), places.contains(place) else { return false }
        return (look == "Away") == (place == "Away")
    }

    private static func lookWord(_ look: String) -> String {
        switch look {
        case "Preview": "The button says Preview"
        case "Mixed": "Edit and Preview are both on stickies"
        default: "The button says Edit"
        }
    }

    private static func placeWord(_ place: String) -> String {
        switch place {
        case "Float": "the other button says Float"
        case "Mixed": "Float and Tuck are both on stickies"
        default: "the other button says Tuck into screen edge"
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

public struct StickyButtonDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// An unknown pair draws Can't. Otherwise Stick, then the two facts.
    public static func plan(look: String, place: String) -> StickyButtonDraw {
        guard StickyButtonAsk.known(look: look, place: place) else { return make(lines: ["Can't"]) }
        return make(lines: ["Look: \(look)", "Place: \(place)"])
    }

    /// The short line beside the bolt. The first beat says Stick.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Stick" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Stick"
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

    private static func make(lines: [String]) -> StickyButtonDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Stick"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return StickyButtonDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
