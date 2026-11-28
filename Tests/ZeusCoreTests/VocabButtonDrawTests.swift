import Testing
@testable import ZeusCore

struct VocabButtonDrawTests {
    private func cards(_ plan: VocabButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheVocabularyButtonSays() {
        let ready = VocabButtonDraw.plan(save: "Ready", copy: "Shown")
        #expect(cards(ready) == ["Book", "Save: Ready", "Copy: Shown"])
        #expect(VocabButtonAsk.line(save: "Dim", copy: "Hidden") == "The vocabulary button says Save vocabulary, and it is dim. Copy is hidden.")
        #expect(VocabButtonAsk.line(save: "Ready", copy: "Hidden") == "The vocabulary button says Save vocabulary. Copy is hidden.")
        #expect(VocabButtonAsk.line(save: "Ready", copy: "Shown") == "The vocabulary button says Save vocabulary. Copy is on a recent dictation.")
        #expect(ready.boltCaption(at: 0) == "Book")
        #expect(ready.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Copy: Shown")
        #expect(ready.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(VocabButtonDraw.plan(save: "Dim", copy: "Shown")) == ["Book", "Can't"])
        #expect(VocabButtonAsk.line(save: "Ready", copy: "Gone") == "I can't read the vocabulary buttons.")
    }

    @Test func theWordCountAndTheElevenLabsButtonStayOffThisAsk() {
        #expect(VocabButtonAsk.matches("what does the vocabulary button say"))
        #expect(VocabButtonAsk.matches("Hey Zeus, is the vocabulary button dim?"))
        #expect(VocabButtonAsk.matches("how's the vocabulary button set"))
        #expect(VocabButtonAsk.matches("is copy on a recent dictation"))
        #expect(!VocabButtonAsk.matches("how is the vocabulary set"))
        #expect(!VocabButtonAsk.matches("how many vocabulary words"))
        #expect(!VocabButtonAsk.matches("how is dictation history set"))
        #expect(!VocabButtonAsk.matches("what does the dictation mode button say"))
        #expect(!VocabButtonAsk.matches("what does the elevenlabs key button say"))
    }
}
