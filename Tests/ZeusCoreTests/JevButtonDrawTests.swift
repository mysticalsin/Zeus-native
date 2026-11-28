import Testing
@testable import ZeusCore

struct JevButtonDrawTests {
    private func cards(_ plan: JevButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheJevButtonSays() {
        let retry = JevButtonDraw.plan(pause: "Hidden", trial: "Shown")
        #expect(cards(retry) == ["Jev", "Pause: Hidden", "Try: Shown"])
        #expect(JevButtonAsk.line(pause: "Away", trial: "Away") == "The Jev buttons are hidden.")
        #expect(JevButtonAsk.line(pause: "Hidden", trial: "Hidden") == "Confirm no charge is hidden, and Try with Jev is hidden.")
        #expect(JevButtonAsk.line(pause: "Hidden", trial: "Shown") == "Confirm no charge is hidden, and the button says Try with Jev.")
        #expect(JevButtonAsk.line(pause: "Ask", trial: "Hidden") == "Record usage and Confirm no charge are on the page, and Try with Jev is hidden.")
        #expect(JevButtonAsk.line(pause: "Yes", trial: "Hidden") == "Record usage, Yes, not billed, and Cancel are on the page, and Try with Jev is hidden.")
        #expect(retry.boltCaption(at: 0) == "Jev")
        #expect(retry.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Try: Shown")
        #expect(retry.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(JevButtonDraw.plan(pause: "Ask", trial: "Shown")) == ["Jev", "Can't"])
        #expect(JevButtonAsk.line(pause: "Yes", trial: "Shown") == "I can't read the Jev button.")
    }

    @Test func theJevSetupAndTheDrawnNotchStayOffThisAsk() {
        #expect(JevButtonAsk.matches("what does the jev button say"))
        #expect(JevButtonAsk.matches("Hey Zeus, does the jev button say confirm no charge?"))
        #expect(JevButtonAsk.matches("how's the jev button set"))
        #expect(JevButtonAsk.matches("does the jev button say try with jev"))
        #expect(JevButtonAsk.matches("is the jev button hidden"))
        #expect(!JevButtonAsk.matches("how is jev set"))
        #expect(!JevButtonAsk.matches("is a jev key saved"))
        #expect(!JevButtonAsk.matches("how is the monthly limit set"))
        #expect(!JevButtonAsk.matches("what does the drawn notch button say"))
        #expect(!JevButtonAsk.matches("what does the openai key button say"))
    }
}
