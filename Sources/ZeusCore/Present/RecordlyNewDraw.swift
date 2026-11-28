import Foundation

/// A spoken check of the Recordly New button, and the cards drawn while Zeus answers it.
///
/// Off the editor, New is hidden. On it, New is ready, dim while an export runs, or hidden
/// while the editor asks before starting a new recording. Nothing is exported or discarded.
public enum RecordlyNewAsk {
    public static let unread = "I can't read the Recordly New button."
    public static let sees = ["Away", "Here"]
    public static let asks = ["Hidden", "Quiet", "Confirm"]
    public static let works = ["Hidden", "Idle", "Busy"]

    /// True for a direct ask about New. The saved clip and the export settings are not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "does", "the", "recordly", "new", "button", "say"], ["is", "recordly", "asking", "before", "a", "new", "recording"],
             ["recordly", "new", "button", "settings"], ["how", "is", "the", "recordly", "new", "button", "set"],
             ["is", "an", "export", "running", "in", "the", "editor"], ["is", "the", "recordly", "new", "button", "dim"]:
            return true
        default:
            return false
        }
    }

    /// A New button the editor can show uses that sentence. Anything else is unread.
    public static func line(see: String, ask: String, work: String) -> String {
        guard known(see: see, ask: ask, work: work) else { return unread }
        if see == "Away" { return "Recordly is not in the editor, so New is hidden." }
        switch (ask, work) {
        case ("Quiet", "Idle"):
            return "The editor button says New."
        case ("Quiet", "Busy"):
            return "An export is running, and New is dim."
        case ("Confirm", "Idle"):
            return "The editor is asking before a new recording, and New is hidden."
        default:
            return "An export is running, and the editor is asking before a new recording."
        }
    }

    public static func known(see: String, ask: String, work: String) -> Bool {
        guard sees.contains(see), asks.contains(ask), works.contains(work) else { return false }
        if see == "Away" { return ask == "Hidden" && work == "Hidden" }
        return (ask == "Quiet" || ask == "Confirm") && (work == "Idle" || work == "Busy")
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

public struct RecordlyNewDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// New off the editor draws Can't when the other cards are filled. Otherwise New, then the three facts.
    public static func plan(see: String, ask: String, work: String) -> RecordlyNewDraw {
        guard RecordlyNewAsk.known(see: see, ask: ask, work: work) else { return make(lines: ["Can't"]) }
        return make(lines: ["See: \(see)", "Ask: \(ask)", "Work: \(work)"])
    }

    /// The short line beside the bolt. The first beat says New.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "New" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "New"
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

    private static func make(lines: [String]) -> RecordlyNewDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "New"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return RecordlyNewDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
