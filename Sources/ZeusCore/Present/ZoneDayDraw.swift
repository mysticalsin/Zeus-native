import Foundation

/// A spoken check of the day marks on the Home world clock, and the cards drawn while Zeus answers it.
///
/// The card is off Home, or it is showing one to three cities. Those cities can share today,
/// sit a day ahead, sit a day behind, or be split. City names and clock times stay unspoken.
/// Nothing is changed.
public enum ZoneDayAsk {
    public static let unread = "I can't read the world clock days."
    public static let sees = ["Off", "On"]
    public static let shifts = ["Hidden", "Same", "Ahead", "Behind", "Mixed"]
    /// The card draws at most this many cities.
    public static let shown = 3

    /// True for a direct ask about the day marks. The city names are not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["is", "the", "world", "clock", "card", "on", "home"], ["are", "the", "world", "clock", "days", "split"],
             ["world", "clock", "day", "settings"], ["how", "is", "the", "world", "clock", "day", "row", "set"],
             ["is", "a", "world", "clock", "city", "a", "day", "ahead"], ["is", "a", "world", "clock", "city", "a", "day", "behind"]:
            return true
        default:
            return false
        }
    }

    /// Off hides the row. A row of one to three cities is the same day, ahead, behind, or split.
    public static func line(see: String, rows: String, shift: String) -> String {
        guard known(see: see, rows: rows, shift: shift) else { return unread }
        if see == "Off" { return "The world clock card is not on Home." }
        guard let count = Int(rows) else { return unread }
        let store = count == 1 ? "1 city" : "\(count) cities"
        switch shift {
        case "Same":
            return count == 1
                ? "The world clock card has 1 city, and it is on today."
                : "The world clock card has \(store), and they are all on today."
        case "Ahead":
            return "The world clock card has \(store), and at least one is a day ahead."
        case "Behind":
            return "The world clock card has \(store), and at least one is a day behind."
        default:
            return "The world clock card has \(store), and the days are split."
        }
    }

    public static func known(see: String, rows: String, shift: String) -> Bool {
        switch see {
        case "Off":
            return rows == "Hidden" && shift == "Hidden"
        case "On":
            guard let count = number(rows), shifts.contains(shift), shift != "Hidden" else { return false }
            return shift == "Mixed" ? count >= 2 : true
        default:
            return false
        }
    }

    private static func number(_ value: String) -> Int? {
        guard let number = Int(value), (1...shown).contains(number), String(number) == value else { return nil }
        return number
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

public struct ZoneDayDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// A split day on one city draws Can't.
    public static func plan(see: String, rows: String, shift: String) -> ZoneDayDraw {
        guard ZoneDayAsk.known(see: see, rows: rows, shift: shift) else { return make(lines: ["Can't"]) }
        return make(lines: ["See: \(see)", "Rows: \(rows)", "Shift: \(shift)"])
    }

    /// The short line beside the bolt. The first beat says Zones.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Zones" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Zones"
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

    private static func make(lines: [String]) -> ZoneDayDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Zones"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return ZoneDayDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
