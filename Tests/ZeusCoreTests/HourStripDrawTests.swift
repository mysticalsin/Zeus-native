import Testing
@testable import ZeusCore

struct HourStripDrawTests {
    private func cards(_ plan: HourStripDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whetherTheHourStripFitsTheForecast() {
        let some = HourStripDraw.plan(see: "Ready", count: "12", strip: "Some")
        #expect(cards(some) == ["Hours", "See: Ready", "Count: 12", "Strip: Some"])
        #expect(HourStripAsk.line(see: "Ready", count: "12", strip: "Some") == "The forecast has 12 hours, and the strip has the first 8.")
        #expect(some.boltCaption(at: 0) == "Hours")
        #expect(some.boltCaption(at: ExplainBeatSchedule.gap * 3 + 0.001) == "Strip: Some")
        #expect(some.guideBolt(at: ExplainBeatSchedule.gap * 3 + 0.001) == TalkDraw.Point(x: 920, y: 320))
        #expect(HourStripAsk.line(see: "Missing", count: "Hidden", strip: "Hidden") == "The forecast isn't ready, so the hour strip is hidden.")
        #expect(HourStripAsk.line(see: "Empty", count: "0", strip: "None") == "The forecast has no hours.")
        #expect(HourStripAsk.line(see: "Ready", count: "1", strip: "All") == "The forecast has 1 hour, and the strip has it.")
        #expect(HourStripAsk.line(see: "Ready", count: "3", strip: "All") == "The forecast has 3 hours, and the strip has all of them.")
        #expect(HourStripAsk.line(see: "Ready", count: "8", strip: "All") == "The forecast has 8 hours, and the strip has all of them.")
        #expect(cards(HourStripDraw.plan(see: "Ready", count: "8", strip: "Some")) == ["Hours", "Can't"])
        #expect(cards(HourStripDraw.plan(see: "Ready", count: "12", strip: "All")) == ["Hours", "Can't"])
        #expect(cards(HourStripDraw.plan(see: "Missing", count: "3", strip: "All")) == ["Hours", "Can't"])
        #expect(HourStripAsk.line(see: "Ready", count: "100", strip: "Some") == "I can't read the hour strip.")
    }

    @Test func theSkyStaysOffThisAsk() {
        #expect(HourStripAsk.matches("how many forecast hours"))
        #expect(HourStripAsk.matches("Hey Zeus, does the hour strip fit?"))
        #expect(HourStripAsk.matches("how's the hour strip set"))
        #expect(HourStripAsk.matches("is the hour strip cut off"))
        #expect(!HourStripAsk.matches("how is the weather"))
        #expect(!HourStripAsk.matches("is the forecast ready"))
        #expect(!HourStripAsk.matches("what is the humidity"))
        #expect(!HourStripAsk.matches("will it rain"))
        #expect(!HourStripAsk.matches("how many events are coming up"))
        #expect(!HourStripAsk.matches("where is the forecast from"))
    }
}
