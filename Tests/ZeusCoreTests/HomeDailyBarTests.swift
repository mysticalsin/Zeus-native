import Testing
@testable import ZeusCore

@Suite struct HomeDailyBarTests {
    @Test func openHomeOffersWeatherAgendaAndTodo() {
        let offered = HomeDailyBar.offered(primaryVisible: TopBarLayout.defaultRow)
        #expect(offered == [.today, .music, .calendar, .todo, .weather])
        #expect(HomeDailyBar.tab(opening: .weather) == .weather)
        #expect(HomeDailyBar.tab(opening: .agenda) == .calendar)
        #expect(HomeDailyBar.tab(opening: .todo) == .todo)
    }

    @Test func aDailyPageAlreadyOnTheRowIsNotRepeated() {
        let primary: [TopBarTab] = [.home, .weather, .calendar, .todo, .tiling]
        #expect(HomeDailyBar.offered(primaryVisible: primary) == [.today, .music])
    }
}

@Suite struct ForecastCityTests {
    @Test func aTimeZoneCityIsEnoughToFetchAndABlankCityIsNot() {
        #expect(ForecastCity.fromTimeZoneIdentifier("America/Sao_Paulo") == "Sao Paulo")
        #expect(ForecastCity.fromTimeZoneIdentifier("America/Argentina/Buenos_Aires") == "Buenos Aires")
        #expect(ForecastCity.fromTimeZoneIdentifier("UTC") == "")
        #expect(ForecastCity.resolved(savedCity: "  Lisbon  ", timeZoneIdentifier: "UTC") == "Lisbon")
        #expect(ForecastCity.resolved(savedCity: " ", timeZoneIdentifier: "America/Sao_Paulo") == "Sao Paulo")
        #expect(ForecastCity.canFetch(savedCity: "", timeZoneIdentifier: "America/Sao_Paulo", hasSnapshot: false))
        #expect(ForecastCity.canFetch(savedCity: "Lisbon", timeZoneIdentifier: "UTC", hasSnapshot: false))
        #expect(!ForecastCity.canFetch(savedCity: "  ", timeZoneIdentifier: "UTC", hasSnapshot: false))
        #expect(ForecastCity.canFetch(savedCity: "", timeZoneIdentifier: "UTC", hasSnapshot: true))
    }
}
