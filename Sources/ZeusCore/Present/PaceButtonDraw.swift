import Foundation

/// A spoken check of the awake-run buttons, and the cards drawn while Zeus answers it.
///
/// Start is on the page until a session runs. Stop replaces it. +15 m and +1 h sit beside Stop
/// only while the session ends on its own. Set up lid-closed mode is a separate button, or Waiting
/// while that setup is busy. Nothing is started, stopped, or set up.
public enum PaceButtonAsk {
    public static let unread = "I can't read the awake run button."
    public static let runs = ["Away", "Start", "Stop", "Add"]
    public static let lids = ["Away", "Hidden", "Set", "Wait"]

    /// Pairs the Insomnia page can actually draw. The hour buttons never appear beside Start.
    private static let pairs: Set<String> = [
        "Away|Away",
        "Start|Hidden",
        "Start|Set",
        "Start|Wait",
        "Stop|Hidden",
        "Stop|Set",
        "Stop|Wait",
        "Add|Hidden",
        "Add|Set",
        "Add|Wait",
    ]

    /// True for a direct ask about those buttons. The session and the length chips stay their own asks.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "does", "the", "awake", "run", "button", "say"],
             ["does", "the", "awake", "run", "button", "say", "start"],
             ["awake", "run", "button", "settings"],
             ["how", "is", "the", "awake", "run", "button", "set"],
             ["does", "the", "awake", "run", "button", "say", "plus", "1", "h"],
             ["is", "the", "lid", "setup", "button", "hidden"]:
            return true
        default:
            return false
        }
    }

    /// A pair the page can show uses that sentence. Anything else is unread.
    public static func line(run: String, lid: String) -> String {
        guard known(run: run, lid: lid) else { return unread }
        if run == "Away" { return "The awake run buttons are hidden." }
        let first: String
        switch run {
        case "Start": first = "The button says Start"
        case "Stop": first = "The button says Stop"
        default: first = "The buttons say Stop, +15 m, and +1 h"
        }
        let second: String
        switch lid {
        case "Set": second = "the button says Set up lid-closed mode"
        case "Wait": second = "the button says Waiting\u{2026}, and it is dim"
        default: second = "the lid setup button is hidden"
        }
        return "\(first), and \(second)."
    }

    public static func known(run: String, lid: String) -> Bool {
        pairs.contains("\(run)|\(lid)")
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

public struct PaceButtonDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// An unknown pair draws Can't. Otherwise Pace, then the two facts.
    public static func plan(run: String, lid: String) -> PaceButtonDraw {
        guard PaceButtonAsk.known(run: run, lid: lid) else { return make(lines: ["Can't"]) }
        return make(lines: ["Run: \(run)", "Lid: \(lid)"])
    }

    /// The short line beside the bolt. The first beat says Pace.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Pace" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Pace"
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

    private static func make(lines: [String]) -> PaceButtonDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Pace"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return PaceButtonDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
