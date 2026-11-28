import Testing
@testable import ZeusCore

struct FocusCardDrawTests {
    private func cards(_ plan: FocusCardDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheFocusCardSays() {
        let running = FocusCardDraw.plan(see: "On", word: "Focusing", button: "Stop")
        #expect(cards(running) == ["Focus", "See: On", "Word: Focusing", "Button: Stop"])
        #expect(FocusCardAsk.line(see: "Off", word: "Hidden", button: "Hidden") == "The focus card is not on Home.")
        #expect(FocusCardAsk.line(see: "On", word: "Ready", button: "Start") == "The focus card says Ready, and the button says Start.")
        #expect(FocusCardAsk.line(see: "On", word: "Focusing", button: "Stop") == "The focus card says Focusing, and the button says Stop.")
        #expect(FocusCardAsk.line(see: "On", word: "Break", button: "Stop") == "The focus card says Break, and the button says Stop.")
        #expect(running.boltCaption(at: 0) == "Focus")
        #expect(running.boltCaption(at: ExplainBeatSchedule.gap * 3 + 0.001) == "Button: Stop")
        #expect(running.guideBolt(at: ExplainBeatSchedule.gap * 3 + 0.001) == TalkDraw.Point(x: 920, y: 320))
        #expect(cards(FocusCardDraw.plan(see: "On", word: "Ready", button: "Stop")) == ["Focus", "Can't"])
        #expect(cards(FocusCardDraw.plan(see: "On", word: "Focusing", button: "Start")) == ["Focus", "Can't"])
        #expect(cards(FocusCardDraw.plan(see: "Off", word: "Ready", button: "Start")) == ["Focus", "Can't"])
        #expect(FocusCardAsk.line(see: "On", word: "Paused", button: "Stop") == "I can't read the focus card.")
    }

    @Test func theFocusRingStaysOffThisAsk() {
        #expect(FocusCardAsk.matches("what does the focus card say"))
        #expect(FocusCardAsk.matches("Hey Zeus, is the focus card on home?"))
        #expect(FocusCardAsk.matches("how's the focus card set"))
        #expect(FocusCardAsk.matches("does the home focus button say stop"))
        #expect(!FocusCardAsk.matches("what does the focus ring say"))
        #expect(!FocusCardAsk.matches("is focus running"))
        #expect(!FocusCardAsk.matches("is focus paused"))
        #expect(!FocusCardAsk.matches("how is the focus clock set"))
        #expect(!FocusCardAsk.matches("how much time is left"))
        #expect(!FocusCardAsk.matches("which music face is on home"))
    }
}
