import Testing
@testable import ZeusCore

struct CalendarAddDrawTests {
    private func cards(_ plan: CalendarAddDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheCalendarAddNoteSays() {
        let added = CalendarAddDraw.plan(field: "Empty", note: "Added")
        #expect(cards(added) == ["Add", "Line: Empty", "Note: Added"])
        #expect(CalendarAddAsk.line(field: "Empty", note: "None") == "The calendar add line is clear.")
        #expect(CalendarAddAsk.line(field: "Typed", note: "None") == "A calendar event is typed, and there is no note yet.")
        #expect(CalendarAddAsk.line(field: "Empty", note: "Guide") == "The calendar add line is empty, and the note asks for a day and a time.")
        #expect(CalendarAddAsk.line(field: "Typed", note: "Access") == "A calendar event is typed, and the note says access is off.")
        #expect(CalendarAddAsk.line(field: "Empty", note: "Added") == "The calendar add line is empty, and the note says an event was added.")
        #expect(CalendarAddAsk.line(field: "Typed", note: "Problem") == "A calendar event is typed, and the note says it could not add that.")
        #expect(added.boltCaption(at: 0) == "Add")
        #expect(added.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Note: Added")
        #expect(added.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(CalendarAddDraw.plan(field: "Blank", note: "None")) == ["Add", "Can't"])
        #expect(CalendarAddAsk.line(field: "Typed", note: "Saved") == "I can't read the calendar add line.")
    }

    @Test func theTypedWordsStayOffThisAsk() {
        #expect(CalendarAddAsk.matches("what does the calendar add note say"))
        #expect(CalendarAddAsk.matches("Hey Zeus, is the calendar add line clear?"))
        #expect(CalendarAddAsk.matches("how's the calendar add note set"))
        #expect(CalendarAddAsk.matches("did the calendar add note say it was added"))
        #expect(!CalendarAddAsk.matches("is the calendar quick add empty"))
        #expect(!CalendarAddAsk.matches("is a calendar quick add typed"))
        #expect(!CalendarAddAsk.matches("which month is the calendar showing"))
        #expect(!CalendarAddAsk.matches("is a world clock city a day ahead"))
        #expect(!CalendarAddAsk.matches("is an approval waiting"))
        #expect(!CalendarAddAsk.matches("what does the agents card say"))
    }
}
