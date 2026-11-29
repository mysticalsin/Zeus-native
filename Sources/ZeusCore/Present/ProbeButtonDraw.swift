import Foundation

/// A spoken check of the endpoint test button, and the cards drawn while Zeus answers it.
///
/// The button says Test. It is dim until the address and the model are both set.
/// The row is idle, running, connected, or not connected. A dim row is not left running or connected.
/// The address stays unspoken. Nothing is tested.
public enum ProbeButtonAsk {
    public static let unread = "I can't read the endpoint test button."
    public static let presses = ["Away", "Dim", "Ready"]
    public static let marks = ["Away", "Idle", "Run", "Passed", "Failed"]

    /// Pairs the Any LLM card can actually draw. An edit clears a running or connected mark.
    private static let pairs: Set<String> = [
        "Away|Away",
        "Dim|Idle",
        "Dim|Failed",
        "Ready|Idle",
        "Ready|Run",
        "Ready|Passed",
        "Ready|Failed",
    ]

    /// True for a direct ask about that button. Save key and the endpoint setup stay their own asks.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "does", "the", "endpoint", "test", "button", "say"],
             ["does", "the", "endpoint", "test", "button", "say", "test"],
             ["endpoint", "test", "button", "settings"],
             ["how", "is", "the", "endpoint", "test", "button", "set"],
             ["is", "the", "endpoint", "test", "button", "dim"],
             ["is", "the", "endpoint", "test", "running"]:
            return true
        default:
            return false
        }
    }

    /// A pair the card can show uses that sentence. Anything else is unread.
    public static func line(press: String, mark: String) -> String {
        guard known(press: press, mark: mark) else { return unread }
        if press == "Away" { return "The endpoint test button is hidden." }
        let button = press == "Dim" ? "The button says Test, and it is dim" : "The button says Test"
        let result: String
        switch mark {
        case "Run": result = "The test is running"
        case "Passed": result = "The endpoint is connected"
        case "Failed": result = "The endpoint is not connected"
        default: result = "The endpoint has not been tested"
        }
        return "\(button). \(result)."
    }

    public static func known(press: String, mark: String) -> Bool {
        pairs.contains("\(press)|\(mark)")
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

public struct ProbeButtonDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// An unknown pair draws Can't. Otherwise Probe, then the two facts.
    public static func plan(press: String, mark: String) -> ProbeButtonDraw {
        guard ProbeButtonAsk.known(press: press, mark: mark) else { return make(lines: ["Can't"]) }
        return make(lines: ["Press: \(press)", "Mark: \(mark)"])
    }

    /// The short line beside the bolt. The first beat says Probe.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Probe" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Probe"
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

    private static func make(lines: [String]) -> ProbeButtonDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Probe"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return ProbeButtonDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
