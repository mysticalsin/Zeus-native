import Testing
@testable import ZeusCore

struct CalendarGridDrawTests {
    private func cards(_ plan: CalendarGridDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func theMonthAndTheQuickAdd() {
        let usual = CalendarGridDraw.plan(month: "This", draft: "Empty")
        #expect(cards(usual) == ["Grid", "Month: This", "Add: Empty"])
        #expect(CalendarGridAsk.line(month: "This", draft: "Empty") == "The calendar grid is on this month, and the quick add is empty.")
        #expect(usual.boltCaption(at: 0) == "Grid")
        #expect(usual.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Add: Empty")
        #expect(usual.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(CalendarGridAsk.line(month: "Other", draft: "Empty") == "The calendar grid is on another month, and the quick add is empty.")
        #expect(CalendarGridAsk.line(month: "This", draft: "Typed") == "The calendar grid is on this month, and a quick add is typed.")
        #expect(CalendarGridAsk.line(month: "Other", draft: "Typed") == "The calendar grid is on another month, and a quick add is typed.")
        #expect(cards(CalendarGridDraw.plan(month: "Next", draft: "Empty")) == ["Grid", "Can't"])
        #expect(CalendarGridAsk.line(month: "This", draft: "Maybe") == "I can't read the calendar grid.")
    }

    @Test func thePickedDayStaysOffThisAsk() {
        #expect(CalendarGridAsk.matches("which month is the calendar showing"))
        #expect(CalendarGridAsk.matches("Hey Zeus, is the calendar quick add empty?"))
        #expect(CalendarGridAsk.matches("is the calendar grid on this month"))
        #expect(!CalendarGridAsk.matches("is the calendar on today"))
        #expect(!CalendarGridAsk.matches("which day is the calendar showing"))
        #expect(!CalendarGridAsk.matches("which recordly screen is open"))
        #expect(!CalendarGridAsk.matches("is the clipboard search empty"))
    }
}
