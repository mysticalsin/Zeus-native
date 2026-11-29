import Foundation

/// A spoken check of the dictation mode editor buttons, and the cards drawn while Zeus answers it.
///
/// The editor is hidden until a mode is open. A new mode and a saved mode both say Save mode,
/// and Save mode is dim when the page cannot keep it. Cancel sits beside it. The name and the
/// instructions stay unspoken. Nothing is saved.
public enum ModeWriteAsk {
    public static let unread = "I can't read the dictation mode button."
    public static let kinds = ["Hidden", "New", "Edit"]
    public static let saves = ["Hidden", "Dim", "Ready"]

    /// True for a direct ask about that button. Which mode is in use stays its own ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "does", "the", "dictation", "mode", "button", "say"], ["is", "the", "dictation", "mode", "button", "dim"],
             ["dictation", "mode", "button", "settings"], ["how", "is", "the", "dictation", "mode", "button", "set"],
             ["does", "the", "dictation", "mode", "button", "say", "save", "mode"], ["is", "a", "new", "dictation", "mode", "being", "written"]:
            return true
        default:
            return false
        }
    }

    /// A button the modes card can show uses that sentence. Anything else is unread.
    public static func line(kind: String, save: String) -> String {
        guard known(kind: kind, save: save) else { return unread }
        if kind == "Hidden" { return "The dictation mode button is hidden." }
        let open = kind == "New" ? "A new mode is open" : "A saved mode is open"
        if save == "Dim" { return "\(open), the button says Save mode, and it is dim. Cancel is beside it." }
        return "\(open), and the button says Save mode. Cancel is beside it."
    }

    public static func known(kind: String, save: String) -> Bool {
        guard kinds.contains(kind), saves.contains(save) else { return false }
        if kind == "Hidden" { return save == "Hidden" }
        return save == "Dim" || save == "Ready"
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

public struct ModeWriteDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// Save mode while the editor is hidden draws Can't. Otherwise Write, then the two facts.
    public static func plan(kind: String, save: String) -> ModeWriteDraw {
        guard ModeWriteAsk.known(kind: kind, save: save) else { return make(lines: ["Can't"]) }
        return make(lines: ["Kind: \(kind)", "Save: \(save)"])
    }

    /// The short line beside the bolt. The first beat says Write.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Write" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Write"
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

    private static func make(lines: [String]) -> ModeWriteDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Write"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return ModeWriteDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
