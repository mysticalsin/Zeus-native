import Foundation

/// A spoken check of the Recordly clock, and the cards drawn while Zeus answers it.
///
/// The clock is hidden, or it is recording or saving at the time the capsule prints.
/// The source name and the button word stay their own asks. Nothing is started or stopped.
public enum RecordlyClockAsk {
    public static let unread = "I can't read the Recordly clock."
    public static let words = ["Hidden", "Recording", "Saving"]
    /// A printed clock stays inside this many minutes.
    public static let limit = 999

    /// True for a direct ask about the Recordly clock. Whether a recording is running stays its own ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "does", "the", "recordly", "clock", "say"], ["is", "the", "recordly", "clock", "hidden"],
             ["recordly", "clock", "settings"], ["how", "is", "the", "recordly", "clock", "set"],
             ["is", "recordly", "saving", "on", "the", "clock"], ["how", "long", "has", "the", "recordly", "clock", "run"]:
            return true
        default:
            return false
        }
    }

    /// A hidden clock has no time. A recording or a save names the printed minutes and seconds.
    public static func line(word: String, minutes: String, seconds: String) -> String {
        guard known(word: word, minutes: minutes, seconds: seconds) else { return unread }
        if word == "Hidden" { return "The Recordly clock is hidden." }
        let motion = word == "Saving" ? "saving" : "recording"
        return "Recordly is \(motion), and the clock says \(spoken(minutes: minutes, seconds: seconds))."
    }

    public static func known(word: String, minutes: String, seconds: String) -> Bool {
        guard words.contains(word) else { return false }
        if word == "Hidden" { return minutes == "Hidden" && seconds == "Hidden" }
        return number(minutes, through: limit) != nil && number(seconds, through: 59) != nil
    }

    private static func spoken(minutes: String, seconds: String) -> String {
        let minuteCount = Int(minutes) ?? 0
        let secondCount = Int(seconds) ?? 0
        let secondLine = secondCount == 1 ? "1 second" : "\(secondCount) seconds"
        if minuteCount == 0 { return secondLine }
        let minuteLine = minuteCount == 1 ? "1 minute" : "\(minuteCount) minutes"
        return "\(minuteLine) \(secondLine)"
    }

    private static func number(_ value: String, through limit: Int) -> Int? {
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

public struct RecordlyClockDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// A hidden clock with a time draws Can't.
    public static func plan(word: String, minutes: String, seconds: String) -> RecordlyClockDraw {
        guard RecordlyClockAsk.known(word: word, minutes: minutes, seconds: seconds) else { return make(lines: ["Can't"]) }
        return make(lines: ["Word: \(word)", "Minutes: \(minutes)", "Seconds: \(seconds)"])
    }

    /// The short line beside the bolt. The first beat says Clock.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Clock" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Clock"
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

    private static func make(lines: [String]) -> RecordlyClockDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Clock"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return RecordlyClockDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
