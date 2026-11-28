import Testing
@testable import ZeusCore

struct DayEventsDrawTests {
    private func cards(_ plan: DayEventsDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func howManyEventsAreOnThisDayAndHowManyAreAllDay() {
        let empty = DayEventsDraw.plan(see: "Ready", count: "0", all: "None")
        #expect(cards(empty) == ["Events", "See: Ready", "Count: 0", "All: None"])
        #expect(DayEventsAsk.line(see: "Ready", count: "0", all: "None") == "Nothing is on this day.")
        #expect(empty.boltCaption(at: 0) == "Events")
        #expect(empty.boltCaption(at: ExplainBeatSchedule.gap * 3 + 0.001) == "All: None")
        #expect(empty.guideBolt(at: ExplainBeatSchedule.gap * 3 + 0.001) == TalkDraw.Point(x: 920, y: 320))
        #expect(DayEventsAsk.line(see: "Waiting", count: "0", all: "None") == "This day's events are not loaded yet.")
        #expect(DayEventsAsk.line(see: "Off", count: "Hidden", all: "Hidden") == "Calendar access is off, so this day's events are hidden.")
        #expect(DayEventsAsk.line(see: "Ready", count: "1", all: "0") == "1 event is on this day, and it is not all day.")
        #expect(DayEventsAsk.line(see: "Ready", count: "1", all: "1") == "1 event is on this day, and it is all day.")
        #expect(DayEventsAsk.line(see: "Ready", count: "3", all: "1") == "3 events are on this day, and 1 is all day.")
        #expect(DayEventsAsk.line(see: "Ready", count: "3", all: "3") == "3 events are on this day, and all are all day.")
        #expect(DayEventsAsk.line(see: "Waiting", count: "3", all: "0") == "3 events are on this day, and none are all day.")
        #expect(cards(DayEventsDraw.plan(see: "Off", count: "2", all: "1")) == ["Events", "Can't"])
        #expect(cards(DayEventsDraw.plan(see: "Ready", count: "0", all: "1")) == ["Events", "Can't"])
        #expect(DayEventsAsk.line(see: "Ready", count: "100", all: "0") == "I can't read this day's events.")
    }

    @Test func theAgendaStaysOffThisAsk() {
        #expect(DayEventsAsk.matches("how many events are on this day"))
        #expect(DayEventsAsk.matches("Hey Zeus, are any events all day?"))
        #expect(DayEventsAsk.matches("How's this day's calendar set"))
        #expect(!DayEventsAsk.matches("how many events do i have"))
        #expect(!DayEventsAsk.matches("how many events left"))
        #expect(!DayEventsAsk.matches("is the calendar on today"))
        #expect(!DayEventsAsk.matches("which month is the calendar showing"))
        #expect(!DayEventsAsk.matches("how many meetings are saved"))
        #expect(!DayEventsAsk.matches("is keep awake running"))
    }
}
