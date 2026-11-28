import Foundation

/// A spoken check of the chat list menu, and the cards drawn while Zeus answers it.
///
/// A closed window hides Pin, Copy, and Delete. An open window with no visible chat has no menu.
/// On a visible chat, the menu says Pin, Unpin, or both, and Copy and Delete are on each chat.
/// Titles stay unspoken. Nothing is pinned, copied, or deleted.
public enum ChatMenuAsk {
    public static let unread = "I can't read the chat menu."
    public static let sees = ["Closed", "Empty", "List"]
    public static let words = ["Hidden", "Pin", "Mixed", "Unpin"]

    /// True for a direct ask about the menu. The pin count and the window are not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "does", "the", "chat", "pin", "say"], ["is", "copy", "on", "the", "chat", "list"],
             ["chat", "menu", "settings"], ["how", "is", "the", "chat", "menu", "set"],
             ["does", "a", "chat", "say", "unpin"], ["is", "delete", "on", "the", "chat", "list"]:
            return true
        default:
            return false
        }
    }

    /// A menu the chat list can draw uses that sentence. Anything else is unread.
    public static func line(see: String, word: String) -> String {
        guard known(see: see, word: word) else { return unread }
        switch see {
        case "Closed":
            return "The chat window is closed, so Pin, Copy, and Delete are hidden."
        case "Empty":
            return "No chat menu is on the list."
        default:
            break
        }
        switch word {
        case "Pin": return "Every chat says Pin, and Copy and Delete are on each chat."
        case "Unpin": return "Every chat says Unpin, and Copy and Delete are on each chat."
        default: return "Pin and Unpin are both on the chat list, and Copy and Delete are on each chat."
        }
    }

    public static func known(see: String, word: String) -> Bool {
        guard sees.contains(see), words.contains(word) else { return false }
        if see == "Closed" || see == "Empty" { return word == "Hidden" }
        return word == "Pin" || word == "Mixed" || word == "Unpin"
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

public struct ChatMenuDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// A closed window with a pin word draws Can't. Otherwise Menu, then the two facts.
    public static func plan(see: String, word: String) -> ChatMenuDraw {
        guard ChatMenuAsk.known(see: see, word: word) else { return make(lines: ["Can't"]) }
        return make(lines: ["See: \(see)", "Word: \(word)"])
    }

    /// The short line beside the bolt. The first beat says Menu.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Menu" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Menu"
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

    private static func make(lines: [String]) -> ChatMenuDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Menu"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return ChatMenuDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
