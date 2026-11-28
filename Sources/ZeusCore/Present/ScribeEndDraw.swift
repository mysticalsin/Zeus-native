import Foundation

/// A spoken check of Scribe's end screen, and the cards drawn while Zeus answers it.
///
/// The screen is hidden, counting down, or finishing. The countdown is because you asked,
/// or because the call app closed. The meeting words stay unspoken. Nothing is ended or kept.
public enum ScribeEndAsk {
    public static let unread = "I can't read the Scribe end screen."
    public static let sees = ["Hidden", "Counting", "Finishing"]
    public static let whys = ["Hidden", "Asked", "Closed"]
    /// The countdown the end screen prints, in seconds.
    public static let limit = 9

    /// True for a direct ask about ending a meeting. A live recording is not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["is", "scribe", "asking", "to", "end", "the", "meeting"], ["is", "the", "meeting", "ending", "countdown", "on"],
             ["scribe", "end", "settings"], ["how", "is", "the", "scribe", "end", "set"],
             ["did", "the", "call", "app", "close", "the", "meeting"], ["is", "scribe", "finishing", "the", "recording"]:
            return true
        default:
            return false
        }
    }

    /// A hidden screen has no reason. A countdown names the seconds. Finishing has already left the count.
    public static func line(see: String, why: String, left: String) -> String {
        guard known(see: see, why: why, left: left) else { return unread }
        if see == "Hidden" { return "Scribe is not asking to end the meeting." }
        let because = why == "Closed" ? "the call app closed" : "you asked to stop"
        if see == "Finishing" { return "Scribe is finishing the recording, after \(because)." }
        guard let seconds = Int(left) else { return unread }
        let count = seconds == 1 ? "1 second" : "\(seconds) seconds"
        return "Scribe is counting down from \(count), because \(because)."
    }

    public static func known(see: String, why: String, left: String) -> Bool {
        switch see {
        case "Hidden":
            return why == "Hidden" && left == "Hidden"
        case "Counting":
            return (why == "Asked" || why == "Closed") && number(left) != nil
        case "Finishing":
            return (why == "Asked" || why == "Closed") && left == "Hidden"
        default:
            return false
        }
    }

    private static func number(_ value: String) -> Int? {
        guard let number = Int(value), (0...limit).contains(number), String(number) == value else { return nil }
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

public struct ScribeEndDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// A countdown with no seconds draws Can't.
    public static func plan(see: String, why: String, left: String) -> ScribeEndDraw {
        guard ScribeEndAsk.known(see: see, why: why, left: left) else { return make(lines: ["Can't"]) }
        return make(lines: ["See: \(see)", "Why: \(why)", "Left: \(left)"])
    }

    /// The short line beside the bolt. The first beat says End.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "End" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "End"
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

    private static func make(lines: [String]) -> ScribeEndDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "End"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return ScribeEndDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
