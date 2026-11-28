import Foundation

/// A spoken check of the language-pack buttons, and the cards drawn while Zeus answers it.
///
/// The group button is Install now, Cancel, or Install all four. Install all four can be dim.
/// Each pack may say Remove, Install, or Try again, or have no button of its own.
/// Open System Settings stays on the card. Nothing is installed or removed.
public enum PackButtonAsk {
    public static let unread = "I can't read the language pack buttons."
    public static let feet = ["Now", "Stop", "All", "Dim"]
    public static let rows = ["Quiet", "Remove", "Install", "Again", "Mixed"]

    /// True for a direct ask about those buttons. Which packs are installed stays its own ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "does", "the", "language", "pack", "button", "say"], ["does", "the", "language", "pack", "button", "say", "cancel"],
             ["language", "pack", "button", "settings"], ["how", "is", "the", "language", "pack", "button", "set"],
             ["do", "the", "pack", "buttons", "say", "try", "again"], ["is", "install", "all", "four", "dim"]:
            return true
        default:
            return false
        }
    }

    /// A button pair the card can draw uses that sentence. Anything else is unread.
    public static func line(foot: String, row: String) -> String {
        guard known(foot: foot, row: row) else { return unread }
        return "\(footLine(foot)), \(rowLine(row)), and Open System Settings stays on the card."
    }

    public static func known(foot: String, row: String) -> Bool {
        guard feet.contains(foot), rows.contains(row) else { return false }
        if foot == "Dim" { return row == "Quiet" }
        return true
    }

    private static func footLine(_ foot: String) -> String {
        switch foot {
        case "Now": "The button says Install now, and Cancel is beside it"
        case "Stop": "The button says Cancel"
        case "Dim": "The button says Install all four, and it is dim"
        default: "The button says Install all four"
        }
    }

    private static func rowLine(_ row: String) -> String {
        switch row {
        case "Quiet": "no pack has its own button"
        case "Remove": "the pack buttons say Remove"
        case "Install": "the pack buttons say Install"
        case "Again": "the pack buttons say Try again"
        default: "the pack buttons are mixed"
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

public struct PackButtonDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// A dim button with a pack button draws Can't. Otherwise Buttons, then the two facts.
    public static func plan(foot: String, row: String) -> PackButtonDraw {
        guard PackButtonAsk.known(foot: foot, row: row) else { return make(lines: ["Can't"]) }
        return make(lines: ["Foot: \(foot)", "Row: \(row)"])
    }

    /// The short line beside the bolt. The first beat says Buttons.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Buttons" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Buttons"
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

    private static func make(lines: [String]) -> PackButtonDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Buttons"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return PackButtonDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
