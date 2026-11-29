import Testing
@testable import ZeusCore

struct MusicHoldDrawTests {
    private func cards(_ plan: MusicHoldDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func theSwitchAndTheLiveHold() {
        let off = MusicHoldDraw.plan(ask: "Off", hold: "Off")
        #expect(cards(off) == ["Music", "Ask: Off", "Hold: Off"])
        #expect(MusicHoldAsk.line(ask: "Off", hold: "Off") == "The music display hold is off, and the screen is not being held.")
        #expect(off.boltCaption(at: 0) == "Music")
        #expect(off.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Hold: Off")
        #expect(off.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(MusicHoldAsk.line(ask: "On", hold: "Off") == "The music display hold is on, and the screen is not being held.")
        #expect(MusicHoldAsk.line(ask: "On", hold: "On") == "The music display hold is on, and the screen is being held.")
        #expect(MusicHoldAsk.line(ask: "Off", hold: "On") == "The music display hold is off, and the screen is still being held.")
        #expect(cards(MusicHoldDraw.plan(ask: "Maybe", hold: "Off")) == ["Music", "Can't"])
        #expect(MusicHoldAsk.line(ask: "On", hold: "Maybe") == "I can't read the music display hold.")
    }

    @Test func aKeepAwakeSessionStaysOffThisAsk() {
        #expect(MusicHoldAsk.matches("is music keeping the display awake"))
        #expect(MusicHoldAsk.matches("Hey Zeus, does music hold the screen?"))
        #expect(MusicHoldAsk.matches("is the screen being held for music"))
        #expect(!MusicHoldAsk.matches("what is on day to day"))
        #expect(!MusicHoldAsk.matches("how is keep awake set"))
        #expect(!MusicHoldAsk.matches("does keep awake hold the screen"))
        #expect(!MusicHoldAsk.matches("what is the equaliser doing"))
    }
}
