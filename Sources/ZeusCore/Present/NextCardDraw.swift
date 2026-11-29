import Foundation

/// A spoken check of the Home next-event card, and the cards drawn while Zeus answers it.
///
/// The card is off Home, clear, or holding one timed event. That event has started, or it is still ahead.
/// The title and the clock time stay unspoken. Nothing is fetched or opened.
public enum NextCardAsk {
    public static let unread = "I can't read the next event card."
    public static let sees = ["Off", "Clear", "Waiting"]
    public static let whens = ["Hidden", "Now", "Ahead"]

    /// True for a direct ask about the next-event card. Naming the event is not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["is", "the", "next", "event", "card", "on", "home"], ["is", "anything", "waiting", "on", "the", "next", "card"],
             ["next", "event", "card", "settings"], ["how", "is", "the", "next", "event", "card", "set"],
             ["has", "the", "event", "on", "the", "next", "card", "started"], ["is", "the", "next", "event", "card", "clear"]:
            return true
        default:
            return false
        }
    }

    /// Off hides the card. A clear card has nothing waiting. A waiting event has started, or it is still ahead.
    public static func line(see: String, when: String) -> String {
        guard known(see: see, when: when) else { return unread }
        switch see {
        case "Off":
            return "The next event card is not on Home."
        case "Clear":
            return "The next event card is up, and nothing is waiting."
        default:
            return when == "Now"
                ? "An event is on the next card, and it has started."
                : "An event is on the next card, and it has not started."
        }
    }

    public static func known(see: String, when: String) -> Bool {
        switch see {
        case "Off", "Clear":
            return when == "Hidden"
        case "Waiting":
            return when == "Now" || when == "Ahead"
        default:
            return false
        }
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

public struct NextCardDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// A started event while the card is clear draws Can't.
    public static func plan(see: String, when: String) -> NextCardDraw {
        guard NextCardAsk.known(see: see, when: when) else { return make(lines: ["Can't"]) }
        return make(lines: ["See: \(see)", "When: \(when)"])
    }

    /// The short line beside the bolt. The first beat says Next.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Next" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Next"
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

    private static func make(lines: [String]) -> NextCardDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Next"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return NextCardDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
