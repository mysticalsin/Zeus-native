import Foundation

/// A spoken pickup of the forecast and the agenda together, and the cards drawn while Zeus answers it.
///
/// The sky and the temperature stay on the weather ask. What is left stays on the agenda ask.
/// This ask only answers when both are named. Nothing is fetched and no calendar prompt is raised.
public enum WeatherAgendaPickupAsk {
    /// Degrees outside this band are not a forecast this card will read.
    public static let degreeRange = -200...200

    /// True for a direct ask for the forecast and the agenda together.
    /// The weather on its own, and the agenda on its own, are not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["weather", "and", "agenda"], ["weather", "and", "my", "agenda"],
             ["the", "weather", "and", "the", "agenda"], ["the", "weather", "and", "my", "agenda"],
             ["weather", "agenda"],
             ["what", "is", "the", "weather", "and", "my", "agenda"],
             ["what", "is", "the", "weather", "and", "the", "agenda"],
             ["how", "is", "the", "weather", "and", "my", "agenda"],
             ["how", "is", "the", "weather", "and", "what", "is", "on", "my", "agenda"],
             ["how", "is", "the", "weather", "and", "what", "is", "on", "the", "agenda"],
             ["what", "is", "the", "weather", "and", "what", "is", "on", "my", "agenda"],
             ["pick", "up", "the", "weather", "and", "the", "agenda"],
             ["pick", "up", "the", "weather", "and", "my", "agenda"],
             ["pick", "up", "weather", "and", "agenda"],
             ["pickup", "the", "weather", "and", "the", "agenda"],
             ["pickup", "weather", "and", "agenda"]:
            return true
        default:
            return false
        }
    }

    /// A missing forecast says the weather is not ready. No readable event says the agenda is clear,
    /// unless the calendar was denied, in which case the agenda sentence asks for access.
    public static func compose(
        degrees: Int?,
        phrase: String,
        place: String,
        agendaCount: Int,
        agendaTitle: String,
        agendaWhen: String,
        agendaAllDay: Bool,
        agendaDenied: Bool
    ) -> WeatherAgendaPickup {
        let weather = weatherPart(degrees: degrees, phrase: phrase, place: place)
        let agenda = agendaPart(
            count: agendaCount, title: agendaTitle, when: agendaWhen, allDay: agendaAllDay, denied: agendaDenied
        )
        return WeatherAgendaPickup(
            spoken: "\(weather.spoken) \(agenda.spoken)",
            weatherCard: weather.card,
            agendaCard: agenda.card
        )
    }

    private static func weatherPart(degrees: Int?, phrase: String, place: String) -> (spoken: String, card: String) {
        guard let degrees, degreeRange.contains(degrees),
              let spoken = WeatherAsk.line(degrees: degrees, phrase: phrase, place: place) else {
            return (WeatherAsk.notReady, "Not ready")
        }
        return (spoken, "\(degrees) degrees")
    }

    private static func agendaPart(
        count: Int, title: String, when: String, allDay: Bool, denied: Bool
    ) -> (spoken: String, card: String) {
        if count >= 1,
           let spoken = AgendaAsk.line(count: count, title: title, when: when, allDay: allDay),
           let title = AgendaAsk.cardTitle(title) {
            let card = count == 1 ? title : "\(count) left"
            return (spoken, card)
        }
        if count < 1, denied { return (AgendaAsk.access, "Access") }
        return (AgendaAsk.clear, "Clear")
    }

    private static func words(in text: String) -> [String] {
        var folded = text.replacingOccurrences(of: "\u{2019}", with: "'")
            .replacingOccurrences(of: "\u{2018}", with: "'")
            .lowercased()
        folded = folded.replacingOccurrences(of: "what's", with: "what is")
        folded = folded.replacingOccurrences(of: "whats", with: "what is")
        folded = folded.replacingOccurrences(of: "how's", with: "how is")
        folded = folded.replacingOccurrences(of: "hows", with: "how is")
        let raw = folded.split { !$0.isLetter && !$0.isNumber && $0 != "'" }.map { String($0).replacingOccurrences(of: "'", with: "") }
        var words = raw.filter { !$0.isEmpty }
        let lead: Set<String> = ["hey", "hi", "ok", "okay", "zeus", "please", "um", "uh"]
        let tail: Set<String> = ["please", "now", "thanks"]
        while let first = words.first, lead.contains(first), words.count > 1 { words.removeFirst() }
        while let last = words.last, tail.contains(last), words.count > 1 { words.removeLast() }
        return words
    }
}

public struct WeatherAgendaPickup: Equatable, Sendable {
    public var spoken: String
    public var weatherCard: String
    public var agendaCard: String

    public init(spoken: String, weatherCard: String, agendaCard: String) {
        self.spoken = spoken
        self.weatherCard = weatherCard
        self.agendaCard = agendaCard
    }
}

public struct WeatherAgendaPickupDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule
    public var weatherCard: String
    public var agendaCard: String

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule, weatherCard: String, agendaCard: String) {
        self.draw = draw
        self.schedule = schedule
        self.weatherCard = weatherCard
        self.agendaCard = agendaCard
    }

    /// A blank or oversized card draws Can't. Otherwise Pickup, then the forecast, then the agenda.
    public static func plan(weather: String, agenda: String) -> WeatherAgendaPickupDraw {
        guard let weather = card(weather), let agenda = card(agenda) else {
            return make(lines: ["Can't"], weather: "", agenda: "")
        }
        return make(lines: [weather, agenda], weather: weather, agenda: agenda)
    }

    /// The short line beside the bolt. The first beat says Pickup.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = schedule.revealed(at: elapsed)
        guard let last = shown.last, last >= 1 else { return "Pickup" }
        if last >= 2, !agendaCard.isEmpty { return agendaCard }
        if !weatherCard.isEmpty { return weatherCard }
        return "Can't"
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

    private static func make(lines: [String], weather: String, agenda: String) -> WeatherAgendaPickupDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Pickup"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return WeatherAgendaPickupDraw(
            draw: draw, schedule: ExplainBeatSchedule(indexes: indexes), weatherCard: weather, agendaCard: agenda
        )
    }

    private static func card(_ raw: String) -> String? {
        let flat = raw.replacingOccurrences(of: "\n", with: " ")
        let trimmed = flat.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= TalkDraw.maxTextCharacters else { return nil }
        return trimmed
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
