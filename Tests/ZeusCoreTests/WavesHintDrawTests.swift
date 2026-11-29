import Testing
@testable import ZeusCore

struct WavesHintDrawTests {
    private func cards(_ plan: WavesHintDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheWavesPageHintSays() {
        let off = WavesHintDraw.plan(hint: "Off", button: "Shown")
        #expect(cards(off) == ["Hint", "Hint: Off", "Button: Shown"])
        #expect(WavesHintAsk.line(hint: "Off", button: "Shown") == "System Audio Recording is off, and the Allow button is on the waves page.")
        #expect(WavesHintAsk.line(hint: "Wait", button: "Hidden") == "The waves page is waiting for permission.")
        #expect(WavesHintAsk.line(hint: "Quiet", button: "Hidden") == "The waves page says to play something.")
        #expect(WavesHintAsk.line(hint: "Move", button: "Hidden") == "The waves page is moving, and the hint is hidden.")
        #expect(off.boltCaption(at: 0) == "Hint")
        #expect(off.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Button: Shown")
        #expect(off.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(WavesHintDraw.plan(hint: "Off", button: "Hidden")) == ["Hint", "Can't"])
        #expect(cards(WavesHintDraw.plan(hint: "Move", button: "Shown")) == ["Hint", "Can't"])
        #expect(WavesHintAsk.line(hint: "Loud", button: "Hidden") == "I can't read the waves hint.")
    }

    @Test func theStyleAndTheLiveSpectrumStayOffThisAsk() {
        #expect(WavesHintAsk.matches("what does the waves page hint say"))
        #expect(WavesHintAsk.matches("Hey Zeus, is the waves allow button on?"))
        #expect(WavesHintAsk.matches("how's the waves hint set"))
        #expect(WavesHintAsk.matches("does the waves page say to play something"))
        #expect(!WavesHintAsk.matches("is the spectrum running"))
        #expect(!WavesHintAsk.matches("which waves style"))
        #expect(!WavesHintAsk.matches("is system audio allowed"))
        #expect(!WavesHintAsk.matches("is the dictation chip a rewrite"))
        #expect(!WavesHintAsk.matches("does the tab row fit"))
        #expect(!WavesHintAsk.matches("is the chat line empty"))
    }
}
