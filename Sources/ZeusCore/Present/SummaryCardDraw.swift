import Foundation

/// A spoken check of the Home weather summary, and the cards drawn while Zeus answers it.
///
/// The card is off Home, waiting on a forecast, or ready. A ready card names the sky and the degrees it prints.
/// The city stays unspoken. Nothing is fetched.
public enum SummaryCardAsk {
    public static let unread = "I can't read the weather card."
    public static let sees = ["Off", "Missing", "Ready"]
    public static let skies = ["Hidden", "Clear", "Night", "Partly", "Cloudy", "Fog", "Drizzle", "Rain", "Snow", "Storm"]
    /// A printed temperature stays inside this range.
    public static let cold = -80
    public static let hot = 140

    /// True for a direct ask about the weather summary card. The forecast page is not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["is", "the", "weather", "card", "on", "home"], ["what", "does", "the", "weather", "card", "say"],
             ["weather", "card", "settings"], ["how", "is", "the", "weather", "card", "set"],
             ["is", "the", "weather", "card", "clear"], ["how", "warm", "is", "the", "home", "weather", "card"]:
            return true
        default:
            return false
        }
    }

    /// Off and a missing forecast hide the sky. A ready card names the sky and the printed degrees.
    public static func line(see: String, sky: String, degrees: String) -> String {
        guard known(see: see, sky: sky, degrees: degrees) else { return unread }
        switch see {
        case "Off":
            return "The weather card is not on Home."
        case "Missing":
            return "The forecast isn't ready, so the weather card is hidden."
        default:
            guard let number = Int(degrees) else { return unread }
            return "The weather card is \(skyLine(sky)), at \(degreeLine(number))."
        }
    }

    public static func known(see: String, sky: String, degrees: String) -> Bool {
        switch see {
        case "Off", "Missing":
            return sky == "Hidden" && degrees == "Hidden"
        case "Ready":
            return skies.contains(sky) && sky != "Hidden" && number(degrees) != nil
        default:
            return false
        }
    }

    private static func skyLine(_ sky: String) -> String {
        switch sky {
        case "Clear": "clear"
        case "Night": "a clear night"
        case "Partly": "partly cloudy"
        case "Cloudy": "cloudy"
        case "Fog": "fog"
        case "Drizzle": "drizzle"
        case "Rain": "rain"
        case "Snow": "snow"
        default: "a storm"
        }
    }

    private static func degreeLine(_ number: Int) -> String {
        if number == 1 { return "1 degree" }
        if number == -1 { return "minus 1 degree" }
        if number < 0 { return "minus \(-number) degrees" }
        return "\(number) degrees"
    }

    private static func number(_ value: String) -> Int? {
        guard let number = Int(value), (cold...hot).contains(number), String(number) == value else { return nil }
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

public struct SummaryCardDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// A sky with no degrees draws Can't.
    public static func plan(see: String, sky: String, degrees: String) -> SummaryCardDraw {
        guard SummaryCardAsk.known(see: see, sky: sky, degrees: degrees) else { return make(lines: ["Can't"]) }
        return make(lines: ["See: \(see)", "Sky: \(sky)", "Degrees: \(degrees)"])
    }

    /// The short line beside the bolt. The first beat says Summary.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Summary" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Summary"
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

    private static func make(lines: [String]) -> SummaryCardDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Summary"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return SummaryCardDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
