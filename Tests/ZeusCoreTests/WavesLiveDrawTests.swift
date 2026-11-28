import Testing
@testable import ZeusCore

struct WavesLiveDrawTests {
    private func cards(_ plan: WavesLiveDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func theSpectrumAndTheTrack() {
        let idle = WavesLiveDraw.plan(run: "Off", track: "Off")
        #expect(cards(idle) == ["Wave", "Run: Off", "Track: Off"])
        #expect(WavesLiveAsk.line(run: "Off", track: "Off") == "The spectrum is not running, and nothing is playing.")
        #expect(idle.boltCaption(at: 0) == "Wave")
        #expect(idle.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Track: Off")
        #expect(idle.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(WavesLiveAsk.line(run: "On", track: "Off") == "The spectrum is running, and nothing is playing.")
        #expect(WavesLiveAsk.line(run: "Off", track: "On") == "The spectrum is not running, and a track is playing.")
        #expect(WavesLiveAsk.line(run: "On", track: "On") == "The spectrum is running, and a track is playing.")
        #expect(cards(WavesLiveDraw.plan(run: "Maybe", track: "Off")) == ["Wave", "Can't"])
        #expect(WavesLiveAsk.line(run: "On", track: "Maybe") == "I can't read the live spectrum.")
    }

    @Test func theStyleAndTheSongNameStayOffThisAsk() {
        #expect(WavesLiveAsk.matches("is the spectrum running"))
        #expect(WavesLiveAsk.matches("Hey Zeus, is the spectrum moving?"))
        #expect(WavesLiveAsk.matches("is a track playing for the waves"))
        #expect(!WavesLiveAsk.matches("how is the waves set"))
        #expect(!WavesLiveAsk.matches("how is the spectrum set"))
        #expect(!WavesLiveAsk.matches("what is playing"))
        #expect(!WavesLiveAsk.matches("which month is the calendar showing"))
    }
}
