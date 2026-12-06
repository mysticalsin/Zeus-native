import Testing
@testable import ZeusCore

struct WeatherAgendaPickupDrawTests {
    private func cards(_ plan: WeatherAgendaPickupDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func aForecastAndOneEventDrawTheTemperatureThenTheTitle() {
        let pickup = WeatherAgendaPickupAsk.compose(
            degrees: 22, phrase: "Partly cloudy", place: "Lisbon",
            agendaCount: 1, agendaTitle: "Lunch", agendaWhen: "1:00 PM", agendaAllDay: false, agendaDenied: false
        )
        let plan = WeatherAgendaPickupDraw.plan(weather: pickup.weatherCard, agenda: pickup.agendaCard)
        #expect(pickup.spoken == "Partly cloudy in Lisbon, 22 degrees. You have Lunch at 1:00 PM.")
        #expect(cards(plan) == ["Pickup", "22 degrees", "Lunch"])
        #expect(plan.boltCaption(at: 0) == "Pickup")
        #expect(plan.boltCaption(at: ExplainBeatSchedule.gap) == "22 degrees")
        #expect(plan.boltCaption(at: ExplainBeatSchedule.gap * 2) == "Lunch")
        #expect(plan.guideBolt(at: 0) == TalkDraw.Point(x: 320, y: 320))
        #expect(plan.guideBolt(at: ExplainBeatSchedule.gap) == TalkDraw.Point(x: 920, y: 180))
        #expect(plan.guideBolt(at: ExplainBeatSchedule.gap * 2) == TalkDraw.Point(x: 920, y: 250))
    }

    @Test func severalEventsAClearDayAndADeniedCalendarStayOnTheirOwnCards() {
        let several = WeatherAgendaPickupAsk.compose(
            degrees: 22, phrase: "Partly cloudy", place: " ",
            agendaCount: 3, agendaTitle: "Standup", agendaWhen: "9:00 AM", agendaAllDay: false, agendaDenied: false
        )
        #expect(several.spoken == "Partly cloudy, 22 degrees. You have 3 events left. Next is Standup.")
        #expect(cards(WeatherAgendaPickupDraw.plan(weather: several.weatherCard, agenda: several.agendaCard)) == ["Pickup", "22 degrees", "3 left"])

        let holiday = WeatherAgendaPickupAsk.compose(
            degrees: -3, phrase: "Snow", place: "",
            agendaCount: 1, agendaTitle: "Holiday", agendaWhen: "", agendaAllDay: true, agendaDenied: false
        )
        #expect(holiday.spoken == "Snow, -3 degrees. You have Holiday, all day.")
        #expect(holiday.agendaCard == "Holiday")

        let clear = WeatherAgendaPickupAsk.compose(
            degrees: nil, phrase: "Partly cloudy", place: "Lisbon",
            agendaCount: 0, agendaTitle: "", agendaWhen: "", agendaAllDay: false, agendaDenied: false
        )
        #expect(clear.spoken == "Weather isn't ready. The agenda is clear.")
        #expect(cards(WeatherAgendaPickupDraw.plan(weather: clear.weatherCard, agenda: clear.agendaCard)) == ["Pickup", "Not ready", "Clear"])

        let denied = WeatherAgendaPickupAsk.compose(
            degrees: 18, phrase: "\n", place: "Lisbon",
            agendaCount: 0, agendaTitle: "Lunch", agendaWhen: "1:00 PM", agendaAllDay: false, agendaDenied: true
        )
        #expect(denied.spoken == "Weather isn't ready. I need Calendar access to read the agenda.")
        #expect(denied.agendaCard == "Access")

        let extreme = WeatherAgendaPickupAsk.compose(
            degrees: 201, phrase: "Partly cloudy", place: "",
            agendaCount: 0, agendaTitle: "", agendaWhen: "", agendaAllDay: false, agendaDenied: false
        )
        #expect(extreme.weatherCard == "Not ready")

        let unread = WeatherAgendaPickupAsk.compose(
            degrees: 22, phrase: "Partly cloudy", place: "",
            agendaCount: 1, agendaTitle: "  ", agendaWhen: "1:00 PM", agendaAllDay: false, agendaDenied: true
        )
        #expect(unread.agendaCard == "Clear")
        #expect(cards(WeatherAgendaPickupDraw.plan(weather: " ", agenda: "Lunch")) == ["Pickup", "Can't"])
        #expect(WeatherAgendaPickupDraw.plan(weather: String(repeating: "A", count: 61), agenda: "Lunch").boltCaption(at: ExplainBeatSchedule.gap) == "Can't")
    }

    @Test func theCombinedAskLeavesTheSingleAsksAlone() {
        #expect(WeatherAgendaPickupAsk.matches("what's the weather and my agenda"))
        #expect(WeatherAgendaPickupAsk.matches("Hey Zeus, pick up the weather and the agenda please"))
        #expect(WeatherAgendaPickupAsk.matches("how's the weather and what's on my agenda"))
        #expect(WeatherAgendaPickupAsk.matches("pickup weather and agenda"))
        #expect(WeatherAgendaPickupAsk.matches("weather agenda"))
        #expect(!WeatherAgendaPickupAsk.matches("what's the weather"))
        #expect(!WeatherAgendaPickupAsk.matches("how's the weather today"))
        #expect(!WeatherAgendaPickupAsk.matches("what's on my agenda"))
        #expect(!WeatherAgendaPickupAsk.matches("how many meetings left"))
        #expect(!WeatherAgendaPickupAsk.matches("pick up the weather"))
        #expect(!WeatherAgendaPickupAsk.matches("open the weather"))
        #expect(!WeatherAgendaPickupAsk.matches("brief me"))
        #expect(!WeatherAsk.matches("what's the weather and my agenda"))
        #expect(!AgendaAsk.matches("what's the weather and my agenda"))
    }
}
