import Foundation

/// A spoken check of the Polyglot page buttons, and the cards drawn while Zeus answers it.
///
/// Off that page, Start and Pop out are hidden. On it, the round button says Start Polyglot or
/// Stop Polyglot, and the other says Pop out floating captions or Close the floating captions.
/// Nothing is started or popped out.
public enum PolyglotButtonAsk {
    public static let unread = "I can't read the Polyglot buttons."
    public static let runs = ["Away", "Start", "Stop"]
    public static let floats = ["Hidden", "Pop", "Close"]

    /// True for a direct ask about those buttons. Whether Polyglot is on stays its own ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "does", "the", "polyglot", "start", "button", "say"], ["does", "the", "polyglot", "start", "button", "say", "stop"],
             ["polyglot", "start", "button", "settings"], ["how", "is", "the", "polyglot", "start", "button", "set"],
             ["does", "the", "polyglot", "page", "say", "pop", "out", "floating", "captions"],
             ["does", "the", "polyglot", "page", "say", "close", "the", "floating", "captions"]:
            return true
        default:
            return false
        }
    }

    /// A button pair the page can draw uses that sentence. Anything else is unread.
    public static func line(run: String, float: String) -> String {
        guard known(run: run, float: float) else { return unread }
        if run == "Away" { return "The Polyglot page is not up, so Start and Pop out are hidden." }
        let play = run == "Stop" ? "Stop Polyglot" : "Start Polyglot"
        let other = float == "Close" ? "Close the floating captions" : "Pop out floating captions"
        return "The button says \(play), and the other says \(other)."
    }

    public static func known(run: String, float: String) -> Bool {
        guard runs.contains(run), floats.contains(float) else { return false }
        if run == "Away" { return float == "Hidden" }
        return float == "Pop" || float == "Close"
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

public struct PolyglotButtonDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// Pop out off the page draws Can't. Otherwise Start, then the two facts.
    public static func plan(run: String, float: String) -> PolyglotButtonDraw {
        guard PolyglotButtonAsk.known(run: run, float: float) else { return make(lines: ["Can't"]) }
        return make(lines: ["Run: \(run)", "Float: \(float)"])
    }

    /// The short line beside the bolt. The first beat says Start.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Start" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Start"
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

    private static func make(lines: [String]) -> PolyglotButtonDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Start"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return PolyglotButtonDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
