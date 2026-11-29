import Testing
@testable import ZeusCore

struct FocusButtonDrawTests {
    private func cards(_ plan: FocusButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheFocusButtonSays() {
        let resume = FocusButtonDraw.plan(play: "Resume", stop: "Shown")
        #expect(cards(resume) == ["Buttons", "Play: Resume", "Stop: Shown"])
        #expect(FocusButtonAsk.line(play: "Start", stop: "Hidden") == "The focus button says Start, and Stop is hidden.")
        #expect(FocusButtonAsk.line(play: "Pause", stop: "Shown") == "The focus button says Pause, and Stop is on the page.")
        #expect(FocusButtonAsk.line(play: "Resume", stop: "Shown") == "The focus button says Resume, and Stop is on the page.")
        #expect(resume.boltCaption(at: 0) == "Buttons")
        #expect(resume.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Stop: Shown")
        #expect(resume.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(FocusButtonDraw.plan(play: "Start", stop: "Shown")) == ["Buttons", "Can't"])
        #expect(cards(FocusButtonDraw.plan(play: "Pause", stop: "Hidden")) == ["Buttons", "Can't"])
        #expect(FocusButtonAsk.line(play: "Stop", stop: "Shown") == "I can't read the focus buttons.")
    }

    @Test func theClockAndTheRingStayOffThisAsk() {
        #expect(FocusButtonAsk.matches("what does the focus button say"))
        #expect(FocusButtonAsk.matches("Hey Zeus, is stop on the focus page?"))
        #expect(FocusButtonAsk.matches("how's the focus button set"))
        #expect(FocusButtonAsk.matches("does the focus button say start"))
        #expect(!FocusButtonAsk.matches("is focus running"))
        #expect(!FocusButtonAsk.matches("is focus paused"))
        #expect(!FocusButtonAsk.matches("what does the focus ring say"))
        #expect(!FocusButtonAsk.matches("what does the focus card say"))
        #expect(!FocusButtonAsk.matches("what does the prompter button say"))
        #expect(!FocusButtonAsk.matches("is the volume mark on the bar"))
    }
}
