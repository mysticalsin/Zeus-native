import Foundation

/// A spoken check of the Jev buttons, and the cards drawn while Zeus answers it.
///
/// Confirm no charge, with Record usage beside it, is on only while a request needs a decision.
/// Pressing it swaps in Yes, not billed and Cancel. Try with Jev is on a recent answer only while
/// Jev can run, so it is not on together with those. The command stays unspoken. Nothing is billed or retried.
public enum JevButtonAsk {
    public static let unread = "I can't read the Jev button."
    public static let pauses = ["Away", "Hidden", "Ask", "Yes"]
    public static let trials = ["Away", "Hidden", "Shown"]

    /// Pairs the Engine page can actually draw. A paused request hides Try with Jev.
    private static let pairs: Set<String> = [
        "Away|Away",
        "Hidden|Hidden",
        "Hidden|Shown",
        "Ask|Hidden",
        "Yes|Hidden",
    ]

    /// True for a direct ask about those buttons. Whether Jev is on stays its own ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "does", "the", "jev", "button", "say"],
             ["does", "the", "jev", "button", "say", "confirm", "no", "charge"],
             ["jev", "button", "settings"],
             ["how", "is", "the", "jev", "button", "set"],
             ["does", "the", "jev", "button", "say", "try", "with", "jev"],
             ["is", "the", "jev", "button", "hidden"]:
            return true
        default:
            return false
        }
    }

    /// A pair the Engine page can show uses that sentence. Anything else is unread.
    public static func line(pause: String, trial: String) -> String {
        guard known(pause: pause, trial: trial) else { return unread }
        switch (pause, trial) {
        case ("Away", "Away"):
            return "The Jev buttons are hidden."
        case ("Hidden", "Hidden"):
            return "Confirm no charge is hidden, and Try with Jev is hidden."
        case ("Hidden", "Shown"):
            return "Confirm no charge is hidden, and the button says Try with Jev."
        case ("Ask", "Hidden"):
            return "Record usage and Confirm no charge are on the page, and Try with Jev is hidden."
        case ("Yes", "Hidden"):
            return "Record usage, Yes, not billed, and Cancel are on the page, and Try with Jev is hidden."
        default:
            return unread
        }
    }

    public static func known(pause: String, trial: String) -> Bool {
        pairs.contains("\(pause)|\(trial)")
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

public struct JevButtonDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// An unknown pair draws Can't. Otherwise Jev, then the two facts.
    public static func plan(pause: String, trial: String) -> JevButtonDraw {
        guard JevButtonAsk.known(pause: pause, trial: trial) else { return make(lines: ["Can't"]) }
        return make(lines: ["Pause: \(pause)", "Try: \(trial)"])
    }

    /// The short line beside the bolt. The first beat says Jev.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Jev" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Jev"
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

    private static func make(lines: [String]) -> JevButtonDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Jev"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return JevButtonDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
