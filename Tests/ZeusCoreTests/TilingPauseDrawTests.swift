import Testing
@testable import ZeusCore

struct TilingPauseDrawTests {
    private func cards(_ plan: TilingPauseDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheTilingPauseButtonSays() {
        let waiting = TilingPauseDraw.plan(toggle: "On", button: "Hidden")
        #expect(cards(waiting) == ["Pause", "Switch: On", "Button: Hidden"])
        #expect(TilingPauseAsk.line(toggle: "Off", button: "Hidden") == "Tiling is off, and the pause button is hidden.")
        #expect(TilingPauseAsk.line(toggle: "On", button: "Hidden") == "Tiling is on, and the pause button is hidden.")
        #expect(TilingPauseAsk.line(toggle: "On", button: "Pause") == "Tiling is on, and the button says Pause.")
        #expect(TilingPauseAsk.line(toggle: "On", button: "Resume") == "Tiling is on, and the button says Resume.")
        #expect(TilingPauseAsk.line(toggle: "Off", button: "Pause") == "Tiling is off, and the button says Pause.")
        #expect(waiting.boltCaption(at: 0) == "Pause")
        #expect(waiting.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Button: Hidden")
        #expect(waiting.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(TilingPauseDraw.plan(toggle: "On", button: "Stop")) == ["Pause", "Can't"])
        #expect(TilingPauseAsk.line(toggle: "Maybe", button: "Hidden") == "I can't read the tiling pause button.")
    }

    @Test func theStatusWordAndTheKeysStayOffThisAsk() {
        #expect(TilingPauseAsk.matches("what does the tiling pause button say"))
        #expect(TilingPauseAsk.matches("Hey Zeus, is tiling on while the pause button is hidden?"))
        #expect(TilingPauseAsk.matches("how's the tiling pause button set"))
        #expect(TilingPauseAsk.matches("does the tiling button say resume"))
        #expect(!TilingPauseAsk.matches("is tiling paused"))
        #expect(!TilingPauseAsk.matches("is tiling on"))
        #expect(!TilingPauseAsk.matches("how is tiling set"))
        #expect(!TilingPauseAsk.matches("which tiling keys"))
        #expect(!TilingPauseAsk.matches("is accessibility on for tiling"))
        #expect(!TilingPauseAsk.matches("which focus chip is lit"))
    }
}
