import Testing
@testable import ZeusCore

struct WeekStripDrawTests {
    private func cards(_ plan: WeekStripDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func howManyDaysThisWeekAreBusyAndWhetherTodayIsOne() {
        let some = WeekStripDraw.plan(see: "Ready", busy: "3", today: "On")
        #expect(cards(some) == ["Strip", "See: Ready", "Busy: 3", "Today: On"])
        #expect(WeekStripAsk.line(see: "Ready", busy: "3", today: "On") == "3 days this week are busy, and today is one of them.")
        #expect(some.boltCaption(at: 0) == "Strip")
        #expect(some.boltCaption(at: ExplainBeatSchedule.gap * 3 + 0.001) == "Today: On")
        #expect(some.guideBolt(at: ExplainBeatSchedule.gap * 3 + 0.001) == TalkDraw.Point(x: 920, y: 320))
        #expect(WeekStripAsk.line(see: "Off", busy: "Hidden", today: "Hidden") == "The week strip is not on Home.")
        #expect(WeekStripAsk.line(see: "Ready", busy: "0", today: "Off") == "This week has no busy days, and today is clear.")
        #expect(WeekStripAsk.line(see: "Ready", busy: "1", today: "On") == "1 day this week is busy, and today is that day.")
        #expect(WeekStripAsk.line(see: "Ready", busy: "1", today: "Off") == "1 day this week is busy, and today is clear.")
        #expect(WeekStripAsk.line(see: "Ready", busy: "6", today: "Off") == "6 days this week are busy, and today is clear.")
        #expect(WeekStripAsk.line(see: "Ready", busy: "7", today: "On") == "Every day this week is busy.")
        #expect(cards(WeekStripDraw.plan(see: "Ready", busy: "0", today: "On")) == ["Strip", "Can't"])
        #expect(cards(WeekStripDraw.plan(see: "Ready", busy: "7", today: "Off")) == ["Strip", "Can't"])
        #expect(WeekStripAsk.line(see: "Ready", busy: "8", today: "On") == "I can't read the week strip.")
    }

    @Test func theWeekNumberStaysOffThisAsk() {
        #expect(WeekStripAsk.matches("how many days this week are busy"))
        #expect(WeekStripAsk.matches("Hey Zeus, is today a busy day?"))
        #expect(WeekStripAsk.matches("how's the week strip set"))
        #expect(WeekStripAsk.matches("is the week strip on home"))
        #expect(!WeekStripAsk.matches("this week"))
        #expect(!WeekStripAsk.matches("how busy is this week"))
        #expect(!WeekStripAsk.matches("how many events are coming up"))
        #expect(!WeekStripAsk.matches("what does the focus ring say"))
        #expect(!WeekStripAsk.matches("how many forecast hours"))
        #expect(!WeekStripAsk.matches("which day is the calendar showing"))
    }
}
