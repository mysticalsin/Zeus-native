import Testing
@testable import ZeusCore

struct WakeButtonDrawTests {
    private func cards(_ plan: WakeButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheKeepAwakeButtonSays() {
        let timed = WakeButtonDraw.plan(plus: "Shown", end: "Shown")
        #expect(cards(timed) == ["Awake", "Plus: Shown", "End: Shown"])
        #expect(WakeButtonAsk.line(plus: "Away", end: "Away") == "The keep awake buttons are hidden.")
        #expect(WakeButtonAsk.line(plus: "Hidden", end: "Hidden") == "Plus 15 minutes and End now are hidden, and the length buttons stay on the page.")
        #expect(WakeButtonAsk.line(plus: "Shown", end: "Shown") == "The buttons say +15 min and End now, and the length buttons stay on the page.")
        #expect(WakeButtonAsk.line(plus: "Hidden", end: "Shown") == "The button says End now, Plus 15 minutes is hidden, and the length buttons stay on the page.")
        #expect(timed.boltCaption(at: 0) == "Awake")
        #expect(timed.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "End: Shown")
        #expect(timed.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(WakeButtonDraw.plan(plus: "Shown", end: "Hidden")) == ["Awake", "Can't"])
        #expect(WakeButtonAsk.line(plus: "Shown", end: "Hidden") == "I can't read the keep awake button.")
    }

    @Test func theHomeStripAndTheSpeakerModelStayOffThisAsk() {
        #expect(WakeButtonAsk.matches("what does the keep awake button say"))
        #expect(WakeButtonAsk.matches("Hey Zeus, does the keep awake button say plus 15?"))
        #expect(WakeButtonAsk.matches("how's the keep awake button set"))
        #expect(WakeButtonAsk.matches("is end now on the keep awake page"))
        #expect(WakeButtonAsk.matches("is the keep awake button hidden"))
        #expect(!WakeButtonAsk.matches("how is keep awake set"))
        #expect(!WakeButtonAsk.matches("what does the home strip button say"))
        #expect(!WakeButtonAsk.matches("is add 15 minutes on the home strip"))
        #expect(!WakeButtonAsk.matches("is keep awake running"))
        #expect(!WakeButtonAsk.matches("how is the keep awake menu set"))
        #expect(!WakeButtonAsk.matches("what does the speaker model button say"))
    }
}
