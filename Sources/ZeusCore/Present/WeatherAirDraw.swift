import Foundation

/// A spoken check of the humidity and wind, and the cards drawn while Zeus answers it.
///
/// The humidity percent and the wind the weather page shows, in kilometers an hour.
/// The sky, the temperature, the city, and the rain stay their own asks. Nothing is fetched.
public enum WeatherAirAsk {
    public static let unread = "I can't read the humidity and wind."

    /// True for a direct ask about the humidity and wind. The sky is not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "is", "the", "humidity"], ["how", "strong", "is", "the", "wind"],
             ["humidity", "and", "wind", "settings"], ["is", "the", "wind", "calm"],
             ["how", "is", "the", "humidity", "set"], ["how", "is", "the", "humidity", "and", "wind", "set"]:
            return true
        default:
            return false
        }
    }

    /// A missing forecast hides both numbers. A ready forecast uses a humidity and a wind that fit.
    public static func line(see: String, humidity: String, wind: String) -> String {
        guard known(see: see, humidity: humidity, wind: wind) else { return unread }
        if see == "Missing" { return "The forecast isn't ready, so the humidity and wind are hidden." }
        guard let damp = Int(humidity), let speed = Int(wind) else { return unread }
        return "Humidity is \(damp) percent, and \(windLine(speed))."
    }

    public static func known(see: String, humidity: String, wind: String) -> Bool {
        switch see {
        case "Missing":
            return humidity == "Hidden" && wind == "Hidden"
        case "Ready":
            return number(humidity, through: 100) != nil && number(wind, through: 999) != nil
        default:
            return false
        }
    }

    private static func windLine(_ speed: Int) -> String {
        switch speed {
        case 0: "the wind is calm"
        case 1: "the wind is 1 kilometer an hour"
        default: "the wind is \(speed) kilometers an hour"
        }
    }

    private static func number(_ value: String, through limit: Int) -> Int? {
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

public struct WeatherAirDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// A humidity or wind that does not fit draws Can't.
    public static func plan(see: String, humidity: String, wind: String) -> WeatherAirDraw {
        guard WeatherAirAsk.known(see: see, humidity: humidity, wind: wind) else { return make(lines: ["Can't"]) }
        return make(lines: ["See: \(see)", "Humidity: \(humidity)", "Wind: \(wind)"])
    }

    /// The short line beside the bolt. The first beat says Air.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Air" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Air"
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

    private static func make(lines: [String]) -> WeatherAirDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Air"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return WeatherAirDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
