import Testing
@testable import ZeusCore

struct SummaryCardDrawTests {
    private func cards(_ plan: SummaryCardDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheWeatherCardSays() {
        let clear = SummaryCardDraw.plan(see: "Ready", sky: "Clear", degrees: "24")
        #expect(cards(clear) == ["Summary", "See: Ready", "Sky: Clear", "Degrees: 24"])
        #expect(SummaryCardAsk.line(see: "Off", sky: "Hidden", degrees: "Hidden") == "The weather card is not on Home.")
        #expect(SummaryCardAsk.line(see: "Missing", sky: "Hidden", degrees: "Hidden") == "The forecast isn't ready, so the weather card is hidden.")
        #expect(SummaryCardAsk.line(see: "Ready", sky: "Clear", degrees: "24") == "The weather card is clear, at 24 degrees.")
        #expect(SummaryCardAsk.line(see: "Ready", sky: "Night", degrees: "10") == "The weather card is a clear night, at 10 degrees.")
        #expect(SummaryCardAsk.line(see: "Ready", sky: "Partly", degrees: "1") == "The weather card is partly cloudy, at 1 degree.")
        #expect(SummaryCardAsk.line(see: "Ready", sky: "Snow", degrees: "-3") == "The weather card is snow, at minus 3 degrees.")
        #expect(SummaryCardAsk.line(see: "Ready", sky: "Storm", degrees: "-1") == "The weather card is a storm, at minus 1 degree.")
        #expect(clear.boltCaption(at: 0) == "Summary")
        #expect(clear.boltCaption(at: ExplainBeatSchedule.gap * 3 + 0.001) == "Degrees: 24")
        #expect(clear.guideBolt(at: ExplainBeatSchedule.gap * 3 + 0.001) == TalkDraw.Point(x: 920, y: 320))
        #expect(cards(SummaryCardDraw.plan(see: "Off", sky: "Clear", degrees: "24")) == ["Summary", "Can't"])
        #expect(cards(SummaryCardDraw.plan(see: "Ready", sky: "Hidden", degrees: "24")) == ["Summary", "Can't"])
        #expect(SummaryCardAsk.line(see: "Ready", sky: "Clear", degrees: "141") == "I can't read the weather card.")
    }

    @Test func theForecastPageStaysOffThisAsk() {
        #expect(SummaryCardAsk.matches("what does the weather card say"))
        #expect(SummaryCardAsk.matches("Hey Zeus, is the weather card on home?"))
        #expect(SummaryCardAsk.matches("how's the weather card set"))
        #expect(SummaryCardAsk.matches("how warm is the home weather card"))
        #expect(!SummaryCardAsk.matches("how is the weather"))
        #expect(!SummaryCardAsk.matches("is the forecast ready"))
        #expect(!SummaryCardAsk.matches("what is the humidity"))
        #expect(!SummaryCardAsk.matches("is the wind card on home"))
        #expect(!SummaryCardAsk.matches("what is the weather style"))
        #expect(!SummaryCardAsk.matches("what does the focus card say"))
    }
}
