import Foundation

/// A spoken check of the prompter's empty-notes buttons, and the cards drawn while Zeus answers it.
///
/// A closed window hides them. An open window hides them until a blocking empty state fills it.
/// Then the button says Try again, and Open Settings sits beside it only for an automation block.
/// The script and the app name stay unspoken. Nothing is reloaded.
public enum PrompterNoteAsk {
    public static let unread = "I can't read the prompter notes button."
    public static let sees = ["Away", "Open"]
    public static let words = ["Hidden", "Again", "Both"]

    /// True for a direct ask about those buttons. The play button and the slides menu stay their own asks.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "does", "the", "prompter", "notes", "button", "say"], ["does", "the", "prompter", "notes", "button", "say", "try", "again"],
             ["prompter", "notes", "button", "settings"], ["how", "is", "the", "prompter", "notes", "button", "set"],
             ["is", "open", "settings", "on", "the", "prompter", "notes"], ["is", "try", "again", "hidden", "on", "the", "prompter"]:
            return true
        default:
            return false
        }
    }

    /// A button row the window can show uses that sentence. Anything else is unread.
    public static func line(see: String, word: String) -> String {
        guard known(see: see, word: word) else { return unread }
        if see == "Away" { return "The prompter window is closed, so Try again and Open Settings are hidden." }
        switch word {
        case "Hidden": return "The prompter window is open, and Try again is hidden."
        case "Both": return "The prompter notes button says Try again, and Open Settings is beside it."
        default: return "The prompter notes button says Try again."
        }
    }

    public static func known(see: String, word: String) -> Bool {
        guard sees.contains(see), words.contains(word) else { return false }
        if see == "Away" { return word == "Hidden" }
        return true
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

public struct PrompterNoteDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// Try again on a closed window draws Can't. Otherwise Notes, then the two facts.
    public static func plan(see: String, word: String) -> PrompterNoteDraw {
        guard PrompterNoteAsk.known(see: see, word: word) else { return make(lines: ["Can't"]) }
        return make(lines: ["See: \(see)", "Word: \(word)"])
    }

    /// The short line beside the bolt. The first beat says Notes.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Notes" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Notes"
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

    private static func make(lines: [String]) -> PrompterNoteDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Notes"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return PrompterNoteDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
