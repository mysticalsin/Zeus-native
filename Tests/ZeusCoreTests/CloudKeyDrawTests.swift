import Testing
@testable import ZeusCore

struct CloudKeyDrawTests {
    private func cards(_ plan: CloudKeyDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheOpenAIKeyButtonSays() {
        let mixed = CloudKeyDraw.plan(open: "Kept", gemini: "Ready")
        #expect(cards(mixed) == ["Cloud", "Open: Kept", "Gemini: Ready"])
        #expect(CloudKeyAsk.line(open: "Dim", gemini: "Dim") == "The OpenAI button says Save key and is dim, and the Gemini button says Save key and is dim.")
        #expect(CloudKeyAsk.line(open: "Fresh", gemini: "Kept") == "The OpenAI button says Save key, and Clear is beside it, and the Gemini button says Save key and is dim, and Clear is beside it.")
        #expect(CloudKeyAsk.line(open: "Ready", gemini: "Clear") == "I can't read the cloud key buttons.")
        #expect(mixed.boltCaption(at: 0) == "Cloud")
        #expect(mixed.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Gemini: Ready")
        #expect(mixed.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(CloudKeyDraw.plan(open: "Gone", gemini: "Dim")) == ["Cloud", "Can't"])
    }

    @Test func theSavedKeysAndTheBeamerPauseStayOffThisAsk() {
        #expect(CloudKeyAsk.matches("what does the openai key button say"))
        #expect(CloudKeyAsk.matches("Hey Zeus, is the openai key button dim?"))
        #expect(CloudKeyAsk.matches("how's the openai key button set"))
        #expect(CloudKeyAsk.matches("does the gemini key button say clear"))
        #expect(!CloudKeyAsk.matches("is the openai voice key saved"))
        #expect(!CloudKeyAsk.matches("is the gemini voice key saved"))
        #expect(!CloudKeyAsk.matches("which voice keys are saved"))
        #expect(!CloudKeyAsk.matches("what does the test voice button say"))
        #expect(!CloudKeyAsk.matches("what does the beamer pause button say"))
    }
}
