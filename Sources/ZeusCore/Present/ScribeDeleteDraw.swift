import Foundation

/// A spoken check of the saved-meeting delete buttons, and the cards drawn while Zeus answers it.
///
/// With no meeting open, Delete and Keep are hidden. An open meeting says Delete permanently,
/// and Keep only while Scribe is asking first. A meeting note may be waiting. The note and the
/// title stay unspoken. Nothing is deleted.
public enum ScribeDeleteAsk {
    public static let unread = "I can't read the saved meeting delete button."
    public static let sees = ["Away", "Open"]
    public static let asks = ["Hidden", "Ready", "Confirm"]
    public static let notes = ["Hidden", "Clear", "Waiting"]

    /// True for a direct ask about those buttons. The storage notice and the speaker list are not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "does", "the", "saved", "meeting", "delete", "button", "say"], ["is", "keep", "on", "the", "saved", "meeting"],
             ["saved", "meeting", "delete", "settings"], ["how", "is", "the", "saved", "meeting", "delete", "set"],
             ["is", "scribe", "asking", "before", "a", "permanent", "delete"], ["is", "a", "meeting", "note", "waiting", "on", "the", "open", "meeting"]:
            return true
        default:
            return false
        }
    }

    /// A delete button the open meeting can draw uses that sentence. Anything else is unread.
    public static func line(see: String, ask: String, note: String) -> String {
        guard known(see: see, ask: ask, note: note) else { return unread }
        if see == "Away" { return "No saved meeting is open, so Delete and Keep are hidden." }
        let buttons = ask == "Confirm"
            ? "The buttons say Delete permanently and Keep"
            : "The button says Delete permanently, and Keep is hidden"
        if note == "Waiting" { return "\(buttons), and a meeting note is waiting." }
        return "\(buttons)."
    }

    public static func known(see: String, ask: String, note: String) -> Bool {
        guard sees.contains(see), asks.contains(ask), notes.contains(note) else { return false }
        if see == "Away" { return ask == "Hidden" && note == "Hidden" }
        return (ask == "Ready" || ask == "Confirm") && (note == "Clear" || note == "Waiting")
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

public struct ScribeDeleteDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// Delete with no meeting open and a Keep word draws Can't. Otherwise Delete, then the three facts.
    public static func plan(see: String, ask: String, note: String) -> ScribeDeleteDraw {
        guard ScribeDeleteAsk.known(see: see, ask: ask, note: note) else { return make(lines: ["Can't"]) }
        return make(lines: ["See: \(see)", "Ask: \(ask)", "Note: \(note)"])
    }

    /// The short line beside the bolt. The first beat says Delete.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Delete" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Delete"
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

    private static func make(lines: [String]) -> ScribeDeleteDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Delete"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return ScribeDeleteDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
