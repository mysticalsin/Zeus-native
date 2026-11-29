import Foundation

/// A spoken check of Scribe's up next card, and the cards drawn while Zeus answers it.
///
/// Whether a meeting is waiting, how many people are listed, and whether the row fits every one.
/// The meeting title and the people's names stay off the card. Nothing is started or fetched.
public enum UpNextAsk {
    public static let unread = "I can't read the up next card."
    /// The people row draws at most this many initials.
    public static let shown = 4

    /// True for a direct ask about the up next card. A live recording is not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["is", "a", "meeting", "waiting", "on", "scribe"], ["how", "many", "people", "are", "on", "the", "up", "next", "card"],
             ["up", "next", "settings"], ["is", "the", "people", "row", "cut", "off"],
             ["how", "is", "the", "up", "next", "card", "set"], ["is", "scribe", "ready", "for", "a", "meeting"]:
            return true
        default:
            return false
        }
    }

    /// Hidden when the idle page is not up. Ready has no meeting. A waiting meeting fits four people.
    public static func line(see: String, people: String, row: String) -> String {
        guard known(see: see, people: people, row: row) else { return unread }
        switch see {
        case "Hidden":
            return "The up next card is not on screen."
        case "Ready":
            return "Scribe is ready, and no meeting is waiting."
        default:
            guard let count = Int(people) else { return unread }
            if count == 0 { return "A meeting is waiting, and no people are listed." }
            let store = count == 1 ? "A meeting is waiting, with 1 person" : "A meeting is waiting, with \(count) people"
            if row == "All" {
                return count == 1 ? "\(store), and the row has them." : "\(store), and the row has all of them."
            }
            return "\(store), and the row has the first \(shown)."
        }
    }

    public static func known(see: String, people: String, row: String) -> Bool {
        switch see {
        case "Hidden", "Ready":
            return people == "Hidden" && row == "Hidden"
        case "Waiting":
            guard let count = number(people) else { return false }
            if count == 0 { return row == "None" }
            return count > shown ? row == "Some" : row == "All"
        default:
            return false
        }
    }

    private static func number(_ value: String) -> Int? {
        guard let number = Int(value), (0...99).contains(number), String(number) == value else { return nil }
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

public struct UpNextDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// A row word that does not match the people count draws Can't.
    public static func plan(see: String, people: String, row: String) -> UpNextDraw {
        guard UpNextAsk.known(see: see, people: people, row: row) else { return make(lines: ["Can't"]) }
        return make(lines: ["See: \(see)", "People: \(people)", "Row: \(row)"])
    }

    /// The short line beside the bolt. The first beat says Wait.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Wait" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Wait"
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

    private static func make(lines: [String]) -> UpNextDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Wait"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return UpNextDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
