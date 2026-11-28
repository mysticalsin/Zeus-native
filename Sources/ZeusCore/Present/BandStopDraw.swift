import Foundation

/// A spoken check of the equaliser stop buttons, and the cards drawn while Zeus answers it.
///
/// Until per-app sound is checked, Try again and Open System Settings are hidden. Once it is
/// checked, those buttons stay hidden unless shaping has stopped. A silent stop adds Open
/// System Settings beside Try again. App names stay unspoken. Nothing is tapped.
public enum BandStopAsk {
    public static let unread = "I can't read the equaliser stop button."
    public static let sees = ["Away", "Here"]
    public static let words = ["Hidden", "Again", "Both"]

    /// True for a direct ask about those buttons. The live state and the rows stay their own asks.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "does", "the", "equaliser", "stop", "button", "say"], ["does", "the", "equaliser", "stop", "button", "say", "try", "again"],
             ["equaliser", "stop", "button", "settings"], ["how", "is", "the", "equaliser", "stop", "button", "set"],
             ["is", "open", "system", "settings", "on", "the", "equaliser"], ["is", "the", "equaliser", "stop", "button", "hidden"]:
            return true
        default:
            return false
        }
    }

    /// A button row the card can show uses that sentence. Anything else is unread.
    public static func line(see: String, word: String) -> String {
        guard known(see: see, word: word) else { return unread }
        if see == "Away" { return "Per-app sound has not been checked, so Try again and Open System Settings are hidden." }
        switch word {
        case "Hidden": return "Per-app sound is checked, and Try again is hidden."
        case "Both": return "The equaliser stop button says Try again, and Open System Settings is beside it."
        default: return "The equaliser stop button says Try again."
        }
    }

    public static func known(see: String, word: String) -> Bool {
        guard sees.contains(see), words.contains(word) else { return false }
        if see == "Away" { return word == "Hidden" }
        return true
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

public struct BandStopDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// Try again before a check draws Can't. Otherwise Stop, then the two facts.
    public static func plan(see: String, word: String) -> BandStopDraw {
        guard BandStopAsk.known(see: see, word: word) else { return make(lines: ["Can't"]) }
        return make(lines: ["See: \(see)", "Word: \(word)"])
    }

    /// The short line beside the bolt. The first beat says Stop.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Stop" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Stop"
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

    private static func make(lines: [String]) -> BandStopDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Stop"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return BandStopDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
