import Testing
@testable import ZeusCore

struct WeatherAirDrawTests {
    private func cards(_ plan: WeatherAirDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func theHumidityAndTheWind() {
        let ready = WeatherAirDraw.plan(see: "Ready", humidity: "40", wind: "12")
        #expect(cards(ready) == ["Air", "See: Ready", "Humidity: 40", "Wind: 12"])
        #expect(WeatherAirAsk.line(see: "Ready", humidity: "40", wind: "12") == "Humidity is 40 percent, and the wind is 12 kilometers an hour.")
        #expect(ready.boltCaption(at: 0) == "Air")
        #expect(ready.boltCaption(at: ExplainBeatSchedule.gap * 3 + 0.001) == "Wind: 12")
        #expect(ready.guideBolt(at: ExplainBeatSchedule.gap * 3 + 0.001) == TalkDraw.Point(x: 920, y: 320))
        #expect(WeatherAirAsk.line(see: "Missing", humidity: "Hidden", wind: "Hidden") == "The forecast isn't ready, so the humidity and wind are hidden.")
        #expect(WeatherAirAsk.line(see: "Ready", humidity: "0", wind: "0") == "Humidity is 0 percent, and the wind is calm.")
        #expect(WeatherAirAsk.line(see: "Ready", humidity: "1", wind: "1") == "Humidity is 1 percent, and the wind is 1 kilometer an hour.")
        #expect(WeatherAirAsk.line(see: "Ready", humidity: "100", wind: "40") == "Humidity is 100 percent, and the wind is 40 kilometers an hour.")
        #expect(cards(WeatherAirDraw.plan(see: "Ready", humidity: "101", wind: "0")) == ["Air", "Can't"])
        #expect(cards(WeatherAirDraw.plan(see: "Missing", humidity: "40", wind: "Hidden")) == ["Air", "Can't"])
        #expect(WeatherAirAsk.line(see: "Ready", humidity: "40", wind: "1000") == "I can't read the humidity and wind.")
    }

    @Test func theSkyStaysOffThisAsk() {
        #expect(WeatherAirAsk.matches("what is the humidity"))
        #expect(WeatherAirAsk.matches("Hey Zeus, how strong is the wind?"))
        #expect(WeatherAirAsk.matches("how's the humidity and wind set"))
        #expect(WeatherAirAsk.matches("is the wind calm"))
        #expect(!WeatherAirAsk.matches("how is the weather"))
        #expect(!WeatherAirAsk.matches("is the forecast ready"))
        #expect(!WeatherAirAsk.matches("will it rain"))
        #expect(!WeatherAirAsk.matches("where is the forecast from"))
        #expect(!WeatherAirAsk.matches("how many events are on today"))
        #expect(!WeatherAirAsk.matches("does scribe have a storage notice"))
    }
}
