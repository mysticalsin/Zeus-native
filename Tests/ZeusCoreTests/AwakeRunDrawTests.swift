import Testing
@testable import ZeusCore

struct AwakeRunDrawTests {
    private func cards(_ plan: AwakeRunDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whetherKeepAwakeIsRunningAndHowItEnds() {
        let open = AwakeRunDraw.plan(run: "On", end: "Open")
        #expect(cards(open) == ["Awake", "Run: On", "End: Open"])
        #expect(AwakeRunAsk.line(run: "On", end: "Open") == "Keep awake is running, and it stays up until you stop it.")
        #expect(open.boltCaption(at: 0) == "Awake")
        #expect(open.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "End: Open")
        #expect(open.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(AwakeRunAsk.line(run: "On", end: "Timed") == "Keep awake is running, and it will stop on its own.")
        #expect(AwakeRunAsk.line(run: "Off", end: "Open") == "Keep awake is not running, and it is set to stay up until you stop it.")
        #expect(AwakeRunAsk.line(run: "Off", end: "Timed") == "Keep awake is not running, and a length is typed.")
        #expect(AwakeRunAsk.line(run: "Off", end: "Until") == "Keep awake is not running, and an until time is typed.")
        #expect(AwakeRunAsk.line(run: "Off", end: "Needs") == "Keep awake is not running, and the until time needs a clock time.")
        #expect(cards(AwakeRunDraw.plan(run: "On", end: "Until")) == ["Awake", "Can't"])
        #expect(AwakeRunAsk.line(run: "On", end: "Needs") == "I can't read the keep awake session.")
    }

    @Test func theLengthMenuStaysOffThisAsk() {
        #expect(AwakeRunAsk.matches("is keep awake running"))
        #expect(AwakeRunAsk.matches("Hey Zeus, is keep awake open ended?"))
        #expect(AwakeRunAsk.matches("is an until time typed"))
        #expect(!AwakeRunAsk.matches("how is keep awake set"))
        #expect(!AwakeRunAsk.matches("does keep awake hold the screen"))
        #expect(!AwakeRunAsk.matches("keep awake"))
        #expect(!AwakeRunAsk.matches("is music keeping the display awake"))
        #expect(!AwakeRunAsk.matches("how many windows are tiled"))
    }
}
