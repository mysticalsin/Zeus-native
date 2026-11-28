import Testing
@testable import ZeusCore

struct AwakeStatusDrawTests {
    private func cards(_ plan: AwakeStatusDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func howTheKeepAwakeStatusReads() {
        let charging = AwakeStatusDraw.plan(power: "Charging", level: "40", end: "Time")
        #expect(cards(charging) == ["Status", "Power: Charging", "Level: 40", "End: Time"])
        #expect(AwakeStatusAsk.line(power: "Mains", level: "None", end: "None") == "This Mac is on power, and keep awake has not ended a session.")
        #expect(AwakeStatusAsk.line(power: "Mains", level: "None", end: "Running") == "This Mac is on power, and keep awake is still running.")
        #expect(AwakeStatusAsk.line(power: "Charging", level: "1", end: "None") == "The battery is charging, at 1 percent, and keep awake has not ended a session.")
        #expect(AwakeStatusAsk.line(power: "Battery", level: "15", end: "Low") == "The Mac is on battery, at 15 percent, and the last session ended on a low battery.")
        #expect(AwakeStatusAsk.line(power: "Plugged", level: "80", end: "Hot") == "The battery is plugged in, at 80 percent, and the last session ended because the Mac was too hot.")
        #expect(AwakeStatusAsk.line(power: "Mains", level: "None", end: "Time") == "This Mac is on power, and the last session ended when time was up.")
        #expect(charging.boltCaption(at: 0) == "Status")
        #expect(charging.boltCaption(at: ExplainBeatSchedule.gap * 3 + 0.001) == "End: Time")
        #expect(charging.guideBolt(at: ExplainBeatSchedule.gap * 3 + 0.001) == TalkDraw.Point(x: 920, y: 320))
        #expect(cards(AwakeStatusDraw.plan(power: "Mains", level: "40", end: "None")) == ["Status", "Can't"])
        #expect(cards(AwakeStatusDraw.plan(power: "Charging", level: "None", end: "Time")) == ["Status", "Can't"])
        #expect(AwakeStatusAsk.line(power: "Solar", level: "None", end: "None") == "I can't read the keep awake status.")
    }

    @Test func theLidTheHeatAndTheMenuStayOffThisAsk() {
        #expect(AwakeStatusAsk.matches("is the mac on power for keep awake"))
        #expect(AwakeStatusAsk.matches("Hey Zeus, how did the last keep awake session end?"))
        #expect(AwakeStatusAsk.matches("how's the keep awake status set"))
        #expect(AwakeStatusAsk.matches("did keep awake end because the mac was too hot"))
        #expect(!AwakeStatusAsk.matches("which keep awake chip is on"))
        #expect(!AwakeStatusAsk.matches("is keep awake running"))
        #expect(!AwakeStatusAsk.matches("how is the heat"))
        #expect(!AwakeStatusAsk.matches("how is the lid"))
        #expect(!AwakeStatusAsk.matches("is the mac hot"))
        #expect(!AwakeStatusAsk.matches("is the scribe microphone line clear"))
    }
}
