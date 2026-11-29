import Testing
@testable import ZeusCore

struct BeatButtonDrawTests {
    private func cards(_ plan: BeatButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheExplanationPlaybackButtonSays() {
        let both = BeatButtonDraw.plan(lead: "Pause", tail: "Stop")
        #expect(cards(both) == ["Beat", "Lead: Pause", "Tail: Stop"])
        #expect(BeatButtonAsk.line(lead: "Away", tail: "Away") == "The playback buttons are hidden.")
        #expect(BeatButtonAsk.line(lead: "Pause", tail: "Stop") == "The button says Pause, and the other button says Stop.")
        #expect(BeatButtonAsk.line(lead: "Resume", tail: "Return") == "The button says Resume, and the other button says Return to scene.")
        #expect(BeatButtonAsk.line(lead: "Soft", tail: "Replay") == "Next caption is dim, and the other button says Replay completed beats.")
        #expect(BeatButtonAsk.line(lead: "Away", tail: "Dim") == "The left button is hidden, and Replay completed beats is dim.")
        #expect(BeatButtonAsk.line(lead: "Hold", tail: "Halt") == "Pause is dim, and Stop is dim.")
        #expect(both.boltCaption(at: 0) == "Beat")
        #expect(both.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Tail: Stop")
        #expect(both.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(BeatButtonDraw.plan(lead: "Next", tail: "Replay")) == ["Beat", "Can't"])
        #expect(BeatButtonAsk.line(lead: "Pause", tail: "Replay") == "I can't read the explanation playback buttons.")
    }

    @Test func narrationAndMusicStayOffThisAsk() {
        #expect(BeatButtonAsk.matches("what does the explanation playback button say"))
        #expect(BeatButtonAsk.matches("Hey Zeus, does the explanation playback button say pause?"))
        #expect(BeatButtonAsk.matches("how's the explanation playback button set"))
        #expect(BeatButtonAsk.matches("is next caption on the explanation"))
        #expect(!BeatButtonAsk.matches("how is playback set"))
        #expect(!BeatButtonAsk.matches("how is the explanation set"))
        #expect(!BeatButtonAsk.matches("is caption mode on"))
        #expect(!BeatButtonAsk.matches("what does the permission button say"))
        #expect(!BeatButtonAsk.matches("what does the fling settings button say"))
    }
}
