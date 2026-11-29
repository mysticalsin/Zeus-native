import Foundation

/// A spoken check of the shuffle and repeat buttons, and the cards drawn while Zeus answers it.
///
/// Each button is missing, ready, or waiting until the player answers. Whether shuffle is on,
/// and the play button, stay their own asks. Nothing is shuffled or repeated.
public enum ModeButtonAsk {
    public static let unread = "I can't read the shuffle and repeat buttons."
    public static let mixes = ["Hidden", "Ready", "Dim"]
    public static let agains = ["Hidden", "Ready", "Dim"]

    /// True for a direct ask about those buttons. Shuffle being on is not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["is", "the", "shuffle", "button", "on", "the", "music", "page"], ["is", "the", "repeat", "button", "dim"],
             ["music", "mode", "button", "settings"], ["how", "is", "the", "music", "mode", "button", "set"],
             ["is", "shuffle", "waiting", "to", "be", "read", "on", "the", "music", "page"], ["is", "the", "repeat", "button", "on", "the", "music", "page"]:
            return true
        default:
            return false
        }
    }

    /// Two button faces the music page can draw use that sentence. Anything else is unread.
    public static func line(mix: String, again: String) -> String {
        guard known(mix: mix, again: again) else { return unread }
        if mix == "Hidden", again == "Hidden" { return "Shuffle and Repeat are not on the music page." }
        if mix == "Ready", again == "Ready" { return "Shuffle and Repeat are ready on the music page." }
        if mix == "Dim", again == "Dim" { return "Shuffle and Repeat are on the music page, and both are waiting to be read." }
        return "\(face("Shuffle", mix)), and \(face("Repeat", again))."
    }

    public static func known(mix: String, again: String) -> Bool {
        mixes.contains(mix) && agains.contains(again)
    }

    private static func face(_ name: String, _ word: String) -> String {
        switch word {
        case "Hidden": "\(name) is not on the music page"
        case "Dim": "\(name) is waiting to be read"
        default: "\(name) is ready"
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

public struct ModeButtonDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// A button face the page cannot draw uses Can't. Otherwise Modes, then the two facts.
    public static func plan(mix: String, again: String) -> ModeButtonDraw {
        guard ModeButtonAsk.known(mix: mix, again: again) else { return make(lines: ["Can't"]) }
        return make(lines: ["Mix: \(mix)", "Again: \(again)"])
    }

    /// The short line beside the bolt. The first beat says Modes.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Modes" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Modes"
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

    private static func make(lines: [String]) -> ModeButtonDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Modes"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return ModeButtonDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
