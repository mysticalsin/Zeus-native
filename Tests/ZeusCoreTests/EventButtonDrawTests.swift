import Testing
@testable import ZeusCore

struct EventButtonDrawTests {
    private func cards(_ plan: EventButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheAddEventButtonSays() {
        let both = EventButtonDraw.plan(add: "Ready", side: "Month")
        #expect(cards(both) == ["Event", "Add: Ready", "Side: Month"])
        #expect(EventButtonAsk.line(add: "Away", side: "Away") == "The add event button is hidden.")
        #expect(EventButtonAsk.line(add: "Dim", side: "Settings") == "The add event button is dim, and the button says Open Settings.")
        #expect(EventButtonAsk.line(add: "Ready", side: "Settings") == "The button says Add, and the button says Open Settings.")
        #expect(EventButtonAsk.line(add: "Dim", side: "Month") == "The add event button is dim, and Previous month, Today, and Next month are on the page.")
        #expect(EventButtonAsk.line(add: "Ready", side: "Month") == "The button says Add, and Previous month, Today, and Next month are on the page.")
        #expect(both.boltCaption(at: 0) == "Event")
        #expect(both.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Side: Month")
        #expect(both.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(EventButtonDraw.plan(add: "Away", side: "Month")) == ["Event", "Can't"])
        #expect(EventButtonAsk.line(add: "Ready", side: "Away") == "I can't read the add event button.")
    }

    @Test func theAddNoteAndTheCameraButtonStayOffThisAsk() {
        #expect(EventButtonAsk.matches("what does the add event button say"))
        #expect(EventButtonAsk.matches("Hey Zeus, is the add event button dim?"))
        #expect(EventButtonAsk.matches("how's the add event button set"))
        #expect(EventButtonAsk.matches("does the calendar say open settings"))
        #expect(EventButtonAsk.matches("is previous month on the calendar"))
        #expect(!EventButtonAsk.matches("what does the calendar add note say"))
        #expect(!EventButtonAsk.matches("is the calendar add line clear"))
        #expect(!EventButtonAsk.matches("what does the reminders button say"))
        #expect(!EventButtonAsk.matches("what does the camera allow button say"))
        #expect(!EventButtonAsk.matches("what does the calendar close button say"))
    }
}
