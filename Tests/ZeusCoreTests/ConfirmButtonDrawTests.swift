import Testing
@testable import ZeusCore

struct ConfirmButtonDrawTests {
    private func cards(_ plan: ConfirmButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheConfirmButtonSays() {
        let both = ConfirmButtonDraw.plan(confirm: "Shown", accept: "Shown")
        #expect(cards(both) == ["Confirm", "Confirm: Shown", "Accept: Shown"])
        #expect(ConfirmButtonAsk.line(confirm: "Hidden", accept: "Hidden") == "Confirm is hidden, and Accept is hidden.")
        #expect(ConfirmButtonAsk.line(confirm: "Shown", accept: "Hidden") == "The button says Confirm, and Not them is beside it. Accept is hidden.")
        #expect(ConfirmButtonAsk.line(confirm: "Hidden", accept: "Shown") == "Confirm is hidden, and a speaker row says Accept.")
        #expect(ConfirmButtonAsk.line(confirm: "Shown", accept: "Shown") == "The button says Confirm, and Not them is beside it. A speaker row says Accept.")
        #expect(both.boltCaption(at: 0) == "Confirm")
        #expect(both.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Accept: Shown")
        #expect(both.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(ConfirmButtonDraw.plan(confirm: "Open", accept: "Shown")) == ["Confirm", "Can't"])
        #expect(ConfirmButtonAsk.line(confirm: "Shown", accept: "Off") == "I can't read the confirm button.")
    }

    @Test func theNameEditorAndTheCalendarCloseStayOffThisAsk() {
        #expect(ConfirmButtonAsk.matches("what does the confirm button say"))
        #expect(ConfirmButtonAsk.matches("Hey Zeus, is not them on a speaker?"))
        #expect(ConfirmButtonAsk.matches("how's the confirm button set"))
        #expect(ConfirmButtonAsk.matches("is accept on a speaker row"))
        #expect(ConfirmButtonAsk.matches("is confirm hidden on the speaker list"))
        #expect(!ConfirmButtonAsk.matches("what does the name button say"))
        #expect(!ConfirmButtonAsk.matches("is a speaker name waiting to be confirmed"))
        #expect(!ConfirmButtonAsk.matches("how is the scribe speaker list set"))
        #expect(!ConfirmButtonAsk.matches("what does the calendar close button say"))
        #expect(!ConfirmButtonAsk.matches("what does the meeting card button say"))
    }
}
