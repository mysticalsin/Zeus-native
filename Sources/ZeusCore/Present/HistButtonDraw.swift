import Foundation

/// A spoken check of the dictation history buttons, and the cards drawn while Zeus answers it.
///
/// With the window closed, or no dictation selected, Save Correction and Reprocess are hidden.
/// Save Correction is dim until the text has changed. Reprocess says Working while one is running,
/// and it is dim when dictation is not available. The text stays unspoken. Nothing is saved or run again.
public enum HistButtonAsk {
    public static let unread = "I can't read the dictation history buttons."
    public static let saves = ["Hidden", "Ready", "Dim"]
    public static let works = ["Hidden", "Ready", "Dim", "Busy"]

    /// True for a direct ask about those buttons. The history list and how long dictation is kept stay their own asks.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "does", "the", "dictation", "history", "button", "say"],
             ["does", "the", "dictation", "history", "button", "say", "working"],
             ["dictation", "history", "button", "settings"],
             ["how", "is", "the", "dictation", "history", "button", "set"],
             ["is", "save", "correction", "dim"],
             ["does", "the", "dictation", "history", "button", "say", "reprocess"]:
            return true
        default:
            return false
        }
    }

    /// A pair the history window can show uses that sentence. Anything else is unread.
    public static func line(save: String, work: String) -> String {
        guard known(save: save, work: work) else { return unread }
        if save == "Hidden" { return "Save Correction and Reprocess are hidden." }
        let first = save == "Dim" ? "Save Correction is dim" : "The button says Save Correction"
        let second: String
        switch work {
        case "Busy": second = "the button says Working\u{2026}"
        case "Dim": second = "Reprocess is dim"
        default: second = "the button says Reprocess"
        }
        return "\(first), and \(second)."
    }

    public static func known(save: String, work: String) -> Bool {
        guard saves.contains(save), works.contains(work) else { return false }
        if save == "Hidden" { return work == "Hidden" }
        return work != "Hidden"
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

public struct HistButtonDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// An unknown pair draws Can't. Otherwise Fix, then the two facts.
    public static func plan(save: String, work: String) -> HistButtonDraw {
        guard HistButtonAsk.known(save: save, work: work) else { return make(lines: ["Can't"]) }
        return make(lines: ["Save: \(save)", "Work: \(work)"])
    }

    /// The short line beside the bolt. The first beat says Fix.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Fix" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Fix"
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

    private static func make(lines: [String]) -> HistButtonDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Fix"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return HistButtonDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
