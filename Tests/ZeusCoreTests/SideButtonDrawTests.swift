import Testing
@testable import ZeusCore

struct SideButtonDrawTests {
    private func cards(_ plan: SideButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheCalendarCloseButtonSays() {
        let both = SideButtonDraw.plan(close: "Shown", extra: "Join")
        #expect(cards(both) == ["Side", "Close: Shown", "Extra: Join"])
        #expect(SideButtonAsk.line(close: "Hidden", extra: "Hidden") == "Close is hidden, and Allow Reminders is hidden.")
        #expect(SideButtonAsk.line(close: "Hidden", extra: "Allow") == "Close is hidden, and the button says Allow Reminders.")
        #expect(SideButtonAsk.line(close: "Shown", extra: "Hidden") == "The button says Close, and Join is hidden.")
        #expect(SideButtonAsk.line(close: "Shown", extra: "Join") == "The button says Close, and Join is beside it.")
        #expect(both.boltCaption(at: 0) == "Side")
        #expect(both.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Extra: Join")
        #expect(both.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(SideButtonDraw.plan(close: "Shown", extra: "Allow")) == ["Side", "Can't"])
        #expect(cards(SideButtonDraw.plan(close: "Hidden", extra: "Join")) == ["Side", "Can't"])
        #expect(SideButtonAsk.line(close: "Shown", extra: "Off") == "I can't read the calendar close button.")
    }

    @Test func theSideListAndTheMeetingCardStayOffThisAsk() {
        #expect(SideButtonAsk.matches("what does the calendar close button say"))
        #expect(SideButtonAsk.matches("Hey Zeus, is close on the calendar side?"))
        #expect(SideButtonAsk.matches("how's the calendar close button set"))
        #expect(SideButtonAsk.matches("does the calendar side say allow reminders"))
        #expect(SideButtonAsk.matches("is join beside close"))
        #expect(!SideButtonAsk.matches("how is the calendar side set"))
        #expect(!SideButtonAsk.matches("can the open event be joined"))
        #expect(!SideButtonAsk.matches("does an event this day say join"))
        #expect(!SideButtonAsk.matches("what does the reminders button say"))
        #expect(!SideButtonAsk.matches("what does the meeting card button say"))
        #expect(!SideButtonAsk.matches("what does the add mode button say"))
    }
}
