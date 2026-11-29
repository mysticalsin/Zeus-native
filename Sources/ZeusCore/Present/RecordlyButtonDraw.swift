import Foundation

/// A spoken check of the Recordly button, and the cards drawn while Zeus answers it.
///
/// The word on the button, and the countdown digit when one is showing.
/// A live recording's length, the source, and the editor stay their own asks. Nothing is started or stopped.
public enum RecordlyButtonAsk {
    public static let unread = "I can't read the Recordly button."
    public static let places = ["Shown", "Hidden"]
    public static let words = ["Record", "Countdown", "Starting", "Stop", "Saving"]

    /// True for a direct ask about the button. A live recording is not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "does", "the", "recordly", "button", "say"], ["is", "recordly", "counting", "down"],
             ["recordly", "button", "settings"], ["is", "the", "recordly", "button", "ready"],
             ["how", "is", "the", "recordly", "button", "set"], ["is", "recordly", "saving", "the", "recording"]:
            return true
        default:
            return false
        }
    }

    /// The editor hides the button. A countdown shows 1, 2, or 3. The other words have no digit.
    public static func line(place: String, word: String, left: String) -> String {
        guard known(place: place, word: word, left: left) else { return unread }
        if place == "Hidden" { return "The Recordly button is hidden while the editor is open." }
        if word == "Countdown" { return "The Recordly button says Starting in \(left)." }
        return "The Recordly button says \(word)."
    }

    public static func known(place: String, word: String, left: String) -> Bool {
        guard places.contains(place) else { return false }
        if place == "Hidden" { return word == "Hidden" && left == "Hidden" }
        guard words.contains(word) else { return false }
        if word == "Countdown" { return left == "1" || left == "2" || left == "3" }
        return left == "None"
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

public struct RecordlyButtonDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// A countdown without 1, 2, or 3, or a digit on another word, draws Can't.
    public static func plan(place: String, word: String, left: String) -> RecordlyButtonDraw {
        guard RecordlyButtonAsk.known(place: place, word: word, left: left) else { return make(lines: ["Can't"]) }
        return make(lines: ["Place: \(place)", "Word: \(word)", "Left: \(left)"])
    }

    /// The short line beside the bolt. The first beat says Button.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Button" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Button"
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

    private static func make(lines: [String]) -> RecordlyButtonDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Button"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return RecordlyButtonDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
