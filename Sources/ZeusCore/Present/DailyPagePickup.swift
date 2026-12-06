import Foundation

/// Spoken weather and agenda for the top-bar daily pages.
///
/// The pages speak the forecast and the events they already have. This does not fetch weather or calendar data.
public enum DailyPagePickup {
    /// The degrees the weather page prints, in the unit that page is using.
    /// Nil when the reading is not a finite number.
    public static func degrees(celsius: Double, useCelsius: Bool) -> Int? {
        let value = useCelsius ? celsius : celsius * 9 / 5 + 32
        guard value.isFinite else { return nil }
        let rounded = value.rounded()
        guard rounded.isFinite, let exact = Int(exactly: rounded) else { return nil }
        return exact
    }

    /// The sentence the weather page speaks. A missing forecast, or a blank sky, is not ready.
    public static func weather(degrees: Int, phrase: String, place: String, ready: Bool) -> String {
        guard ready, let line = WeatherAsk.line(degrees: degrees, phrase: phrase, place: place) else {
            return WeatherAsk.notReady
        }
        return line
    }

    /// The weather sentence inside today's brief. Nil when either reading is not finite.
    public static func briefWeather(celsius: Double, high: Double, useCelsius: Bool) -> String? {
        guard let now = degrees(celsius: celsius, useCelsius: useCelsius),
              let top = degrees(celsius: high, useCelsius: useCelsius) else { return nil }
        return "It's \(now) degrees, high of \(top)."
    }

    /// True when an event is still going and has a title the agenda can say.
    public static func isUpcoming(title: String, end: Date, now: Date) -> Bool {
        end > now && AgendaAsk.cardTitle(title, limit: 200) != nil
    }

    /// The agenda sentence. No usable event is clear, or the access line when Calendar is off and the list is empty.
    public static func agendaLine(accessDenied: Bool, count: Int, title: String, when: String, allDay: Bool) -> String {
        if let line = AgendaAsk.line(count: count, title: title, when: when, allDay: allDay) { return line }
        return accessDenied && count < 1 ? AgendaAsk.access : AgendaAsk.clear
    }
}
