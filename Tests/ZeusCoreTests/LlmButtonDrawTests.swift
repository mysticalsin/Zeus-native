import Testing
@testable import ZeusCore

struct LlmButtonDrawTests {
    private func cards(_ plan: LlmButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheAnyLlmButtonSays() {
        let open = LlmButtonDraw.plan(save: "Ready", drop: "Shown")
        #expect(cards(open) == ["LLM", "Save: Ready", "Drop: Shown"])
        #expect(LlmButtonAsk.line(save: "Away", drop: "Away") == "The Any LLM buttons are hidden.")
        #expect(LlmButtonAsk.line(save: "Dim", drop: "Hidden") == "The button says Save key, and it is dim. Remove is hidden.")
        #expect(LlmButtonAsk.line(save: "Ready", drop: "Hidden") == "The button says Save key. Remove is hidden.")
        #expect(LlmButtonAsk.line(save: "Dim", drop: "Shown") == "The button says Save key, and it is dim. The button says Remove.")
        #expect(LlmButtonAsk.line(save: "Ready", drop: "Shown") == "The button says Save key. The button says Remove.")
        #expect(open.boltCaption(at: 0) == "LLM")
        #expect(open.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Drop: Shown")
        #expect(open.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(LlmButtonDraw.plan(save: "Ready", drop: "Away")) == ["LLM", "Can't"])
        #expect(LlmButtonAsk.line(save: "Away", drop: "Shown") == "I can't read the Any LLM button.")
    }

    @Test func theEndpointAndTheJevKeyStayOffThisAsk() {
        #expect(LlmButtonAsk.matches("what does the any llm button say"))
        #expect(LlmButtonAsk.matches("Hey Zeus, is the any llm save button dim?"))
        #expect(LlmButtonAsk.matches("how's the any llm button set"))
        #expect(LlmButtonAsk.matches("is remove on the any llm card"))
        #expect(LlmButtonAsk.matches("does the any llm button say save key"))
        #expect(!LlmButtonAsk.matches("how is any llm set"))
        #expect(!LlmButtonAsk.matches("any llm settings"))
        #expect(!LlmButtonAsk.matches("what does the jev key button say"))
        #expect(!LlmButtonAsk.matches("what does the hotspot button say"))
        #expect(!LlmButtonAsk.matches("what does the graph view button say"))
    }
}
