import Foundation
import Testing
@testable import ZeusCore

struct DailyPagePickupTests {
    @Test func theWeatherPageSpeaksTheLoadedForecastInTheUnitsItShows() {
        #expect(DailyPagePickup.degrees(celsius: 21.4, useCelsius: true) == 21)
        #expect(DailyPagePickup.degrees(celsius: 21.4, useCelsius: false) == 71)
        #expect(DailyPagePickup.degrees(celsius: .nan, useCelsius: true) == nil)
        #expect(DailyPagePickup.degrees(celsius: .infinity, useCelsius: false) == nil)
        #expect(DailyPagePickup.weather(degrees: 21, phrase: "Rain", place: "Lisbon", ready: true) == "Rain in Lisbon, 21 degrees.")
        #expect(DailyPagePickup.weather(degrees: 70, phrase: "Rain", place: " ", ready: true) == "Rain, 70 degrees.")
        #expect(DailyPagePickup.weather(degrees: 21, phrase: " ", place: "Lisbon", ready: true) == WeatherAsk.notReady)
        #expect(DailyPagePickup.weather(degrees: 21, phrase: "Rain", place: "Lisbon", ready: false) == WeatherAsk.notReady)
        #expect(DailyPagePickup.briefWeather(celsius: 21.4, high: 25.2, useCelsius: true) == "It's 21 degrees, high of 25.")
        #expect(DailyPagePickup.briefWeather(celsius: 21.4, high: 25.2, useCelsius: false) == "It's 71 degrees, high of 77.")
        #expect(DailyPagePickup.briefWeather(celsius: .nan, high: 25, useCelsius: true) == nil)
    }

    @Test func theAgendaPickupKeepsALiveTitledEventAndRefusesABlankOrFinishedOne() {
        let now = Date(timeIntervalSinceReferenceDate: 800)
        #expect(DailyPagePickup.isUpcoming(title: "Lunch", end: now.addingTimeInterval(60), now: now))
        #expect(!DailyPagePickup.isUpcoming(title: "Lunch", end: now, now: now))
        #expect(!DailyPagePickup.isUpcoming(title: "   ", end: now.addingTimeInterval(60), now: now))
        #expect(DailyPagePickup.agendaLine(accessDenied: false, count: 1, title: "Lunch", when: "1:00 PM", allDay: false) == "You have Lunch at 1:00 PM.")
        #expect(DailyPagePickup.agendaLine(accessDenied: false, count: 3, title: "Standup", when: "9:00 AM", allDay: false) == "You have 3 events left. Next is Standup.")
        #expect(DailyPagePickup.agendaLine(accessDenied: false, count: 1, title: "Holiday", when: "", allDay: true) == "You have Holiday, all day.")
        #expect(DailyPagePickup.agendaLine(accessDenied: false, count: 0, title: "", when: "", allDay: false) == AgendaAsk.clear)
        #expect(DailyPagePickup.agendaLine(accessDenied: true, count: 0, title: "", when: "", allDay: false) == AgendaAsk.access)
        #expect(DailyPagePickup.agendaLine(accessDenied: true, count: 1, title: "  ", when: "1:00 PM", allDay: false) == AgendaAsk.clear)
    }
}
