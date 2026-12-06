import Testing
@testable import ZeusCore

struct WeatherAgendaBarLayoutTests {
    @Test func weatherFactsStayInOrderAndANightHourUsesTheMoon() {
        let facts = WeatherAgendaBarLayout.facts(
            place: "  Paris\n", feels: "18°", humidity: 62, windKilometersPerHour: 12.4)
        #expect(facts.map(\.label) == ["Place", "Feels", "Humidity", "Wind"])
        #expect(facts.map(\.value) == ["Paris", "18°", "62%", "12 km/h"])
        #expect(facts[0].spoken == "Place, Paris")
        #expect(facts[3].spoken == "Wind, 12 kilometers an hour")

        let noPlace = WeatherAgendaBarLayout.facts(
            place: "   ", feels: "", humidity: 101, windKilometersPerHour: .nan)
        #expect(noPlace.isEmpty)

        #expect(WeatherAgendaBarLayout.kilometersPerHour(0) == 0)
        #expect(WeatherAgendaBarLayout.kilometersPerHour(1) == 1)
        #expect(WeatherAgendaBarLayout.facts(place: "", feels: "", humidity: -1, windKilometersPerHour: 1)
            .map(\.spoken) == ["Wind, 1 kilometer an hour"])
        #expect(WeatherAgendaBarLayout.kilometersPerHour(999.4) == 999)
        #expect(WeatherAgendaBarLayout.kilometersPerHour(999.6) == nil)
        #expect(WeatherAgendaBarLayout.kilometersPerHour(-3) == nil)
        #expect(WeatherAgendaBarLayout.kilometersPerHour(.infinity) == nil)

        #expect(WeatherAgendaBarLayout.factRows(count: 4, width: 480) == [[0, 1, 2, 3]])
        #expect(WeatherAgendaBarLayout.factRows(count: 4, width: 479) == [[0, 1], [2, 3]])
        #expect(WeatherAgendaBarLayout.factRows(count: 3, width: .nan) == [[0, 1], [2]])
        #expect(WeatherAgendaBarLayout.factRows(count: 2, width: 100) == [[0, 1]])
        #expect(WeatherAgendaBarLayout.factRows(count: 0, width: 800).isEmpty)
        #expect(WeatherAgendaBarLayout.split(4) == 2)
        #expect(WeatherAgendaBarLayout.split(3) == 2)

        #expect(WeatherAgendaBarLayout.rangeLine(high: "22°", low: "14°") == "H 22°  L 14°")
        #expect(WeatherAgendaBarLayout.rangeLine(high: " ", low: "14°") == nil)

        #expect(WeatherAgendaBarLayout.hourIsDay(6))
        #expect(WeatherAgendaBarLayout.hourIsDay(17))
        #expect(!WeatherAgendaBarLayout.hourIsDay(18))
        #expect(!WeatherAgendaBarLayout.hourIsDay(5))
        #expect(!WeatherAgendaBarLayout.hourIsDay(-1))
        #expect(!WeatherAgendaBarLayout.hourIsDay(24))
        #expect(WeatherAgendaBarLayout.hourSymbol(sky: .clear, hour: 21) == "moon.stars.fill")
        #expect(WeatherAgendaBarLayout.hourSymbol(sky: .clear, hour: 15) == "sun.max.fill")
        #expect(WeatherAgendaBarLayout.hourSymbol(sky: .partlyCloudy, hour: 3) == "cloud.moon.fill")
        #expect(WeatherAgendaBarLayout.hourSymbol(sky: .rain, hour: 12) == "cloud.rain.fill")
        #expect(WeatherAgendaBarLayout.pass == 2)
    }

    @Test func agendaKeepsTwoRowsAndReservesTheTime() {
        let titles = ["  Standup ", "", "Launch review", "Retro"]
        let kept = WeatherAgendaBarLayout.keptTitleIndexes(titles)
        #expect(kept == [0, 2, 3])
        #expect(Array(kept.prefix(WeatherAgendaBarLayout.agendaRows)) == [0, 2])
        #expect(WeatherAgendaBarLayout.countLine(kept: kept.count) == "3 coming up")
        #expect(WeatherAgendaBarLayout.countLine(kept: 0) == "Nothing coming up")
        #expect(WeatherAgendaBarLayout.countLine(kept: 1) == "1 coming up")
        #expect(WeatherAgendaBarLayout.agendaTitle == "Agenda")
        #expect(WeatherAgendaBarLayout.agendaTimeWidth == 56)
        #expect(WeatherAgendaBarLayout.emptyAgenda == "Nothing coming up")
        #expect(WeatherAgendaBarLayout.keptTitleIndexes(["\n", "   "]).isEmpty)
    }
}
