import Testing
@testable import ZeusCore

struct BeamerPauseDrawTests {
    private func cards(_ plan: BeamerPauseDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheBeamerPauseButtonSays() {
        let live = BeamerPauseDraw.plan(hold: "Resume", home: "Go")
        #expect(cards(live) == ["Pause", "Hold: Resume", "Home: Go"])
        #expect(BeamerPauseAsk.line(hold: "Pause", home: "Dim") == "The Beamer button says Pause, and Bring back is dim.")
        #expect(BeamerPauseAsk.line(hold: "Soft", home: "Dim") == "The Beamer button says Pause, and it is dim, and Bring back is dim.")
        #expect(BeamerPauseAsk.line(hold: "Held", home: "Dim") == "The Beamer button says Resume, and it is dim, and Bring back is dim.")
        #expect(live.boltCaption(at: 0) == "Pause")
        #expect(live.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Home: Go")
        #expect(live.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(BeamerPauseDraw.plan(hold: "Soft", home: "Go")) == ["Pause", "Can't"])
        #expect(BeamerPauseAsk.line(hold: "Pause", home: "Gone") == "I can't read the Beamer pause button.")
    }

    @Test func theContinuityPageAndTheTestVoiceStayOffThisAsk() {
        #expect(BeamerPauseAsk.matches("what does the beamer pause button say"))
        #expect(BeamerPauseAsk.matches("Hey Zeus, does the beamer pause button say resume?"))
        #expect(BeamerPauseAsk.matches("how's the beamer pause button set"))
        #expect(BeamerPauseAsk.matches("is bring back dim"))
        #expect(!BeamerPauseAsk.matches("how is beamer set"))
        #expect(!BeamerPauseAsk.matches("beamer settings"))
        #expect(!BeamerPauseAsk.matches("what does the continuity button say"))
        #expect(!BeamerPauseAsk.matches("does continuity say pause"))
        #expect(!BeamerPauseAsk.matches("what does the test voice button say"))
    }
}
