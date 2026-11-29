import Foundation

/// A spoken check of the meeting Copy button, and the cards drawn while Zeus answers it.
///
/// With no saved meeting open, Copy and the action boxes are hidden. An empty transcript hides
/// Copy. Each action box is open, done, or the list is mixed. The words stay unspoken.
/// Nothing is copied or checked.
public enum MeetingCopyAsk {
    public static let unread = "I can't read the meeting copy button."
    public static let lines = ["Away", "Hidden", "Shown"]
    public static let boxes = ["Hidden", "None", "Open", "Done", "Mixed"]

    /// True for a direct ask about those controls. The decision count and delete stay their own asks.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "does", "the", "meeting", "copy", "button", "say"], ["is", "copy", "on", "the", "meeting", "transcript"],
             ["meeting", "copy", "button", "settings"], ["how", "is", "the", "meeting", "copy", "button", "set"],
             ["are", "the", "meeting", "action", "boxes", "done"], ["is", "an", "action", "box", "still", "open"]:
            return true
        default:
            return false
        }
    }

    /// A copy button the recap can draw uses that sentence. Anything else is unread.
    public static func line(copy: String, box: String) -> String {
        guard known(copy: copy, box: box) else { return unread }
        if copy == "Away" { return "No saved meeting is open, so Copy and the action boxes are hidden." }
        let lead = copy == "Shown" ? "The button says Copy" : "The transcript is empty, so Copy is hidden"
        let boxes: String
        switch box {
        case "None": boxes = "there are no action boxes"
        case "Open": boxes = "every action box is open"
        case "Done": boxes = "every action box is done"
        default: boxes = "the action boxes are mixed"
        }
        return "\(lead), and \(boxes)."
    }

    public static func known(copy: String, box: String) -> Bool {
        guard lines.contains(copy), boxes.contains(box) else { return false }
        if copy == "Away" { return box == "Hidden" }
        return box == "None" || box == "Open" || box == "Done" || box == "Mixed"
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

public struct MeetingCopyDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// Copy with no meeting draws Can't. Otherwise Copy, then the two facts.
    public static func plan(copy: String, box: String) -> MeetingCopyDraw {
        guard MeetingCopyAsk.known(copy: copy, box: box) else { return make(lines: ["Can't"]) }
        return make(lines: ["Line: \(copy)", "Box: \(box)"])
    }

    /// The short line beside the bolt. The first beat says Copy.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Copy" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Copy"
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

    private static func make(lines: [String]) -> MeetingCopyDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Copy"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return MeetingCopyDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
