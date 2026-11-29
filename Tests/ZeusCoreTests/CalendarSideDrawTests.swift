import Testing
@testable import ZeusCore

struct CalendarSideDrawTests {
    private func cards(_ plan: CalendarSideDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheCalendarSideIsShowing() {
        let event = CalendarSideDraw.plan(pane: "Event", body: "Timed", tail: "Join")
        #expect(cards(event) == ["Side", "Pane: Event", "Body: Timed", "Tail: Join"])
        #expect(CalendarSideAsk.line(pane: "Event", body: "Timed", tail: "Join") == "An event is open. It has a time, and it can be joined.")
        #expect(event.boltCaption(at: 0) == "Side")
        #expect(event.boltCaption(at: ExplainBeatSchedule.gap * 3 + 0.001) == "Tail: Join")
        #expect(event.guideBolt(at: ExplainBeatSchedule.gap * 3 + 0.001) == TalkDraw.Point(x: 920, y: 320))
        #expect(CalendarSideAsk.line(pane: "Event", body: "All", tail: "Join") == "An event is open. It is all day, and it can be joined.")
        #expect(CalendarSideAsk.line(pane: "Event", body: "All", tail: "Plain") == "An event is open. It is all day, and it cannot be joined.")
        #expect(CalendarSideAsk.line(pane: "Event", body: "Timed", tail: "Plain") == "An event is open. It has a time, and it cannot be joined.")
        #expect(CalendarSideAsk.line(pane: "List", body: "Off", tail: "Hidden") == "No event is open. Reminders access is off, so the side list is hidden.")
        #expect(CalendarSideAsk.line(pane: "List", body: "Clear", tail: "None") == "No event is open, and the side list is clear.")
        #expect(CalendarSideAsk.line(pane: "List", body: "Full", tail: "1") == "No event is open. 1 reminder is in the side list.")
        #expect(CalendarSideAsk.line(pane: "List", body: "Full", tail: "4") == "No event is open. 4 reminders are in the side list.")
        #expect(CalendarSideAsk.line(pane: "List", body: "Part", tail: "6") == "No event is open. The side list shows 6 reminders, and more are waiting.")
        #expect(cards(CalendarSideDraw.plan(pane: "Event", body: "Off", tail: "Hidden")) == ["Side", "Can't"])
        #expect(cards(CalendarSideDraw.plan(pane: "List", body: "Full", tail: "0")) == ["Side", "Can't"])
        #expect(cards(CalendarSideDraw.plan(pane: "List", body: "Part", tail: "5")) == ["Side", "Can't"])
        #expect(CalendarSideAsk.line(pane: "List", body: "Full", tail: "7") == "I can't read the calendar side.")
    }

    @Test func thePickedDayStaysOffThisAsk() {
        #expect(CalendarSideAsk.matches("is the open event all day"))
        #expect(CalendarSideAsk.matches("Hey Zeus, can the open event be joined?"))
        #expect(CalendarSideAsk.matches("how's the calendar side set"))
        #expect(CalendarSideAsk.matches("is the calendar side list clear"))
        #expect(!CalendarSideAsk.matches("is the event panel open"))
        #expect(!CalendarSideAsk.matches("which day is the calendar showing"))
        #expect(!CalendarSideAsk.matches("how many events are on this day"))
        #expect(!CalendarSideAsk.matches("how many reminders are showing"))
        #expect(!CalendarSideAsk.matches("how many clipboard text items"))
        #expect(!CalendarSideAsk.matches("how many brain tasks are showing"))
    }
}
