import Testing
@testable import ZeusCore

struct NameButtonDrawTests {
    private func cards(_ plan: NameButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheNameButtonSays() {
        let both = NameButtonDraw.plan(save: "Dim", play: "Shown")
        #expect(cards(both) == ["Name", "Save: Dim", "Play: Shown"])
        #expect(NameButtonAsk.line(save: "Hidden", play: "Hidden") == "The name editor is closed, so Save name and Play 3 seconds are hidden.")
        #expect(NameButtonAsk.line(save: "Ready", play: "Hidden") == "The button says Save name, and Cancel is beside it. Play 3 seconds is hidden.")
        #expect(NameButtonAsk.line(save: "Ready", play: "Shown") == "The button says Save name, and Cancel is beside it. Play 3 seconds is on the editor.")
        #expect(NameButtonAsk.line(save: "Dim", play: "Hidden") == "The button says Save name, and it is dim. Cancel is beside it, and Play 3 seconds is hidden.")
        #expect(NameButtonAsk.line(save: "Dim", play: "Shown") == "The button says Save name, and it is dim. Cancel is beside it, and Play 3 seconds is on the editor.")
        #expect(both.boltCaption(at: 0) == "Name")
        #expect(both.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Play: Shown")
        #expect(both.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(NameButtonDraw.plan(save: "Hidden", play: "Shown")) == ["Name", "Can't"])
        #expect(NameButtonAsk.line(save: "Ready", play: "Off") == "I can't read the name button.")
    }

    @Test func theSpeakerListAndTheSceneSendStayOffThisAsk() {
        #expect(NameButtonAsk.matches("what does the name button say"))
        #expect(NameButtonAsk.matches("Hey Zeus, is save name dim?"))
        #expect(NameButtonAsk.matches("how's the name button set"))
        #expect(NameButtonAsk.matches("is play 3 seconds on the name editor"))
        #expect(NameButtonAsk.matches("is cancel beside save name"))
        #expect(!NameButtonAsk.matches("is a speaker name waiting to be confirmed"))
        #expect(!NameButtonAsk.matches("how is the scribe speaker list set"))
        #expect(!NameButtonAsk.matches("is restore small voices on the scribe page"))
        #expect(!NameButtonAsk.matches("what does the scene send button say"))
        #expect(!NameButtonAsk.matches("what does the update button say"))
    }
}
