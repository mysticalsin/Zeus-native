import Testing
@testable import ZeusCore

struct MonthCardDrawTests {
    private func cards(_ plan: MonthCardDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func howManyDaysOnTheMonthCardAreBusy() {
        let some = MonthCardDraw.plan(see: "Ready", busy: "4", today: "On")
        #expect(cards(some) == ["Month", "See: Ready", "Busy: 4", "Today: On"])
        #expect(MonthCardAsk.line(see: "Ready", busy: "4", today: "On") == "4 days on the month card are busy, and today is one of them.")
        #expect(some.boltCaption(at: 0) == "Month")
        #expect(some.boltCaption(at: ExplainBeatSchedule.gap * 3 + 0.001) == "Today: On")
        #expect(some.guideBolt(at: ExplainBeatSchedule.gap * 3 + 0.001) == TalkDraw.Point(x: 920, y: 320))
        #expect(MonthCardAsk.line(see: "Off", busy: "Hidden", today: "Hidden") == "The month card is not on Home.")
        #expect(MonthCardAsk.line(see: "Ready", busy: "0", today: "Off") == "The month card has no busy days, and today is clear.")
        #expect(MonthCardAsk.line(see: "Ready", busy: "1", today: "On") == "1 day on the month card is busy, and today is that day.")
        #expect(MonthCardAsk.line(see: "Ready", busy: "1", today: "Off") == "1 day on the month card is busy, and today is clear.")
        #expect(cards(MonthCardDraw.plan(see: "Ready", busy: "0", today: "On")) == ["Month", "Can't"])
        #expect(cards(MonthCardDraw.plan(see: "Off", busy: "1", today: "Off")) == ["Month", "Can't"])
        #expect(MonthCardAsk.line(see: "Ready", busy: "43", today: "On") == "I can't read the month card.")
    }

    @Test func theWeekStripStaysOffThisAsk() {
        #expect(MonthCardAsk.matches("how many days on the month card are busy"))
        #expect(MonthCardAsk.matches("Hey Zeus, is today busy on the month card?"))
        #expect(MonthCardAsk.matches("how's the month card set"))
        #expect(MonthCardAsk.matches("is the month card on home"))
        #expect(!MonthCardAsk.matches("how many days this week are busy"))
        #expect(!MonthCardAsk.matches("is today a busy day"))
        #expect(!MonthCardAsk.matches("which month is the calendar showing"))
        #expect(!MonthCardAsk.matches("how many events are coming up"))
        #expect(!MonthCardAsk.matches("is a meeting waiting on scribe"))
        #expect(!MonthCardAsk.matches("how many forecast days"))
    }
}
