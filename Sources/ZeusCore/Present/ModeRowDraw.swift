import Foundation

/// A spoken check of the dictation mode list buttons, and the cards drawn while Zeus answers it.
///
/// Each mode says Use, unless that mode is the one in use. Use is dim until the menu bar is up.
/// Edit is dim until dictation can keep a mode. An empty list hides both. Names stay unspoken.
/// Nothing is selected or opened.
public enum ModeRowAsk {
    public static let unread = "I can't read the mode list button."
    public static let uses = ["Away", "Dim", "All", "Some", "Quiet"]
    public static let edits = ["Away", "Dim", "Ready", "Hidden"]

    /// Pairs the modes card can actually draw. Edit stays dim while Use is dim and dictation is down.
    private static let pairs: Set<String> = [
        "Away|Away",
        "Dim|Dim",
        "Dim|Ready",
        "All|Ready",
        "Some|Ready",
        "Quiet|Ready",
        "Quiet|Hidden",
    ]

    /// True for a direct ask about those buttons. Save mode and Add a mode stay their own asks.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "does", "the", "mode", "list", "button", "say"],
             ["does", "the", "mode", "list", "button", "say", "use"],
             ["mode", "list", "button", "settings"],
             ["how", "is", "the", "mode", "list", "button", "set"],
             ["does", "the", "mode", "list", "button", "say", "edit"],
             ["is", "the", "mode", "list", "button", "hidden"]:
            return true
        default:
            return false
        }
    }

    /// A pair the modes card can show uses that sentence. Anything else is unread.
    public static func line(use: String, edit: String) -> String {
        guard known(use: use, edit: edit) else { return unread }
        if use == "Away" { return "The mode list buttons are hidden." }
        if use == "Quiet", edit == "Hidden" { return "Use and Edit are hidden." }
        let second = edit == "Dim" ? "Edit is dim" : "the button says Edit"
        switch use {
        case "Dim":
            return "Every mode says Use, and it is dim. \(second == "Edit is dim" ? "Edit is dim." : "The button says Edit.")"
        case "All":
            return "Every mode says Use, and \(second)."
        case "Some":
            return "A mode says Use, and \(second)."
        default:
            return "Use is hidden, and \(second)."
        }
    }

    public static func known(use: String, edit: String) -> Bool {
        pairs.contains("\(use)|\(edit)")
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

public struct ModeRowDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// An unknown pair draws Can't. Otherwise List, then the two facts.
    public static func plan(use: String, edit: String) -> ModeRowDraw {
        guard ModeRowAsk.known(use: use, edit: edit) else { return make(lines: ["Can't"]) }
        return make(lines: ["Use: \(use)", "Edit: \(edit)"])
    }

    /// The short line beside the bolt. The first beat says List.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "List" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "List"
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

    private static func make(lines: [String]) -> ModeRowDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "List"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return ModeRowDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
