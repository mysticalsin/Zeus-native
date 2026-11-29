import Testing
@testable import ZeusCore

struct SealButtonDrawTests {
    private func cards(_ plan: SealButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheValidateButtonSays() {
        let open = SealButtonDraw.plan(see: "Ready", drop: "Shown")
        #expect(cards(open) == ["Seal", "See: Ready", "Drop: Shown"])
        #expect(SealButtonAsk.line(see: "Away", drop: "Away") == "The validate button is hidden.")
        #expect(SealButtonAsk.line(see: "Quiet", drop: "Quiet") == "The voice provider row is hidden, so Validate and Remove are hidden.")
        #expect(SealButtonAsk.line(see: "Dim", drop: "Hidden") == "Validate is dim, and Remove is hidden.")
        #expect(SealButtonAsk.line(see: "Dim", drop: "Shown") == "Validate is dim, and the button says Remove.")
        #expect(SealButtonAsk.line(see: "Ready", drop: "Hidden") == "The button says Validate, and Remove is hidden.")
        #expect(SealButtonAsk.line(see: "Ready", drop: "Shown") == "The buttons say Validate and Remove.")
        #expect(open.boltCaption(at: 0) == "Seal")
        #expect(open.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Drop: Shown")
        #expect(open.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(SealButtonDraw.plan(see: "Away", drop: "Shown")) == ["Seal", "Can't"])
        #expect(SealButtonAsk.line(see: "Ready", drop: "Away") == "I can't read the validate button.")
        #expect(SealButtonAsk.line(see: "Quiet", drop: "Shown") == "I can't read the validate button.")
    }

    @Test func theTestVoiceAndRestartStayOffThisAsk() {
        #expect(SealButtonAsk.matches("what does the validate button say"))
        #expect(SealButtonAsk.matches("Hey Zeus, does the validate button say validate?"))
        #expect(SealButtonAsk.matches("how's the validate button set"))
        #expect(SealButtonAsk.matches("is remove on the voice provider row"))
        #expect(SealButtonAsk.matches("is the validate button hidden"))
        #expect(!SealButtonAsk.matches("what does the test voice button say"))
        #expect(!SealButtonAsk.matches("what does the elevenlabs key button say"))
        #expect(!SealButtonAsk.matches("does the elevenlabs key button say remove"))
        #expect(!SealButtonAsk.matches("what does the openai key button say"))
        #expect(!SealButtonAsk.matches("what does the restart button say"))
        #expect(!SealButtonAsk.matches("what does the keyword reset button say"))
    }
}
