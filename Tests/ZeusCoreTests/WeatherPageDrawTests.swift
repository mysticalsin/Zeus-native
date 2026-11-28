import Testing
@testable import ZeusCore

struct WeatherPageDrawTests {
    private func cards(_ plan: WeatherPageDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func theForecastAndTheRainBanner() {
        let ready = WeatherPageDraw.plan(forecast: "Ready", banner: "Hidden")
        #expect(cards(ready) == ["Sky", "Forecast: Ready", "Banner: Hidden"])
        #expect(WeatherPageAsk.line(forecast: "Ready", banner: "Hidden") == "The forecast is ready, and the rain banner is hidden.")
        #expect(ready.boltCaption(at: 0) == "Sky")
        #expect(ready.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Banner: Hidden")
        #expect(ready.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(WeatherPageAsk.line(forecast: "Ready", banner: "Shown") == "The forecast is ready, and the rain banner is showing.")
        #expect(WeatherPageAsk.line(forecast: "Waiting", banner: "Hidden") == "The forecast is still loading, and the rain banner is hidden.")
        #expect(WeatherPageAsk.line(forecast: "Needs", banner: "Hidden") == "The forecast needs a city, and the rain banner is hidden.")
        #expect(cards(WeatherPageDraw.plan(forecast: "Waiting", banner: "Shown")) == ["Sky", "Can't"])
        #expect(WeatherPageAsk.line(forecast: "Maybe", banner: "Hidden") == "I can't read the weather page.")
    }

    @Test func theSkyAndTheCityStayOffThisAsk() {
        #expect(WeatherPageAsk.matches("is the forecast ready"))
        #expect(WeatherPageAsk.matches("Hey Zeus, is the rain banner showing?"))
        #expect(WeatherPageAsk.matches("does the weather need a city"))
        #expect(!WeatherPageAsk.matches("what is the weather"))
        #expect(!WeatherPageAsk.matches("is rain coming"))
        #expect(!WeatherPageAsk.matches("how is the forecast set"))
        #expect(!WeatherPageAsk.matches("is the chat search empty"))
    }
}
