import Foundation

/// A spoken check of the Home day row, and the cards drawn while Zeus answers it.
///
/// How many days the forecast has, and whether the row fits every one.
/// The hours, the sky, and the temperatures stay their own asks. Nothing is fetched.
public enum DayRowAsk {
    public static let unread = "I can't read the day row."
    /// The day row draws at most this many days.
    public static let shown = 4

    /// True for a direct ask about the day row. The hour strip is not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["how", "many", "forecast", "days"], ["does", "the", "day", "row", "fit"],
             ["forecast", "day", "settings"], ["is", "the", "day", "row", "cut", "off"],
             ["how", "is", "the", "day", "row", "set"], ["is", "the", "days", "card", "on", "home"]:
            return true
        default:
            return false
        }
    }

    /// Off hides the row. A missing forecast hides it too. An empty forecast is still updating. A ready row fits four.
    public static func line(see: String, count: String, row: String) -> String {
        guard known(see: see, count: count, row: row) else { return unread }
        switch see {
        case "Off":
            return "The day row is not on Home."
        case "Missing":
            return "The forecast isn't ready, so the day row is hidden."
        case "Empty":
            return "The day row is up, and the forecast has no days yet."
        default:
            guard let days = Int(count) else { return unread }
            let store = days == 1 ? "The forecast has 1 day" : "The forecast has \(days) days"
            if row == "All" {
                return days == 1 ? "\(store), and the row has it." : "\(store), and the row has all of them."
            }
            return "\(store), and the row has the first \(shown)."
        }
    }

    public static func known(see: String, count: String, row: String) -> Bool {
        switch see {
        case "Off", "Missing":
            return count == "Hidden" && row == "Hidden"
        case "Empty":
            return count == "0" && row == "None"
        case "Ready":
            guard let days = number(count), days >= 1 else { return false }
            return days > shown ? row == "Some" : row == "All"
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

public struct DayRowDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// A row word that does not match the count draws Can't.
    public static func plan(see: String, count: String, row: String) -> DayRowDraw {
        guard DayRowAsk.known(see: see, count: count, row: row) else { return make(lines: ["Can't"]) }
        return make(lines: ["See: \(see)", "Count: \(count)", "Row: \(row)"])
    }

    /// The short line beside the bolt. The first beat says Days.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Days" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Days"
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

    private static func make(lines: [String]) -> DayRowDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Days"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return DayRowDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
