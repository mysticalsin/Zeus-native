import Testing
@testable import ZeusCore

struct ChimeLoudDrawTests {
    private func cards(_ plan: ChimeLoudDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func theVolumeAndWhetherTheyCanPlay() {
        let usual = ChimeLoudDraw.plan(loud: "70", hear: "On")
        #expect(cards(usual) == ["Chime", "Loud: 70", "Hear: On"])
        #expect(ChimeLoudAsk.line(loud: "70", hear: "On") == "The lock chimes are at 70 percent, and sound feedback lets them play.")
        #expect(usual.boltCaption(at: 0) == "Chime")
        #expect(usual.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Hear: On")
        #expect(usual.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(ChimeLoudAsk.line(loud: "0", hear: "On") == "The lock chimes are at 0 percent, and sound feedback lets them play.")
        #expect(ChimeLoudAsk.line(loud: "40", hear: "Off") == "The lock chimes are at 40 percent, and sound feedback keeps them quiet.")
        #expect(cards(ChimeLoudDraw.plan(loud: "120", hear: "On")) == ["Chime", "Can't"])
        #expect(ChimeLoudAsk.line(loud: "70", hear: "Maybe") == "I can't read the lock chime volume.")
    }

    @Test func theCueVolumeStaysOffThisAsk() {
        #expect(ChimeLoudAsk.matches("how loud are the lock chimes"))
        #expect(ChimeLoudAsk.matches("Hey Zeus, can the lock chimes play?"))
        #expect(ChimeLoudAsk.matches("how is the chime volume set"))
        #expect(!ChimeLoudAsk.matches("how loud are the cues"))
        #expect(!ChimeLoudAsk.matches("are the lock chimes on"))
        #expect(!ChimeLoudAsk.matches("are notch alerts on"))
        #expect(!ChimeLoudAsk.matches("is music keeping the display awake"))
    }
}
