import Testing
@testable import ZeusCore

struct RetryButtonDrawTests {
    private func cards(_ plan: RetryButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheExplanationRetryButtonSays() {
        let both = RetryButtonDraw.plan(open: "Shown", save: "Shown")
        #expect(cards(both) == ["Retry", "Open: Shown", "Save: Shown"])
        #expect(RetryButtonAsk.line(open: "Hidden", save: "Hidden") == "Retry opening is hidden, and Retry save is hidden.")
        #expect(RetryButtonAsk.line(open: "Shown", save: "Hidden") == "The button says Retry opening this conversation, and Retry save is hidden.")
        #expect(RetryButtonAsk.line(open: "Hidden", save: "Shown") == "Retry opening is hidden, and the button says Retry save.")
        #expect(both.boltCaption(at: 0) == "Retry")
        #expect(both.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Save: Shown")
        #expect(both.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(RetryButtonDraw.plan(open: "Gone", save: "Hidden")) == ["Retry", "Can't"])
        #expect(RetryButtonAsk.line(open: "Shown", save: "Off") == "I can't read the explanation retry buttons.")
    }

    @Test func playbackAndTheVoicePreviewStayOffThisAsk() {
        #expect(RetryButtonAsk.matches("what does the explanation retry button say"))
        #expect(RetryButtonAsk.matches("Hey Zeus, does the explanation say retry save?"))
        #expect(RetryButtonAsk.matches("how's the explanation retry button set"))
        #expect(RetryButtonAsk.matches("is retry save on the explanation"))
        #expect(!RetryButtonAsk.matches("what does the explanation playback button say"))
        #expect(!RetryButtonAsk.matches("how is the explanation set"))
        #expect(!RetryButtonAsk.matches("is caption mode on"))
        #expect(!RetryButtonAsk.matches("what does the voice preview button say"))
        #expect(!RetryButtonAsk.matches("what does the sticky button say"))
    }
}
