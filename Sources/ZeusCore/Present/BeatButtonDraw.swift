import Foundation

/// A spoken check of the explanation playback buttons, and the cards drawn while Zeus answers it.
///
/// Next caption, Pause, or Resume on the left. Stop, Return to scene, or Replay completed beats on the right.
/// A dim button cannot be pressed. Narration settings stay their own ask. Nothing is played or stopped.
public enum BeatButtonAsk {
    public static let unread = "I can't read the explanation playback buttons."
    public static let leads = ["Away", "Next", "Soft", "Pause", "Hold", "Resume", "Rest"]
    public static let tails = ["Away", "Stop", "Halt", "Return", "Back", "Replay", "Dim"]

    /// Pairs the playback bar can actually draw.
    private static let pairs: Set<String> = [
        "Away|Away",
        "Next|Return", "Next|Stop",
        "Soft|Return", "Soft|Back", "Soft|Stop", "Soft|Halt", "Soft|Replay", "Soft|Dim",
        "Resume|Return", "Resume|Stop",
        "Rest|Back", "Rest|Halt",
        "Pause|Return", "Pause|Stop",
        "Hold|Return", "Hold|Back", "Hold|Stop", "Hold|Halt",
        "Away|Return", "Away|Back", "Away|Replay", "Away|Dim",
    ]

    /// True for a direct ask about those buttons. Shuffle, repeat, and narration stay their own asks.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "does", "the", "explanation", "playback", "button", "say"],
             ["does", "the", "explanation", "playback", "button", "say", "pause"],
             ["explanation", "playback", "button", "settings"],
             ["how", "is", "the", "explanation", "playback", "button", "set"],
             ["does", "the", "explanation", "playback", "button", "say", "replay", "completed", "beats"],
             ["is", "next", "caption", "on", "the", "explanation"]:
            return true
        default:
            return false
        }
    }

    /// A pair the bar can show uses that sentence. Anything else is unread.
    public static func line(lead: String, tail: String) -> String {
        guard known(lead: lead, tail: tail) else { return unread }
        if lead == "Away", tail == "Away" { return "The playback buttons are hidden." }
        return "\(leadWord(lead)), and \(tailWord(tail))."
    }

    public static func known(lead: String, tail: String) -> Bool {
        pairs.contains("\(lead)|\(tail)")
    }

    private static func leadWord(_ lead: String) -> String {
        switch lead {
        case "Next": "The button says Next caption"
        case "Soft": "Next caption is dim"
        case "Pause": "The button says Pause"
        case "Hold": "Pause is dim"
        case "Resume": "The button says Resume"
        case "Rest": "Resume is dim"
        default: "The left button is hidden"
        }
    }

    private static func tailWord(_ tail: String) -> String {
        switch tail {
        case "Stop": "the other button says Stop"
        case "Halt": "Stop is dim"
        case "Return": "the other button says Return to scene"
        case "Back": "Return to scene is dim"
        case "Replay": "the other button says Replay completed beats"
        default: "Replay completed beats is dim"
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

public struct BeatButtonDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// An unknown pair draws Can't. Otherwise Beat, then the two facts.
    public static func plan(lead: String, tail: String) -> BeatButtonDraw {
        guard BeatButtonAsk.known(lead: lead, tail: tail) else { return make(lines: ["Can't"]) }
        return make(lines: ["Lead: \(lead)", "Tail: \(tail)"])
    }

    /// The short line beside the bolt. The first beat says Beat.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Beat" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Beat"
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

    private static func make(lines: [String]) -> BeatButtonDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Beat"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return BeatButtonDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
