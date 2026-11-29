import Testing
@testable import ZeusCore

struct PaceButtonDrawTests {
    private func cards(_ plan: PaceButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheAwakeRunButtonSays() {
        let open = PaceButtonDraw.plan(run: "Add", lid: "Set")
        #expect(cards(open) == ["Pace", "Run: Add", "Lid: Set"])
        #expect(PaceButtonAsk.line(run: "Away", lid: "Away") == "The awake run buttons are hidden.")
        #expect(PaceButtonAsk.line(run: "Start", lid: "Hidden") == "The button says Start, and the lid setup button is hidden.")
        #expect(PaceButtonAsk.line(run: "Stop", lid: "Wait") == "The button says Stop, and the button says Waiting\u{2026}, and it is dim.")
        #expect(PaceButtonAsk.line(run: "Add", lid: "Set") == "The buttons say Stop, +15 m, and +1 h, and the button says Set up lid-closed mode.")
        #expect(PaceButtonAsk.line(run: "Add", lid: "Hidden") == "The buttons say Stop, +15 m, and +1 h, and the lid setup button is hidden.")
        #expect(open.boltCaption(at: 0) == "Pace")
        #expect(open.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Lid: Set")
        #expect(open.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(PaceButtonDraw.plan(run: "Start", lid: "Away")) == ["Pace", "Can't"])
        #expect(PaceButtonAsk.line(run: "Add", lid: "Away") == "I can't read the awake run button.")
    }

    @Test func theSessionAndTheSettingsButtonsStayOffThisAsk() {
        #expect(PaceButtonAsk.matches("what does the awake run button say"))
        #expect(PaceButtonAsk.matches("Hey Zeus, does the awake run button say start?"))
        #expect(PaceButtonAsk.matches("how's the awake run button set"))
        #expect(PaceButtonAsk.matches("does the awake run button say plus 1 h"))
        #expect(PaceButtonAsk.matches("is the lid setup button hidden"))
        #expect(!PaceButtonAsk.matches("is keep awake running"))
        #expect(!PaceButtonAsk.matches("what does the keep awake button say"))
        #expect(!PaceButtonAsk.matches("what does the admin rule button say"))
        #expect(!PaceButtonAsk.matches("what does the agent row button say"))
    }
}
