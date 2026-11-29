import Foundation

/// A spoken check of the Home wind card, and the cards drawn while Zeus answers it.
///
/// The card is off Home, waiting on a forecast, or ready. A ready card prints kilometers or miles,
/// and the speed the card would print. The city stays unspoken. Nothing is fetched.
public enum WindCardAsk {
    public static let unread = "I can't read the wind card."
    public static let sees = ["Off", "Missing", "Ready"]
    public static let units = ["Hidden", "Kilometers", "Miles"]
    /// A printed speed stays inside this many units an hour.
    public static let limit = 999

    /// True for a direct ask about the wind card. The weather page's wind is not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["is", "the", "wind", "card", "on", "home"], ["is", "the", "wind", "card", "in", "miles"],
             ["wind", "card", "settings"], ["how", "is", "the", "wind", "card", "set"],
             ["is", "the", "wind", "card", "calm"], ["how", "fast", "is", "the", "home", "wind", "card"]:
            return true
        default:
            return false
        }
    }

    /// Off and a missing forecast hide the speed. A ready card names the unit and the printed speed.
    public static func line(see: String, unit: String, pace: String) -> String {
        guard known(see: see, unit: unit, pace: pace) else { return unread }
        switch see {
        case "Off":
            return "The wind card is not on Home."
        case "Missing":
            return "The forecast isn't ready, so the wind card is hidden."
        default:
            guard let speed = Int(pace) else { return unread }
            if speed == 0 {
                return unit == "Miles" ? "The wind card is calm, in miles an hour." : "The wind card is calm, in kilometers an hour."
            }
            if unit == "Miles" {
                return speed == 1 ? "The wind card says 1 mile an hour." : "The wind card says \(speed) miles an hour."
            }
            return speed == 1 ? "The wind card says 1 kilometer an hour." : "The wind card says \(speed) kilometers an hour."
        }
    }

    public static func known(see: String, unit: String, pace: String) -> Bool {
        switch see {
        case "Off", "Missing":
            return unit == "Hidden" && pace == "Hidden"
        case "Ready":
            return (unit == "Kilometers" || unit == "Miles") && number(pace) != nil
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

public struct WindCardDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// A speed with no unit draws Can't.
    public static func plan(see: String, unit: String, pace: String) -> WindCardDraw {
        guard WindCardAsk.known(see: see, unit: unit, pace: pace) else { return make(lines: ["Can't"]) }
        return make(lines: ["See: \(see)", "Unit: \(unit)", "Pace: \(pace)"])
    }

    /// The short line beside the bolt. The first beat says Wind.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Wind" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Wind"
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

    private static func make(lines: [String]) -> WindCardDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Wind"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return WindCardDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
