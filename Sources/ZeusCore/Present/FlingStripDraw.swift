import Foundation

/// A spoken check of the nearby-strip buttons, and the cards drawn while Zeus answers it.
///
/// With no strip, Turn on and Pair are hidden. Off says Turn on. Local Network off says Open Settings.
/// While Fling is looking, AirDrop is on the strip, and Pair is on a Mac that is not paired yet.
/// Names stay unspoken. Nothing is turned on, paired, or sent.
public enum FlingStripAsk {
    public static let unread = "I can't read the fling strip buttons."
    public static let acts = ["Away", "Turn", "Settings", "Look"]
    public static let pairs = ["Hidden", "None", "Some"]

    /// True for a direct ask about those buttons. The nearby count is not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "does", "the", "fling", "strip", "button", "say"], ["is", "turn", "on", "on", "the", "fling", "strip"],
             ["fling", "strip", "button", "settings"], ["how", "is", "the", "fling", "strip", "button", "set"],
             ["is", "pair", "on", "a", "nearby", "mac"], ["is", "airdrop", "on", "the", "nearby", "strip"]:
            return true
        default:
            return false
        }
    }

    /// A strip the shelf can draw uses that sentence. Anything else is unread.
    public static func line(act: String, pair: String) -> String {
        guard known(act: act, pair: pair) else { return unread }
        switch act {
        case "Away": return "The nearby strip is not on the shelf, so Turn on and Pair are hidden."
        case "Turn": return "The fling strip says Turn on."
        case "Settings": return "The fling strip says Open Settings."
        default:
            if pair == "Some" { return "Fling is looking, AirDrop is on the strip, and Pair is on a Mac." }
            return "Fling is looking, AirDrop is on the strip, and Pair is hidden."
        }
    }

    public static func known(act: String, pair: String) -> Bool {
        guard acts.contains(act), pairs.contains(pair) else { return false }
        if act == "Look" { return pair == "None" || pair == "Some" }
        return pair == "Hidden"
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

public struct FlingStripDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// A missing strip with Pair filled draws Can't. Otherwise Strip, then the two facts.
    public static func plan(act: String, pair: String) -> FlingStripDraw {
        guard FlingStripAsk.known(act: act, pair: pair) else { return make(lines: ["Can't"]) }
        return make(lines: ["Act: \(act)", "Pair: \(pair)"])
    }

    /// The short line beside the bolt. The first beat says Strip.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Strip" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Strip"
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

    private static func make(lines: [String]) -> FlingStripDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Strip"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return FlingStripDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
