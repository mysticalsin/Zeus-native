import Foundation

/// A spoken check of the equaliser app rows, and the cards drawn while Zeus answers it.
///
/// Until per-app sound is checked, Playing and the shape switch are hidden. With no apps, the list is empty.
/// Otherwise some, all, or none of the apps are playing, and some, all, or none are left out.
/// App names and the reason stay unspoken. Nothing is tapped or changed.
public enum BandRowAsk {
    public static let unread = "I can't read the equaliser rows."
    public static let books = ["Away", "Empty", "Ready"]
    public static let plays = ["Hidden", "None", "Some", "All"]
    public static let skips = ["Hidden", "None", "Some", "All"]

    /// True for a direct ask about the rows. The live state and the saved preset are not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["is", "an", "equaliser", "app", "playing"], ["are", "any", "equaliser", "apps", "left", "out"],
             ["equaliser", "row", "settings"], ["how", "is", "the", "equaliser", "row", "set"],
             ["is", "the", "shape", "switch", "on", "the", "equaliser", "list"], ["is", "every", "equaliser", "app", "left", "out"]:
            return true
        default:
            return false
        }
    }

    /// A row list the equaliser can draw uses that sentence. Anything else is unread.
    public static func line(book: String, play: String, skip: String) -> String {
        guard known(book: book, play: play, skip: skip) else { return unread }
        if book == "Away" { return "Per-app sound has not been checked, so Playing and the shape switch are hidden." }
        if book == "Empty" { return "No app is on the equaliser list." }
        let heard: String
        switch play {
        case "All": heard = "Every app is playing"
        case "Some": heard = "Some apps are playing"
        default: heard = "No app is playing"
        }
        let left: String
        switch skip {
        case "All": left = "every app is left out, so the shape switch is hidden"
        case "Some": left = "some apps are left out"
        default: left = "every app can be shaped"
        }
        return "\(heard), and \(left)."
    }

    public static func known(book: String, play: String, skip: String) -> Bool {
        guard books.contains(book), plays.contains(play), skips.contains(skip) else { return false }
        if book == "Away" || book == "Empty" { return play == "Hidden" && skip == "Hidden" }
        return (play == "None" || play == "Some" || play == "All") && (skip == "None" || skip == "Some" || skip == "All")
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

public struct BandRowDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// Rows that were not checked with a play word draw Can't. Otherwise Rows, then the three facts.
    public static func plan(book: String, play: String, skip: String) -> BandRowDraw {
        guard BandRowAsk.known(book: book, play: play, skip: skip) else { return make(lines: ["Can't"]) }
        return make(lines: ["Book: \(book)", "Play: \(play)", "Skip: \(skip)"])
    }

    /// The short line beside the bolt. The first beat says Rows.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Rows" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Rows"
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

    private static func make(lines: [String]) -> BandRowDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Rows"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return BandRowDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
