import Testing
@testable import ZeusCore

struct JevKeyDrawTests {
    private func cards(_ plan: JevKeyDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheJevKeyButtonSays() {
        let typed = JevKeyDraw.plan(save: "Ready", drop: "Shown")
        #expect(cards(typed) == ["Key", "Save: Ready", "Drop: Shown"])
        #expect(JevKeyAsk.line(save: "Away", drop: "Away") == "The Jev key buttons are hidden.")
        #expect(JevKeyAsk.line(save: "Hidden", drop: "Hidden") == "Save key is hidden, and Remove is hidden.")
        #expect(JevKeyAsk.line(save: "Dim", drop: "Hidden") == "Save key is dim, and Remove is hidden.")
        #expect(JevKeyAsk.line(save: "Ready", drop: "Hidden") == "The button says Save key, and Remove is hidden.")
        #expect(JevKeyAsk.line(save: "Dim", drop: "Shown") == "Save key is dim, and the button says Remove.")
        #expect(JevKeyAsk.line(save: "Ready", drop: "Shown") == "The buttons say Save key and Remove.")
        #expect(typed.boltCaption(at: 0) == "Key")
        #expect(typed.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Drop: Shown")
        #expect(typed.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(JevKeyDraw.plan(save: "Hidden", drop: "Shown")) == ["Key", "Can't"])
        #expect(JevKeyAsk.line(save: "Ready", drop: "Away") == "I can't read the Jev key button.")
    }

    @Test func theJevPauseAndTheSavedVoiceStayOffThisAsk() {
        #expect(JevKeyAsk.matches("what does the jev key button say"))
        #expect(JevKeyAsk.matches("Hey Zeus, does the jev key button say save key?"))
        #expect(JevKeyAsk.matches("how's the jev key button set"))
        #expect(JevKeyAsk.matches("does the jev key button say remove"))
        #expect(JevKeyAsk.matches("is the jev key button hidden"))
        #expect(!JevKeyAsk.matches("what does the jev button say"))
        #expect(!JevKeyAsk.matches("is a jev key saved"))
        #expect(!JevKeyAsk.matches("how is jev set"))
        #expect(!JevKeyAsk.matches("how is the monthly limit set"))
        #expect(!JevKeyAsk.matches("what does the saved voice button say"))
        #expect(!JevKeyAsk.matches("what does the openai key button say"))
    }
}
