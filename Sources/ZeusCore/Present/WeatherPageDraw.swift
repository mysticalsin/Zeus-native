import Foundation

/// A spoken check of the weather page, and the cards drawn while Zeus answers it.
///
/// Whether the forecast is ready, still loading, or needs a city, and whether the rain banner is showing.
/// The sky, the temperature, the city, and when the rain arrives stay their own asks. Nothing is fetched.
public enum WeatherPageAsk {
    public static let unread = "I can't read the weather page."
    public static let forecasts = ["Ready", "Waiting", "Needs"]
    public static let banners = ["Shown", "Hidden"]

    /// True for a direct ask about the weather page. The sky and the rain time are not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["is", "the", "forecast", "ready"], ["is", "the", "rain", "banner", "showing"],
             ["weather", "page", "settings"], ["how", "is", "the", "weather", "page", "set"],
             ["is", "the", "weather", "loaded"], ["does", "the", "weather", "need", "a", "city"]:
            return true
        default:
            return false
        }
    }

    /// The rain banner shows only once a forecast is ready.
    public static func line(forecast: String, banner: String) -> String {
        guard known(forecast: forecast, banner: banner) else { return unread }
        let sky: String
        switch forecast {
        case "Ready": sky = "The forecast is ready"
        case "Waiting": sky = "The forecast is still loading"
        case "Needs": sky = "The forecast needs a city"
        default: return unread
        }
        let rain = banner == "Shown" ? "the rain banner is showing" : "the rain banner is hidden"
        return "\(sky), and \(rain)."
    }

    public static func known(forecast: String, banner: String) -> Bool {
        guard forecasts.contains(forecast), banners.contains(banner) else { return false }
        return banner == "Hidden" || forecast == "Ready"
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

public struct WeatherPageDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// A rain banner without a forecast draws Can't. Otherwise Sky, then the forecast and the banner.
    public static func plan(forecast: String, banner: String) -> WeatherPageDraw {
        guard WeatherPageAsk.known(forecast: forecast, banner: banner) else { return make(lines: ["Can't"]) }
        return make(lines: ["Forecast: \(forecast)", "Banner: \(banner)"])
    }

    /// The short line beside the bolt. The first beat says Sky.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Sky" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Sky"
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

    private static func make(lines: [String]) -> WeatherPageDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Sky"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return WeatherPageDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
