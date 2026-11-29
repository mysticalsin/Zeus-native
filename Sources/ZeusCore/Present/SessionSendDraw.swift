import Foundation

/// A spoken check of the session Send button, and the cards drawn while Zeus answers it.
///
/// With no session reply on the chat page, Send and Open are hidden. Send is dim until a reply
/// can be typed, and it says Sending while one is going out. Open is on the page when the
/// session's terminal can be brought forward. The words stay unspoken. Nothing is sent.
public enum SessionSendAsk {
    public static let unread = "I can't read the session send button."
    public static let words = ["Away", "Ready", "Dim", "Busy"]
    public static let opens = ["Hidden", "Shown"]

    /// True for a direct ask about those buttons. Whether a reply is typed stays its own ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "does", "the", "session", "send", "button", "say"], ["is", "the", "session", "send", "button", "dim"],
             ["session", "send", "button", "settings"], ["how", "is", "the", "session", "send", "button", "set"],
             ["is", "open", "on", "the", "session", "reply"], ["is", "the", "session", "send", "button", "saying", "sending"]:
            return true
        default:
            return false
        }
    }

    /// A send button the reply can draw uses that sentence. Anything else is unread.
    public static func line(word: String, open: String) -> String {
        guard known(word: word, open: open) else { return unread }
        if word == "Away" { return "No session reply is open, so Send and Open are hidden." }
        let said: String
        switch word {
        case "Busy": said = "The button says Sending\u{2026}"
        case "Dim": said = "The button says Send, and it is dim"
        default: said = "The button says Send"
        }
        return open == "Shown" ? "\(said), and Open is on the page." : "\(said)."
    }

    public static func known(word: String, open: String) -> Bool {
        guard words.contains(word), opens.contains(open) else { return false }
        if word == "Away" { return open == "Hidden" }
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

public struct SessionSendDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// Open with no reply draws Can't. Otherwise Send, then the two facts.
    public static func plan(word: String, open: String) -> SessionSendDraw {
        guard SessionSendAsk.known(word: word, open: open) else { return make(lines: ["Can't"]) }
        return make(lines: ["Word: \(word)", "Open: \(open)"])
    }

    /// The short line beside the bolt. The first beat says Send.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Send" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Send"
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

    private static func make(lines: [String]) -> SessionSendDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Send"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return SessionSendDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
