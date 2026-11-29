import Testing
@testable import ZeusCore

struct AwakeSideDrawTests {
    private func cards(_ plan: AwakeSideDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func howTheKeepAwakeSideReads() {
        let trying = AwakeSideDraw.plan(freeze: "2", spot: "Trying", nudge: "Waiting")
        #expect(cards(trying) == ["Side", "Freeze: 2", "Spot: Trying", "Nudge: Waiting"])
        #expect(AwakeSideAsk.line(freeze: "0", spot: "Unset", nudge: "Off") == "No apps are frozen, the hotspot is not set, and the nudge is off.")
        #expect(AwakeSideAsk.line(freeze: "1", spot: "Idle", nudge: "Waiting") == "1 app is frozen, the hotspot is not needed, and a nudge has not been sent.")
        #expect(AwakeSideAsk.line(freeze: "2", spot: "Trying", nudge: "Sent") == "2 apps are frozen, the hotspot is trying, and a nudge has been sent.")
        #expect(AwakeSideAsk.line(freeze: "0", spot: "Online", nudge: "Off") == "No apps are frozen, the hotspot is online, and the nudge is off.")
        #expect(AwakeSideAsk.line(freeze: "4", spot: "Other", nudge: "Sent") == "4 apps are frozen, the hotspot has a note, and a nudge has been sent.")
        #expect(trying.boltCaption(at: 0) == "Side")
        #expect(trying.boltCaption(at: ExplainBeatSchedule.gap * 3 + 0.001) == "Nudge: Waiting")
        #expect(trying.guideBolt(at: ExplainBeatSchedule.gap * 3 + 0.001) == TalkDraw.Point(x: 920, y: 320))
        #expect(cards(AwakeSideDraw.plan(freeze: "100", spot: "Unset", nudge: "Off")) == ["Side", "Can't"])
        #expect(AwakeSideAsk.line(freeze: "0", spot: "Named", nudge: "Off") == "I can't read the keep awake side.")
    }

    @Test func theBatteryAndTheMenuStayOffThisAsk() {
        #expect(AwakeSideAsk.matches("how many apps are frozen for keep awake"))
        #expect(AwakeSideAsk.matches("Hey Zeus, is the keep awake hotspot set?"))
        #expect(AwakeSideAsk.matches("how's the keep awake side set"))
        #expect(AwakeSideAsk.matches("is the keep awake hotspot trying"))
        #expect(!AwakeSideAsk.matches("is the mac on power for keep awake"))
        #expect(!AwakeSideAsk.matches("which keep awake chip is on"))
        #expect(!AwakeSideAsk.matches("is keep awake running"))
        #expect(!AwakeSideAsk.matches("how is the heat"))
        #expect(!AwakeSideAsk.matches("which routine engine is saved"))
        #expect(!AwakeSideAsk.matches("what does the notifications button say"))
    }
}
