import Foundation

/// A spoken check of Scribe's storage notices, and the cards drawn while Zeus answers it.
///
/// The first notice is an unsaved meeting, a discard check, or a load, cleanup, checkpoint, or delete problem.
/// Any notices after that one are counted. The warning words and meeting titles stay off the card.
/// Nothing is dismissed, retried, or deleted.
public enum ScribeNoticeAsk {
    public static let unread = "I can't read the Scribe notices."
    public static let fronts = ["Clear", "Unsaved", "Confirm", "Load", "Cleanup", "Checkpoint", "Delete"]

    /// True for a direct ask about the notices. A live recording is not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["does", "scribe", "have", "a", "storage", "notice"], ["how", "many", "scribe", "notices", "are", "waiting"],
             ["scribe", "notice", "settings"], ["is", "scribe", "asking", "before", "a", "discard"],
             ["how", "is", "the", "scribe", "notices", "set"], ["is", "a", "scribe", "meeting", "unsaved"]:
            return true
        default:
            return false
        }
    }

    /// A clear page has no extra count. A shown notice may have more waiting behind it, up to 99.
    public static func line(front: String, more: String) -> String {
        guard known(front: front, more: more) else { return unread }
        if front == "Clear" { return "Scribe has no storage notices." }
        guard let waiting = Int(more) else { return unread }
        let lead = frontLine(front)
        if waiting == 0 { return "\(lead)." }
        if waiting == 1 { return "\(lead), and 1 more notice is waiting." }
        return "\(lead), and \(waiting) more notices are waiting."
    }

    public static func known(front: String, more: String) -> Bool {
        guard fronts.contains(front) else { return false }
        if front == "Clear" { return more == "None" }
        return number(more) != nil
    }

    private static func frontLine(_ front: String) -> String {
        switch front {
        case "Unsaved": "Scribe is showing a meeting that is not saved"
        case "Confirm": "Scribe is asking before it discards an unsaved meeting"
        case "Load": "Scribe could not load a meeting"
        case "Cleanup": "Scribe could not clean up a recording"
        case "Checkpoint": "Scribe could not save a checkpoint"
        case "Delete": "Scribe could not delete a meeting"
        default: "Scribe has no storage notices"
        }
    }

    private static func number(_ value: String) -> Int? {
        guard let number = Int(value), (0...99).contains(number), String(number) == value else { return nil }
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

public struct ScribeNoticeDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// A clear page with a count, or a count above 99, draws Can't.
    public static func plan(front: String, more: String) -> ScribeNoticeDraw {
        guard ScribeNoticeAsk.known(front: front, more: more) else { return make(lines: ["Can't"]) }
        return make(lines: ["Front: \(front)", "More: \(more)"])
    }

    /// The short line beside the bolt. The first beat says Notices.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Notices" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Notices"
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

    private static func make(lines: [String]) -> ScribeNoticeDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Notices"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return ScribeNoticeDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
