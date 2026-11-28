import Testing
@testable import ZeusCore

struct TeachButtonDrawTests {
    private func cards(_ plan: TeachButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheTeachButtonSays() {
        let both = TeachButtonDraw.plan(copy: "Shown", teach: "Shown")
        #expect(cards(both) == ["Teach", "Copy: Shown", "Teach: Shown"])
        #expect(TeachButtonAsk.line(copy: "Hidden", teach: "Hidden") == "Copy and Add to Vocabulary are hidden.")
        #expect(TeachButtonAsk.line(copy: "Shown", teach: "Hidden") == "The button says Copy, and Add to Vocabulary is hidden.")
        #expect(TeachButtonAsk.line(copy: "Shown", teach: "Shown") == "The button says Copy, and the buttons say Add to Vocabulary and Not Now.")
        #expect(both.boltCaption(at: 0) == "Teach")
        #expect(both.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Teach: Shown")
        #expect(both.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(TeachButtonDraw.plan(copy: "Hidden", teach: "Shown")) == ["Teach", "Can't"])
        #expect(TeachButtonAsk.line(copy: "Hidden", teach: "Shown") == "I can't read the teach button.")
    }

    @Test func saveCorrectionAndThePromptButtonsStayOffThisAsk() {
        #expect(TeachButtonAsk.matches("what does the teach button say"))
        #expect(TeachButtonAsk.matches("Hey Zeus, is add to vocabulary on a dictation?"))
        #expect(TeachButtonAsk.matches("how's the teach button set"))
        #expect(TeachButtonAsk.matches("is not now on a dictation"))
        #expect(TeachButtonAsk.matches("is the teach button hidden"))
        #expect(!TeachButtonAsk.matches("what does the dictation history button say"))
        #expect(!TeachButtonAsk.matches("is save correction dim"))
        #expect(!TeachButtonAsk.matches("is copy on a recent dictation"))
        #expect(!TeachButtonAsk.matches("what does the vocabulary button say"))
        #expect(!TeachButtonAsk.matches("what does the explanation prompt button say"))
    }
}
