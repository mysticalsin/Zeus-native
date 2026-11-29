import Foundation

/// A spoken check of the clipboard pin, and the cards drawn while Zeus answers it.
///
/// An empty clipboard hides Pin and Remove. With clips, every action says Pin, every action says
/// Unpin, or both are on the page. The button sits on a row while that row is under the pointer,
/// and in the menu otherwise. The words on a clip stay unspoken. Nothing is pinned or removed.
public enum ClipboardPinAsk {
    public static let unread = "I can't read the clipboard pin."
    public static let holds = ["Empty", "Full"]
    public static let words = ["Hidden", "Pin", "Mixed", "Unpin"]
    public static let faces = ["Hidden", "Menu", "Row"]

    /// True for a direct ask about the pin. The pin count and Clear are not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["does", "the", "clipboard", "pin", "say", "unpin"], ["is", "the", "clipboard", "pin", "on", "the", "row"],
             ["clipboard", "pin", "settings"], ["how", "is", "the", "clipboard", "pin", "set"],
             ["does", "the", "clipboard", "pin", "say", "pin"], ["is", "the", "clipboard", "pin", "in", "the", "menu"]:
            return true
        default:
            return false
        }
    }

    /// A pin the clipboard can draw uses that sentence. Anything else is unread.
    public static func line(hold: String, word: String, face: String) -> String {
        guard known(hold: hold, word: word, face: face) else { return unread }
        if hold == "Empty" { return "The clipboard is empty, so Pin and Remove are hidden." }
        let said: String
        switch word {
        case "Pin": said = "Every clip says Pin"
        case "Unpin": said = "Every clip says Unpin"
        default: said = "Pin and Unpin are both on the clipboard"
        }
        let place = face == "Row" ? "the pin button is on the row" : "the pin button is in the menu"
        return "\(said), and \(place)."
    }

    public static func known(hold: String, word: String, face: String) -> Bool {
        guard holds.contains(hold), words.contains(word), faces.contains(face) else { return false }
        if hold == "Empty" { return word == "Hidden" && face == "Hidden" }
        return (word == "Pin" || word == "Mixed" || word == "Unpin") && (face == "Menu" || face == "Row")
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

public struct ClipboardPinDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// Pin on an empty clipboard with a word draws Can't. Otherwise Pin, then the three facts.
    public static func plan(hold: String, word: String, face: String) -> ClipboardPinDraw {
        guard ClipboardPinAsk.known(hold: hold, word: word, face: face) else { return make(lines: ["Can't"]) }
        return make(lines: ["Hold: \(hold)", "Word: \(word)", "Face: \(face)"])
    }

    /// The short line beside the bolt. The first beat says Pin.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Pin" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Pin"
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

    private static func make(lines: [String]) -> ClipboardPinDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Pin"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return ClipboardPinDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
