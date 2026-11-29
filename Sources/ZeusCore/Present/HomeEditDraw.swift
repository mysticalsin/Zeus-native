import Foundation

/// A spoken check of the Home customize bar, and the cards drawn while Zeus answers it.
///
/// Off that bar, the slot buttons and Done are hidden. On it, one widget button is checked.
/// Clock, Music, Weather, and Calendar also have a style row. The other widgets do not.
/// Nothing is changed.
public enum HomeEditAsk {
    public static let unread = "I can't read the Home customize bar."
    public static let kinds = ["Away", "Music", "Focus", "Weather", "Calendar", "Clock", "World clock", "Month", "Agenda", "Countdown", "Note", "Battery", "Agents"]
    public static let styles = ["Hidden", "Analog", "Digital", "Elastic", "Blue halo", "Art", "Disc", "Cassette", "Wave", "Lyrics", "Summary", "Hourly curve", "Days", "Feels like", "Wind", "Next event", "Month", "Week", "Agenda"]

    /// True for a direct ask about that bar. The backdrop and the Home strip stay their own asks.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "does", "the", "home", "customize", "bar", "say"], ["which", "home", "slot", "button", "is", "checked"],
             ["home", "customize", "bar", "settings"], ["how", "is", "the", "home", "customize", "bar", "set"],
             ["are", "style", "chips", "on", "the", "home", "customize", "bar"], ["is", "done", "on", "the", "home", "customize", "bar"]:
            return true
        default:
            return false
        }
    }

    /// A bar Home can draw uses that sentence. Anything else is unread.
    public static func line(kind: String, style: String) -> String {
        guard known(kind: kind, style: style) else { return unread }
        if kind == "Away" { return "Home is not being customized, so the slot buttons and Done are hidden." }
        if style == "Hidden" { return "The \(kind) button is checked, there is no style row, and Done is on the bar." }
        return "The \(kind) button is checked, the style says \(style), and Done is on the bar."
    }

    public static func known(kind: String, style: String) -> Bool {
        styles(for: kind).contains(style)
    }

    private static func styles(for kind: String) -> [String] {
        switch kind {
        case "Away": ["Hidden"]
        case "Clock": ["Analog", "Digital", "Elastic", "Blue halo"]
        case "Music": ["Art", "Disc", "Cassette", "Wave", "Lyrics"]
        case "Weather": ["Summary", "Hourly curve", "Days", "Feels like", "Wind"]
        case "Calendar": ["Next event", "Month", "Week", "Agenda"]
        default: kinds.contains(kind) ? ["Hidden"] : []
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

public struct HomeEditDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// A style on a widget that has none draws Can't. Otherwise Edit, then the two facts.
    public static func plan(kind: String, style: String) -> HomeEditDraw {
        guard HomeEditAsk.known(kind: kind, style: style) else { return make(lines: ["Can't"]) }
        return make(lines: ["Kind: \(kind)", "Style: \(style)"])
    }

    /// The short line beside the bolt. The first beat says Edit.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Edit" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Edit"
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

    private static func make(lines: [String]) -> HomeEditDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Edit"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return HomeEditDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
