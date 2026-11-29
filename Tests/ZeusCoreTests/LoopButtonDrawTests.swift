import Testing
@testable import ZeusCore

struct LoopButtonDrawTests {
    private func cards(_ plan: LoopButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheExplanationPromptButtonSays() {
        let both = LoopButtonDraw.plan(loop: "Shown", cancel: "Shown")
        #expect(cards(both) == ["Loop", "Loop: Shown", "Cancel: Shown"])
        #expect(LoopButtonAsk.line(loop: "Away", cancel: "Away") == "The explanation prompt buttons are hidden.")
        #expect(LoopButtonAsk.line(loop: "Hidden", cancel: "Hidden") == "Explain a feedback loop is hidden, and Cancel is hidden.")
        #expect(LoopButtonAsk.line(loop: "Shown", cancel: "Hidden") == "The buttons say Explain a feedback loop and Show an orbit in 3D, and Cancel is hidden.")
        #expect(LoopButtonAsk.line(loop: "Hidden", cancel: "Shown") == "Explain a feedback loop is hidden, and the button says Cancel.")
        #expect(LoopButtonAsk.line(loop: "Shown", cancel: "Shown") == "The buttons say Explain a feedback loop and Show an orbit in 3D, and the button says Cancel.")
        #expect(both.boltCaption(at: 0) == "Loop")
        #expect(both.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Cancel: Shown")
        #expect(both.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(LoopButtonDraw.plan(loop: "Away", cancel: "Shown")) == ["Loop", "Can't"])
        #expect(LoopButtonAsk.line(loop: "Shown", cancel: "Away") == "I can't read the explanation prompt button.")
    }

    @Test func playbackAndTheTabMoveButtonStayOffThisAsk() {
        #expect(LoopButtonAsk.matches("what does the explanation prompt button say"))
        #expect(LoopButtonAsk.matches("Hey Zeus, does the explanation say explain a feedback loop?"))
        #expect(LoopButtonAsk.matches("how's the explanation prompt button set"))
        #expect(LoopButtonAsk.matches("does the explanation say show an orbit in 3d"))
        #expect(LoopButtonAsk.matches("is cancel on the explanation composer"))
        #expect(!LoopButtonAsk.matches("what does the explanation playback button say"))
        #expect(!LoopButtonAsk.matches("what does the explanation retry button say"))
        #expect(!LoopButtonAsk.matches("how is the explanation set"))
        #expect(!LoopButtonAsk.matches("what does the capture display button say"))
        #expect(!LoopButtonAsk.matches("what does the tab move button say"))
    }
}
