import Foundation

/// A spoken check of the keep-awake session, and the cards drawn while Zeus answers it.
///
/// Whether it is running, and whether it stays up until you stop it, stops on its own,
/// or is waiting on a clock time. The length menu and the display hold stay their own asks.
/// Nothing is started or stopped.
public enum AwakeRunAsk {
    public static let unread = "I can't read the keep awake session."
    public static let runs = ["On", "Off"]
    public static let ends = ["Open", "Timed", "Until", "Needs"]

    /// True for a direct ask about the live session. The length menu is not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["is", "keep", "awake", "running"], ["will", "keep", "awake", "stop", "on", "its", "own"],
             ["keep", "awake", "session", "settings"], ["is", "keep", "awake", "open", "ended"],
             ["how", "is", "the", "keep", "awake", "session", "set"], ["is", "an", "until", "time", "typed"]:
            return true
        default:
            return false
        }
    }

    /// A running session is open or timed. A stopped one can also be waiting on a clock time.
    public static func line(run: String, end: String) -> String {
        guard known(run: run, end: end) else { return unread }
        switch (run, end) {
        case ("On", "Open"):
            return "Keep awake is running, and it stays up until you stop it."
        case ("On", "Timed"):
            return "Keep awake is running, and it will stop on its own."
        case ("Off", "Open"):
            return "Keep awake is not running, and it is set to stay up until you stop it."
        case ("Off", "Timed"):
            return "Keep awake is not running, and a length is typed."
        case ("Off", "Until"):
            return "Keep awake is not running, and an until time is typed."
        case ("Off", "Needs"):
            return "Keep awake is not running, and the until time needs a clock time."
        default:
            return unread
        }
    }

    public static func known(run: String, end: String) -> Bool {
        guard runs.contains(run), ends.contains(end) else { return false }
        if run == "On" { return end == "Open" || end == "Timed" }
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

public struct AwakeRunDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// A running session with a draft-only end, or an unknown word, draws Can't.
    public static func plan(run: String, end: String) -> AwakeRunDraw {
        guard AwakeRunAsk.known(run: run, end: end) else { return make(lines: ["Can't"]) }
        return make(lines: ["Run: \(run)", "End: \(end)"])
    }

    /// The short line beside the bolt. The first beat says Awake.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Awake" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Awake"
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

    private static func make(lines: [String]) -> AwakeRunDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Awake"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return AwakeRunDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
