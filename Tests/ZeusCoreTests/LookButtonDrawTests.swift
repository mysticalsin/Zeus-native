import Testing
@testable import ZeusCore

struct LookButtonDrawTests {
    private func cards(_ plan: LookButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheAppearanceButtonSays() {
        let open = LookButtonDraw.plan(say: "Ready", reset: "Shown")
        #expect(cards(open) == ["Appear", "Say: Ready", "Reset: Shown"])
        #expect(LookButtonAsk.line(say: "Away", reset: "Away") == "The appearance buttons are hidden.")
        #expect(LookButtonAsk.line(say: "Dim", reset: "Shown") == "Say it is dim, and the button says Reset.")
        #expect(LookButtonAsk.line(say: "Ready", reset: "Shown") == "The button says Say it, and the button says Reset.")
        #expect(open.boltCaption(at: 0) == "Appear")
        #expect(open.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Reset: Shown")
        #expect(open.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(LookButtonDraw.plan(say: "Ready", reset: "Away")) == ["Appear", "Can't"])
        #expect(LookButtonAsk.line(say: "Dim", reset: "Away") == "I can't read the appearance button.")
    }

    @Test func theCardStyleAndTheAccessAllowStayOffThisAsk() {
        #expect(LookButtonAsk.matches("what does the appearance button say"))
        #expect(LookButtonAsk.matches("Hey Zeus, is say it dim?"))
        #expect(LookButtonAsk.matches("how's the appearance button set"))
        #expect(LookButtonAsk.matches("does the appearance button say reset"))
        #expect(LookButtonAsk.matches("is the appearance button hidden"))
        #expect(!LookButtonAsk.matches("what is the card style"))
        #expect(!LookButtonAsk.matches("what is the look"))
        #expect(!LookButtonAsk.matches("what does the access allow button say"))
        #expect(!LookButtonAsk.matches("is reset filters dim"))
    }
}
