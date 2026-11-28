import Foundation

/// A spoken check of the Home feels-like card, and the cards drawn while Zeus answers it.
///
/// The card is off Home, waiting on a forecast, or ready. A ready card feels the same as the air,
/// or warmer or cooler by the degrees the card would print. The city and the sky stay unspoken.
/// Nothing is fetched.
public enum FeelsCardAsk {
    public static let unread = "I can't read the feels like card."
    public static let sees = ["Off", "Missing", "Ready"]
    public static let gaps = ["Hidden", "Same", "Warm", "Cool"]
    /// A printed gap stays inside this many degrees.
    public static let limit = 80

    /// True for a direct ask about the feels-like card. The weather page is not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["does", "it", "feel", "warmer", "than", "the", "air"], ["does", "it", "feel", "cooler", "than", "the", "air"],
             ["feels", "like", "card", "settings"], ["how", "is", "the", "feels", "like", "card", "set"],
             ["is", "the", "feels", "like", "card", "on", "home"], ["does", "it", "feel", "the", "same", "as", "the", "air"]:
            return true
        default:
            return false
        }
    }

    /// Off and a missing forecast hide the gap. A ready card is the same, warmer, or cooler.
    public static func line(see: String, gap: String, by: String) -> String {
        guard known(see: see, gap: gap, by: by) else { return unread }
        switch see {
        case "Off":
            return "The feels like card is not on Home."
        case "Missing":
            return "The forecast isn't ready, so the feels like card is hidden."
        default:
            guard let degrees = Int(by) else { return unread }
            switch gap {
            case "Same":
                return "It feels the same as the air."
            case "Warm":
                return degrees == 1 ? "It feels 1 degree warmer than the air." : "It feels \(degrees) degrees warmer than the air."
            default:
                return degrees == 1 ? "It feels 1 degree cooler than the air." : "It feels \(degrees) degrees cooler than the air."
            }
        }
    }

    public static func known(see: String, gap: String, by: String) -> Bool {
        switch see {
        case "Off", "Missing":
            return gap == "Hidden" && by == "Hidden"
        case "Ready":
            guard let degrees = number(by) else { return false }
            switch gap {
            case "Same": return degrees == 0
            case "Warm", "Cool": return (1...limit).contains(degrees)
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

public struct FeelsCardDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// A warm gap with no degrees draws Can't.
    public static func plan(see: String, gap: String, by: String) -> FeelsCardDraw {
        guard FeelsCardAsk.known(see: see, gap: gap, by: by) else { return make(lines: ["Can't"]) }
        return make(lines: ["See: \(see)", "Gap: \(gap)", "By: \(by)"])
    }

    /// The short line beside the bolt. The first beat says Feels.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Feels" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Feels"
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

    private static func make(lines: [String]) -> FeelsCardDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Feels"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return FeelsCardDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
