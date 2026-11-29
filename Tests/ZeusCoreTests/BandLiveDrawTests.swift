import Testing
@testable import ZeusCore

struct BandLiveDrawTests {
    private func cards(_ plan: BandLiveDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func theLiveStateAndTheAppCount() {
        let off = BandLiveDraw.plan(live: "Off", apps: "0")
        #expect(cards(off) == ["Live", "Live: Off", "Apps: 0"])
        #expect(BandLiveAsk.line(live: "Off", apps: "0") == "Per-app sound is off, and no app is tapped.")
        #expect(off.boltCaption(at: 0) == "Live")
        #expect(off.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Apps: 0")
        #expect(off.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(BandLiveAsk.line(live: "Not checked", apps: "0") == "Per-app sound has not been checked.")
        #expect(BandLiveAsk.line(live: "Shaping", apps: "1") == "Per-app sound is shaping 1 app.")
        #expect(BandLiveAsk.line(live: "Shaping", apps: "3") == "Per-app sound is shaping 3 apps.")
        #expect(BandLiveAsk.line(live: "Paused", apps: "0") == "Per-app sound is paused.")
        #expect(cards(BandLiveDraw.plan(live: "Shaping", apps: "0")) == ["Live", "Can't"])
        #expect(BandLiveAsk.line(live: "Off", apps: "2") == "I can't read what the equaliser is doing.")
    }

    @Test func theSavedSwitchStaysOffThisAsk() {
        #expect(BandLiveAsk.matches("what is the equaliser doing"))
        #expect(BandLiveAsk.matches("Hey Zeus, is the equaliser running?"))
        #expect(BandLiveAsk.matches("is per app sound shaping"))
        #expect(!BandLiveAsk.matches("how is per app sound set"))
        #expect(!BandLiveAsk.matches("how is the equaliser set"))
        #expect(!BandLiveAsk.matches("how many stickies are saved"))
        #expect(!BandLiveAsk.matches("are any apps shaped"))
    }
}
