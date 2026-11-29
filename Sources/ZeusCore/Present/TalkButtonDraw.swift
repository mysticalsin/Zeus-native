import Foundation

/// A spoken check of the explanation talk buttons, and the cards drawn while Zeus answers it.
///
/// Speak is on the open pane, and it is dim until the conversation can be touched.
/// The other button says Hold to talk, or Stop listening while a request is being spoken.
/// Hold to talk is dim until that button can be pressed. Nothing is spoken or started.
public enum TalkButtonAsk {
    public static let unread = "I can't read the explanation talk button."
    public static let speaks = ["Away", "Dim", "Ready"]
    public static let talks = ["Away", "Soft", "Hold", "Stop"]

    /// Pairs the pane can actually draw. A pressable Hold to talk needs Speak ready.
    private static let pairs: Set<String> = [
        "Away|Away",
        "Dim|Soft",
        "Dim|Stop",
        "Ready|Hold",
        "Ready|Soft",
        "Ready|Stop",
    ]

    /// True for a direct ask about those buttons. Playback and the prompt chips stay their own asks.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "does", "the", "explanation", "talk", "button", "say"],
             ["does", "the", "explanation", "talk", "button", "say", "hold", "to", "talk"],
             ["explanation", "talk", "button", "settings"],
             ["how", "is", "the", "explanation", "talk", "button", "set"],
             ["does", "the", "explanation", "talk", "button", "say", "stop", "listening"],
             ["is", "the", "explanation", "talk", "button", "hidden"]:
            return true
        default:
            return false
        }
    }

    /// A pair the pane can show uses that sentence. Anything else is unread.
    public static func line(speak: String, talk: String) -> String {
        guard known(speak: speak, talk: talk) else { return unread }
        if speak == "Away" { return "The explanation talk buttons are hidden." }
        let first = speak == "Dim" ? "Speak is dim" : "The button says Speak"
        let second: String
        switch talk {
        case "Stop": second = "the button says Stop listening"
        case "Hold": second = "the button says Hold to talk"
        default: second = "Hold to talk is dim"
        }
        return "\(first), and \(second)."
    }

    public static func known(speak: String, talk: String) -> Bool {
        pairs.contains("\(speak)|\(talk)")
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

public struct TalkButtonDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// An unknown pair draws Can't. Otherwise Talk, then the two facts.
    public static func plan(speak: String, talk: String) -> TalkButtonDraw {
        guard TalkButtonAsk.known(speak: speak, talk: talk) else { return make(lines: ["Can't"]) }
        return make(lines: ["Speak: \(speak)", "Talk: \(talk)"])
    }

    /// The short line beside the bolt. The first beat says Talk.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Talk" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Talk"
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

    private static func make(lines: [String]) -> TalkButtonDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Talk"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return TalkButtonDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
