import Testing
@testable import ZeusCore

struct LabsButtonDrawTests {
    private func cards(_ plan: LabsButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheElevenLabsKeyButtonSays() {
        let ready = LabsButtonDraw.plan(save: "Ready", side: "Remove")
        #expect(cards(ready) == ["Labs", "Save: Ready", "Side: Remove"])
        #expect(LabsButtonAsk.line(save: "Dim", side: "Get") == "The ElevenLabs button says Save key, and it is dim. The other says Get a key.")
        #expect(LabsButtonAsk.line(save: "Ready", side: "Get") == "The ElevenLabs button says Save key. The other says Get a key.")
        #expect(LabsButtonAsk.line(save: "Dim", side: "Remove") == "The ElevenLabs button says Save key, and it is dim. The other says Remove.")
        #expect(ready.boltCaption(at: 0) == "Labs")
        #expect(ready.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Side: Remove")
        #expect(ready.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(LabsButtonDraw.plan(save: "Gone", side: "Get")) == ["Labs", "Can't"])
        #expect(LabsButtonAsk.line(save: "Ready", side: "Clear") == "I can't read the ElevenLabs key buttons.")
    }

    @Test func theSavedKeyAndThePolyglotSettingsStayOffThisAsk() {
        #expect(LabsButtonAsk.matches("what does the elevenlabs key button say"))
        #expect(LabsButtonAsk.matches("Hey Zeus, is the elevenlabs save key button dim?"))
        #expect(LabsButtonAsk.matches("how's the elevenlabs key button set"))
        #expect(LabsButtonAsk.matches("does the elevenlabs key button say remove"))
        #expect(!LabsButtonAsk.matches("is the elevenlabs key saved"))
        #expect(!LabsButtonAsk.matches("which voice keys are saved"))
        #expect(!LabsButtonAsk.matches("what does the openai key button say"))
        #expect(!LabsButtonAsk.matches("is the elevenlabs speech key open"))
        #expect(!LabsButtonAsk.matches("what does the polyglot settings button say"))
    }
}
