import Foundation

/// A spoken check of the meeting card button, and the cards drawn while Zeus answers it.
///
/// The button is hidden, or it says Join, Record, Allow, Try again, Switch, or Cancel.
/// Another app is on the menu only while the button says Join. App names stay unspoken.
/// Nothing is joined, recorded, or cancelled.
public enum CardButtonAsk {
    public static let unread = "I can't read the meeting card button."
    public static let faces = ["Empty", "Join", "Record", "Allow", "Again", "Switch", "Cancel"]
    public static let mores = ["Hidden", "Shown"]

    /// True for a direct ask about that button. The day's events stay their own ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "does", "the", "meeting", "card", "button", "say"],
             ["does", "the", "meeting", "card", "say", "record"],
             ["meeting", "card", "button", "settings"],
             ["how", "is", "the", "meeting", "card", "button", "set"],
             ["does", "the", "meeting", "card", "say", "join"],
             ["is", "another", "app", "on", "the", "meeting", "card"]:
            return true
        default:
            return false
        }
    }

    /// A button the card can show uses that sentence. Anything else is unread.
    public static func line(face: String, more: String) -> String {
        guard known(face: face, more: more) else { return unread }
        switch face {
        case "Empty": return "The meeting card button is hidden."
        case "Join":
            return more == "Shown"
                ? "The meeting card button says Join, and another app is on the menu."
                : "The meeting card button says Join."
        case "Record": return "The meeting card button says Record."
        case "Allow": return "The meeting card button says Allow."
        case "Again": return "The meeting card button says Try again."
        case "Switch": return "The meeting card button says Switch."
        default: return "The meeting card button says Cancel."
        }
    }

    public static func known(face: String, more: String) -> Bool {
        guard faces.contains(face), mores.contains(more) else { return false }
        if more == "Shown" { return face == "Join" }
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

public struct CardButtonDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// An unknown pair draws Can't. Otherwise Card, then the two facts.
    public static func plan(face: String, more: String) -> CardButtonDraw {
        guard CardButtonAsk.known(face: face, more: more) else { return make(lines: ["Can't"]) }
        return make(lines: ["Face: \(face)", "More: \(more)"])
    }

    /// The short line beside the bolt. The first beat says Card.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Card" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Card"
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

    private static func make(lines: [String]) -> CardButtonDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Card"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return CardButtonDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
