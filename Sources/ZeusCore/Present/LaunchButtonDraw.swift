import Foundation

/// A spoken check of the new chat Start button and Allow once, and the cards drawn while Zeus answers it.
///
/// Start is hidden until a new chat is open. It says Start, Start dim, or Starting. Allow once is on a
/// session decision, and it is hidden while that form is open. Nothing is started or allowed.
public enum LaunchButtonAsk {
    public static let unread = "I can't read the new chat start button."
    public static let starts = ["Hidden", "Ready", "Dim", "Busy"]
    public static let gates = ["Hidden", "Shown"]

    /// True for a direct ask about those buttons. The form fields and the session Send stay their own asks.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "does", "the", "new", "chat", "start", "button", "say"],
             ["does", "the", "new", "chat", "start", "button", "say", "starting"],
             ["new", "chat", "start", "button", "settings"],
             ["how", "is", "the", "new", "chat", "start", "button", "set"],
             ["is", "allow", "once", "on", "the", "chat", "page"],
             ["is", "the", "new", "chat", "start", "button", "dim"]:
            return true
        default:
            return false
        }
    }

    /// A pair the chat page can show uses that sentence. Anything else is unread.
    public static func line(start: String, gate: String) -> String {
        guard known(start: start, gate: gate) else { return unread }
        let first: String
        switch start {
        case "Ready": first = "The button says Start"
        case "Dim": first = "The button says Start, and it is dim"
        case "Busy": first = "The button says Starting\u{2026}"
        default: first = "The new chat start button is hidden"
        }
        let second = gate == "Shown" ? "the button says Allow once" : "Allow once is hidden"
        return "\(first), and \(second)."
    }

    public static func known(start: String, gate: String) -> Bool {
        guard starts.contains(start), gates.contains(gate) else { return false }
        if start != "Hidden" { return gate == "Hidden" }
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

public struct LaunchButtonDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// An unknown pair draws Can't. Otherwise Launch, then the two facts.
    public static func plan(start: String, gate: String) -> LaunchButtonDraw {
        guard LaunchButtonAsk.known(start: start, gate: gate) else { return make(lines: ["Can't"]) }
        return make(lines: ["Start: \(start)", "Gate: \(gate)"])
    }

    /// The short line beside the bolt. The first beat says Launch.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Launch" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Launch"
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

    private static func make(lines: [String]) -> LaunchButtonDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Launch"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return LaunchButtonDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
