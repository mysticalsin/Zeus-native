import Testing
@testable import ZeusCore

struct CalendarJoinDrawTests {
    private func cards(_ plan: CalendarJoinDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whetherAnEventThisDaySaysJoin() {
        let some = CalendarJoinDraw.plan(row: "Some", mark: "Plain")
        #expect(cards(some) == ["Join", "Row: Some", "Mark: Plain"])
        #expect(CalendarJoinAsk.line(row: "Empty", mark: "Hidden") == "No event is on this day, so Join is hidden.")
        #expect(CalendarJoinAsk.line(row: "None", mark: "Plain") == "No event on this day says Join, and the selected one is plain.")
        #expect(CalendarJoinAsk.line(row: "Some", mark: "Join") == "Join is on some events this day, and the selected one says Join.")
        #expect(CalendarJoinAsk.line(row: "All", mark: "Hidden") == "Every event this day says Join, and no row is selected.")
        #expect(some.boltCaption(at: 0) == "Join")
        #expect(some.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Mark: Plain")
        #expect(some.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(CalendarJoinDraw.plan(row: "All", mark: "Plain")) == ["Join", "Can't"])
        #expect(CalendarJoinAsk.line(row: "Some", mark: "Gone") == "I can't read Join on this day.")
    }

    @Test func theOpenEventAndTheDayCountStayOffThisAsk() {
        #expect(CalendarJoinAsk.matches("does an event this day say join"))
        #expect(CalendarJoinAsk.matches("Hey Zeus, is join on every event this day?"))
        #expect(CalendarJoinAsk.matches("how's the calendar day join set"))
        #expect(CalendarJoinAsk.matches("is the selected event saying join"))
        #expect(!CalendarJoinAsk.matches("can the open event be joined"))
        #expect(!CalendarJoinAsk.matches("how many events are on this day"))
        #expect(!CalendarJoinAsk.matches("is a calendar event open"))
        #expect(!CalendarJoinAsk.matches("is the calendar on today"))
        #expect(!CalendarJoinAsk.matches("is the calendar side list clear"))
        #expect(!CalendarJoinAsk.matches("what does the to-do row button say"))
    }
}
