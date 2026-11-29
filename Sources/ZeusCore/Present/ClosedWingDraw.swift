import Foundation

/// A spoken check of the closed notch wings, and the cards drawn while Zeus answers it.
///
/// The wings are empty, or they are showing one live thing in priority order.
/// Recordly can also keep Scribe on the other side. Titles, cue text, and receipts stay unspoken.
/// Nothing is stopped or opened.
public enum ClosedWingAsk {
    public static let unread = "I can't read the closed wings."
    public static let sees = ["Off", "On"]
    public static let kinds = ["Hidden", "Recordly", "Scribe", "Feedback", "Receipt", "Cue", "Dictation", "Avatar", "Focus", "Music"]
    public static let mates = ["Hidden", "Solo", "Both"]

    /// True for a direct ask about the closed wings. A live recording count is not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "are", "the", "closed", "wings", "showing"], ["are", "the", "closed", "wings", "empty"],
             ["closed", "wing", "settings"], ["how", "is", "the", "closed", "wing", "set"],
             ["is", "scribe", "on", "the", "closed", "wings"], ["is", "recordly", "on", "the", "closed", "wings"]:
            return true
        default:
            return false
        }
    }

    /// Empty wings have no kind. Recordly may also carry Scribe. Every other kind stands alone.
    public static func line(see: String, kind: String, mate: String) -> String {
        guard known(see: see, kind: kind, mate: mate) else { return unread }
        if see == "Off" { return "The closed wings are empty." }
        if kind == "Recordly", mate == "Both" { return "The closed wings are Recordly, and Scribe is on the other side." }
        return "The closed wings are \(kindLine(kind))."
    }

    public static func known(see: String, kind: String, mate: String) -> Bool {
        switch see {
        case "Off":
            return kind == "Hidden" && mate == "Hidden"
        case "On":
            guard kinds.contains(kind), kind != "Hidden" else { return false }
            return kind == "Recordly" ? (mate == "Solo" || mate == "Both") : mate == "Solo"
        default:
            return false
        }
    }

    private static func kindLine(_ kind: String) -> String {
        switch kind {
        case "Recordly": "Recordly"
        case "Scribe": "Scribe"
        case "Feedback": "a recording notice"
        case "Receipt": "an action receipt"
        case "Cue": "a cue"
        case "Dictation": "dictation"
        case "Avatar": "the avatar"
        case "Focus": "focus"
        default: "music"
        }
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

public struct ClosedWingDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// Scribe beside an empty wing draws Can't.
    public static func plan(see: String, kind: String, mate: String) -> ClosedWingDraw {
        guard ClosedWingAsk.known(see: see, kind: kind, mate: mate) else { return make(lines: ["Can't"]) }
        return make(lines: ["See: \(see)", "Kind: \(kind)", "Mate: \(mate)"])
    }

    /// The short line beside the bolt. The first beat says Wings.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Wings" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Wings"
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

    private static func make(lines: [String]) -> ClosedWingDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Wings"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return ClosedWingDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
