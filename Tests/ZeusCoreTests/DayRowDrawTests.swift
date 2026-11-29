import Testing
@testable import ZeusCore

struct DayRowDrawTests {
    private func cards(_ plan: DayRowDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whetherTheDayRowFitsTheForecast() {
        let some = DayRowDraw.plan(see: "Ready", count: "6", row: "Some")
        #expect(cards(some) == ["Days", "See: Ready", "Count: 6", "Row: Some"])
        #expect(DayRowAsk.line(see: "Ready", count: "6", row: "Some") == "The forecast has 6 days, and the row has the first 4.")
        #expect(some.boltCaption(at: 0) == "Days")
        #expect(some.boltCaption(at: ExplainBeatSchedule.gap * 3 + 0.001) == "Row: Some")
        #expect(some.guideBolt(at: ExplainBeatSchedule.gap * 3 + 0.001) == TalkDraw.Point(x: 920, y: 320))
        #expect(DayRowAsk.line(see: "Off", count: "Hidden", row: "Hidden") == "The day row is not on Home.")
        #expect(DayRowAsk.line(see: "Missing", count: "Hidden", row: "Hidden") == "The forecast isn't ready, so the day row is hidden.")
        #expect(DayRowAsk.line(see: "Empty", count: "0", row: "None") == "The day row is up, and the forecast has no days yet.")
        #expect(DayRowAsk.line(see: "Ready", count: "1", row: "All") == "The forecast has 1 day, and the row has it.")
        #expect(DayRowAsk.line(see: "Ready", count: "4", row: "All") == "The forecast has 4 days, and the row has all of them.")
        #expect(cards(DayRowDraw.plan(see: "Ready", count: "4", row: "Some")) == ["Days", "Can't"])
        #expect(cards(DayRowDraw.plan(see: "Ready", count: "6", row: "All")) == ["Days", "Can't"])
        #expect(cards(DayRowDraw.plan(see: "Empty", count: "1", row: "All")) == ["Days", "Can't"])
        #expect(DayRowAsk.line(see: "Ready", count: "100", row: "Some") == "I can't read the day row.")
    }

    @Test func theHourStripStaysOffThisAsk() {
        #expect(DayRowAsk.matches("how many forecast days"))
        #expect(DayRowAsk.matches("Hey Zeus, does the day row fit?"))
        #expect(DayRowAsk.matches("how's the day row set"))
        #expect(DayRowAsk.matches("is the days card on home"))
        #expect(!DayRowAsk.matches("how many forecast hours"))
        #expect(!DayRowAsk.matches("is the hour strip cut off"))
        #expect(!DayRowAsk.matches("how is the weather"))
        #expect(!DayRowAsk.matches("what is the weather style"))
        #expect(!DayRowAsk.matches("what does the play button say"))
        #expect(!DayRowAsk.matches("is today a busy day"))
    }
}
