import Testing
@testable import ZeusCore

struct TodayListDrawTests {
    private func cards(_ plan: TodayListDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatIsOnToday() {
        let ready = TodayListDraw.plan(see: "Ready", events: "3", due: "2", notes: "1")
        #expect(cards(ready) == ["Today", "See: Ready", "Events: 3", "Due: 2", "Notes: 1"])
        #expect(TodayListAsk.line(see: "Ready", events: "3", due: "2", notes: "1") == "3 events are on today, 2 things are due, and 1 note is showing.")
        #expect(ready.boltCaption(at: 0) == "Today")
        #expect(ready.boltCaption(at: ExplainBeatSchedule.gap * 4 + 0.001) == "Notes: 1")
        #expect(ready.guideBolt(at: ExplainBeatSchedule.gap * 4 + 0.001) == TalkDraw.Point(x: 920, y: 390))
        #expect(TodayListAsk.line(see: "Reading", events: "Hidden", due: "Hidden", notes: "Hidden") == "Today is still being read.")
        #expect(TodayListAsk.line(see: "Off", events: "Hidden", due: "Hidden", notes: "Hidden") == "Calendar is off, and nothing is due today.")
        #expect(TodayListAsk.line(see: "Clear", events: "Hidden", due: "Hidden", notes: "Hidden") == "Today is clear.")
        #expect(TodayListAsk.line(see: "Ready", events: "1", due: "0", notes: "0") == "1 event is on today, nothing is due, and no notes are showing.")
        #expect(TodayListAsk.line(see: "Ready", events: "0", due: "1", notes: "0") == "No events are on today, 1 thing is due, and no notes are showing.")
        #expect(TodayListAsk.line(see: "Ready", events: "0", due: "0", notes: "1") == "No events are on today, nothing is due, and 1 note is showing.")
        #expect(TodayListAsk.line(see: "Ready", events: "0", due: "0", notes: "2") == "No events are on today, nothing is due, and 2 notes are showing.")
        #expect(cards(TodayListDraw.plan(see: "Ready", events: "0", due: "0", notes: "0")) == ["Today", "Can't"])
        #expect(cards(TodayListDraw.plan(see: "Clear", events: "1", due: "Hidden", notes: "Hidden")) == ["Today", "Can't"])
        #expect(TodayListAsk.line(see: "Ready", events: "100", due: "0", notes: "0") == "I can't read today.")
    }

    @Test func theDailyBriefStaysOffThisAsk() {
        #expect(TodayListAsk.matches("how many events are on today"))
        #expect(TodayListAsk.matches("Hey Zeus, how many things are due today?"))
        #expect(TodayListAsk.matches("how's the today list set"))
        #expect(TodayListAsk.matches("are there notes on today"))
        #expect(!TodayListAsk.matches("how many events are on this day"))
        #expect(!TodayListAsk.matches("how many to-dos"))
        #expect(!TodayListAsk.matches("how many brain tasks are showing"))
        #expect(!TodayListAsk.matches("does scribe have a storage notice"))
        #expect(!TodayListAsk.matches("is the open event all day"))
        #expect(!TodayListAsk.matches("what do I have today"))
    }
}
