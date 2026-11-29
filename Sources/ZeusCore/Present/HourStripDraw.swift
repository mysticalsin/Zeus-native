import Foundation

/// A spoken check of the forecast hour strip, and the cards drawn while Zeus answers it.
///
/// How many hours the forecast has, and whether the strip fits every one.
/// The sky, the humidity, the wind, and the city stay their own asks. Nothing is fetched.
public enum HourStripAsk {
    public static let unread = "I can't read the hour strip."
    public static let sees = ["Missing", "Empty", "Ready"]
    /// The hour strip draws at most this many hours.
    public static let shown = 8

    /// True for a direct ask about the hour strip. The sky is not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["how", "many", "forecast", "hours"], ["does", "the", "hour", "strip", "fit"],
             ["forecast", "hour", "settings"], ["is", "the", "hour", "strip", "cut", "off"],
             ["how", "is", "the", "hour", "strip", "set"], ["are", "there", "more", "hours", "than", "the", "strip"]:
            return true
        default:
            return false
        }
    }

    /// A missing forecast hides the strip. An empty forecast has no hours. A ready strip fits eight.
    public static func line(see: String, count: String, strip: String) -> String {
        guard known(see: see, count: count, strip: strip) else { return unread }
        switch see {
        case "Missing":
            return "The forecast isn't ready, so the hour strip is hidden."
        case "Empty":
            return "The forecast has no hours."
        default:
            guard let hours = Int(count) else { return unread }
            let store = hours == 1 ? "The forecast has 1 hour" : "The forecast has \(hours) hours"
            if strip == "All" {
                return hours == 1 ? "\(store), and the strip has it." : "\(store), and the strip has all of them."
            }
            return "\(store), and the strip has the first \(shown)."
        }
    }

    public static func known(see: String, count: String, strip: String) -> Bool {
        switch see {
        case "Missing":
            return count == "Hidden" && strip == "Hidden"
        case "Empty":
            return count == "0" && strip == "None"
        case "Ready":
            guard let hours = number(count), hours >= 1 else { return false }
            return hours > shown ? strip == "Some" : strip == "All"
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

public struct HourStripDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// A strip word that does not match the count draws Can't.
    public static func plan(see: String, count: String, strip: String) -> HourStripDraw {
        guard HourStripAsk.known(see: see, count: count, strip: strip) else { return make(lines: ["Can't"]) }
        return make(lines: ["See: \(see)", "Count: \(count)", "Strip: \(strip)"])
    }

    /// The short line beside the bolt. The first beat says Hours.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Hours" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Hours"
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

    private static func make(lines: [String]) -> HourStripDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Hours"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return HourStripDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
