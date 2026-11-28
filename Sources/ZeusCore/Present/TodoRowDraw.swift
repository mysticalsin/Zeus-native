import Foundation

/// A spoken check of the to-do row buttons, and the cards drawn while Zeus answers it.
///
/// With no to-do on the list, the buttons are hidden. Otherwise Move up, Move down, Change due date,
/// and Delete sit in the menu until the pointer is on a row. A due chip stays on the list, or tucks
/// away when those buttons take its place. Titles stay unspoken. Nothing is moved or deleted.
public enum TodoRowAsk {
    public static let unread = "I can't read the to-do row buttons."
    public static let faces = ["Away", "Menu", "Row"]
    public static let chips = ["Hidden", "None", "Some", "Tucked"]

    /// True for a direct ask about those buttons. Done items and the typed line stay their own asks.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "does", "the", "to", "do", "row", "button", "say"], ["is", "move", "up", "on", "the", "to", "do", "row"],
             ["to", "do", "row", "button", "settings"], ["how", "is", "the", "to", "do", "row", "button", "set"],
             ["is", "a", "due", "chip", "on", "the", "to", "do", "list"], ["is", "the", "due", "chip", "tucked", "under", "the", "to", "do", "buttons"]:
            return true
        default:
            return false
        }
    }

    /// A row the list can draw uses that sentence. Anything else is unread.
    public static func line(face: String, chip: String) -> String {
        guard known(face: face, chip: chip) else { return unread }
        if face == "Away" { return "No to-do is on the list, so Move up, Move down, Change due date, and Delete are hidden." }
        let actions = face == "Row"
            ? "Move up, Move down, Change due date, and Delete are on the row"
            : "The to-do actions are in the menu"
        switch chip {
        case "None":
            return "\(actions), and no due chip is on the list."
        case "Tucked":
            return "\(actions), and that due chip is tucked away."
        default:
            return "\(actions), and a due chip is on the list."
        }
    }

    public static func known(face: String, chip: String) -> Bool {
        guard faces.contains(face), chips.contains(chip) else { return false }
        if face == "Away" { return chip == "Hidden" }
        if face == "Menu" { return chip == "None" || chip == "Some" }
        return chip == "None" || chip == "Some" || chip == "Tucked"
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

public struct TodoRowDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// A menu with a tucked chip draws Can't. Otherwise Row, then the two facts.
    public static func plan(face: String, chip: String) -> TodoRowDraw {
        guard TodoRowAsk.known(face: face, chip: chip) else { return make(lines: ["Can't"]) }
        return make(lines: ["Face: \(face)", "Chip: \(chip)"])
    }

    /// The short line beside the bolt. The first beat says Row.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Row" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Row"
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

    private static func make(lines: [String]) -> TodoRowDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Row"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return TodoRowDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
