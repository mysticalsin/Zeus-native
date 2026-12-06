import Foundation

/// Pass 2 of the weather page and the Home agenda list inside the one top bar.
///
/// The weather facts stay separate, in reading order, so a narrow notch cannot hide humidity
/// behind the city. A night hour keeps a night symbol. The agenda reserves the time column
/// and keeps two rows. Nothing here fetches a forecast, opens Calendar, or moves.
public enum WeatherAgendaBarLayout {
    public static let pass = 2
    /// Four fact chips fit on one row from this width, in points.
    public static let wideWidth = 480.0
    public static let dayHourStart = 6
    public static let dayHourEnd = 18
    public static let agendaRows = 2
    public static let agendaTimeWidth = 56.0
    public static let agendaTitle = "Agenda"
    public static let emptyAgenda = "Nothing coming up"
    /// The spoken air ask accepts a wind speed only through this many kilometers an hour.
    public static let windCeiling = 999

    public struct Fact: Equatable, Sendable {
        public var label: String
        public var value: String
        public var spoken: String

        public init(label: String, value: String, spoken: String) {
            self.label = label
            self.value = value
            self.spoken = spoken
        }
    }

    /// Place, then feels-like, then humidity, then wind. A blank place or feels-like is left out.
    /// Humidity outside 0...100, and a wind that is not a real speed through 999 km/h, are left out.
    public static func facts(place: String, feels: String, humidity: Int, windKilometersPerHour: Double) -> [Fact] {
        var facts: [Fact] = []
        if let place = trimmed(place) {
            facts.append(Fact(label: "Place", value: place, spoken: "Place, \(place)"))
        }
        if let feels = trimmed(feels) {
            facts.append(Fact(label: "Feels", value: feels, spoken: "Feels like \(feels)"))
        }
        if (0...100).contains(humidity) {
            facts.append(Fact(label: "Humidity", value: "\(humidity)%", spoken: "Humidity, \(humidity) percent"))
        }
        if let speed = kilometersPerHour(windKilometersPerHour) {
            let unit = speed == 1 ? "kilometer an hour" : "kilometers an hour"
            facts.append(Fact(label: "Wind", value: "\(speed) km/h", spoken: "Wind, \(speed) \(unit)"))
        }
        return facts
    }

    /// One row when the band is wide, or when two chips already fit. A narrow band with three
    /// or four chips breaks after the first half and keeps every chip.
    public static func factRows(count: Int, width: Double) -> [[Int]] {
        guard count > 0 else { return [] }
        let wide = width.isFinite && width >= wideWidth
        if wide || count <= 2 { return [Array(0..<count)] }
        let first = split(count)
        return [Array(0..<first), Array(first..<count)]
    }

    /// How many chips sit on the first row when the band wraps.
    public static func split(_ count: Int) -> Int {
        guard count > 2 else { return max(count, 0) }
        return (count + 1) / 2
    }

    /// Local hour 6 through 17 is day. Anything else, including a broken hour, is night.
    public static func hourIsDay(_ hour: Int) -> Bool {
        (dayHourStart..<dayHourEnd).contains(hour)
    }

    public static func hourSymbol(sky: WeatherSnapshot.Sky, hour: Int) -> String {
        WeatherSnapshot.symbol(for: sky, isDay: hourIsDay(hour))
    }

    /// High then low. A blank side hides the line.
    public static func rangeLine(high: String, low: String) -> String? {
        guard let high = trimmed(high), let low = trimmed(low) else { return nil }
        return "H \(high)  L \(low)"
    }

    /// Indexes of titles that still have words, in order. The list draws the first `agendaRows`.
    public static func keptTitleIndexes(_ titles: [String]) -> [Int] {
        titles.enumerated().compactMap { index, title in trimmed(title) == nil ? nil : index }
    }

    /// The quieter line under Agenda. Zero kept events say the list is clear.
    public static func countLine(kept: Int) -> String {
        guard kept > 0 else { return emptyAgenda }
        return "\(kept) coming up"
    }

    /// A finite speed from 0 through 999 km/h, rounded. Anything else is not shown.
    public static func kilometersPerHour(_ speed: Double) -> Int? {
        guard speed.isFinite, speed >= 0, speed < Double(windCeiling) + 0.5 else { return nil }
        let rounded = Int(speed.rounded())
        guard (0...windCeiling).contains(rounded) else { return nil }
        return rounded
    }

    private static func trimmed(_ raw: String) -> String? {
        let flat = raw.replacingOccurrences(of: "\n", with: " ")
        let trimmed = flat.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
