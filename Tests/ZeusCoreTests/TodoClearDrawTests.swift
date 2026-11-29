import Testing
@testable import ZeusCore

struct TodoClearDrawTests {
    private func cards(_ plan: TodoClearDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheDoneToDoButtonSays() {
        let hide = TodoClearDraw.plan(have: "Some", word: "Hide", clear: "Shown")
        #expect(cards(hide) == ["Clear", "Have: Some", "Word: Hide", "Clear: Shown"])
        #expect(TodoClearAsk.line(have: "None", word: "Hidden", clear: "Hidden") == "No to-do is done, so Show done and Clear done are hidden.")
        #expect(TodoClearAsk.line(have: "Some", word: "Show", clear: "Shown") == "The button says Show done, and Clear done is on the page.")
        #expect(TodoClearAsk.line(have: "Some", word: "Hide", clear: "Shown") == "The button says Hide done, and Clear done is on the page.")
        #expect(hide.boltCaption(at: 0) == "Clear")
        #expect(hide.boltCaption(at: ExplainBeatSchedule.gap * 3 + 0.001) == "Clear: Shown")
        #expect(hide.guideBolt(at: ExplainBeatSchedule.gap * 3 + 0.001) == TalkDraw.Point(x: 920, y: 320))
        #expect(cards(TodoClearDraw.plan(have: "None", word: "Show", clear: "Hidden")) == ["Clear", "Can't"])
        #expect(cards(TodoClearDraw.plan(have: "Some", word: "Hidden", clear: "Shown")) == ["Clear", "Can't"])
        #expect(TodoClearAsk.line(have: "Some", word: "Show", clear: "Hidden") == "I can't read the done to-do buttons.")
    }

    @Test func theDoneListAndTheMicStayOffThisAsk() {
        #expect(TodoClearAsk.matches("what does the done to-do button say"))
        #expect(TodoClearAsk.matches("Hey Zeus, is clear done on the to-do page?"))
        #expect(TodoClearAsk.matches("how's the done to-do button set"))
        #expect(TodoClearAsk.matches("does the to-do button say hide done"))
        #expect(!TodoClearAsk.matches("are done to-dos shown"))
        #expect(!TodoClearAsk.matches("is voice add on"))
        #expect(!TodoClearAsk.matches("how many to-dos"))
        #expect(!TodoClearAsk.matches("is the to-do microphone on"))
        #expect(!TodoClearAsk.matches("what does the clipboard pin say"))
        #expect(!TodoClearAsk.matches("is airdrop on the shelf"))
    }
}
