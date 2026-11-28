import Foundation

/// A spoken check of the Home countdown card, and the cards drawn while Zeus answers it.
///
/// The card is off Home, waiting for a date, or ready. A ready card says today, days to go, or days ago.
/// The title stays unspoken. Nothing is changed.
public enum CountCardAsk {
    public static let unread = "I can't read the countdown card."
    public static let sees = ["Off", "Empty", "Ready"]
    public static let whens = ["Hidden", "Today", "Ahead", "Ago"]
    /// The big number on the card stays inside this many days.
    public static let limit = 9999

    /// True for a direct ask about the countdown card. Naming the countdown is not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["is", "the", "countdown", "card", "on", "home"], ["is", "a", "countdown", "date", "set"],
             ["countdown", "card", "settings"], ["how", "is", "the", "countdown", "card", "set"],
             ["is", "the", "countdown", "card", "on", "today"], ["how", "many", "days", "does", "the", "countdown", "card", "say"]:
            return true
        default:
            return false
        }
    }

    /// Off hides the card. An empty card has no date. A ready card says the day word it prints.
    public static func line(see: String, when: String, count: String) -> String {
        guard known(see: see, when: when, count: count) else { return unread }
        switch see {
        case "Off":
            return "The countdown card is not on Home."
        case "Empty":
            return "The countdown card is on Home, and no date is set."
        default:
            guard let days = Int(count) else { return unread }
            switch when {
            case "Today":
                return "The countdown card says today."
            case "Ahead":
                return days == 1 ? "The countdown card says 1 day to go." : "The countdown card says \(days) days to go."
            default:
                return days == 1 ? "The countdown card says 1 day ago." : "The countdown card says \(days) days ago."
            }
        }
    }

    public static func known(see: String, when: String, count: String) -> Bool {
        switch see {
        case "Off", "Empty":
            return when == "Hidden" && count == "Hidden"
        case "Ready":
            guard let days = number(count) else { return false }
            switch when {
            case "Today": return days == 0
            case "Ahead", "Ago": return (1...limit).contains(days)
            default: return false
            }
        default:
            return false
        }
    }

    private static func number(_ value: String) -> Int? {
        guard let number = Int(value), (0...limit).contains(number), String(number) == value else { return nil }
        return number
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

public struct CountCardDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// A day count with no date draws Can't.
    public static func plan(see: String, when: String, count: String) -> CountCardDraw {
        guard CountCardAsk.known(see: see, when: when, count: count) else { return make(lines: ["Can't"]) }
        return make(lines: ["See: \(see)", "When: \(when)", "Count: \(count)"])
    }

    /// The short line beside the bolt. The first beat says Count.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Count" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Count"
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

    private static func make(lines: [String]) -> CountCardDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Count"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return CountCardDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
