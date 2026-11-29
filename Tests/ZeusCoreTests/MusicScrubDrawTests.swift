import Testing
@testable import ZeusCore

struct MusicScrubDrawTests {
    private func cards(_ plan: MusicScrubDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whetherYouCanDragTheMusicProgress() {
        let ready = MusicScrubDraw.plan(see: "Shown", drag: "Ready")
        #expect(cards(ready) == ["Line", "See: Shown", "Drag: Ready"])
        #expect(MusicScrubAsk.line(see: "Hidden", drag: "Hidden") == "Nothing is playing, so the progress line is hidden.")
        #expect(MusicScrubAsk.line(see: "Shown", drag: "Hidden") == "The progress line is up, and it cannot be dragged.")
        #expect(MusicScrubAsk.line(see: "Shown", drag: "Ready") == "The progress line is up, and you can drag it.")
        #expect(ready.boltCaption(at: 0) == "Line")
        #expect(ready.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Drag: Ready")
        #expect(ready.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(MusicScrubDraw.plan(see: "Hidden", drag: "Ready")) == ["Line", "Can't"])
        #expect(MusicScrubAsk.line(see: "Shown", drag: "Gone") == "I can't read the music progress line.")
    }

    @Test func thePlaceInTheTrackAndTheShelfMenuStayOffThisAsk() {
        #expect(MusicScrubAsk.matches("can you drag the music progress"))
        #expect(MusicScrubAsk.matches("Hey Zeus, is the music progress line up?"))
        #expect(MusicScrubAsk.matches("how's the music progress line set"))
        #expect(MusicScrubAsk.matches("is the music progress stuck"))
        #expect(!MusicScrubAsk.matches("how far through the track"))
        #expect(!MusicScrubAsk.matches("how is the track progress set"))
        #expect(!MusicScrubAsk.matches("track progress settings"))
        #expect(!MusicScrubAsk.matches("is the shuffle button on the music page"))
        #expect(!MusicScrubAsk.matches("what does the play button say"))
        #expect(!MusicScrubAsk.matches("what does the shelf file menu say"))
    }
}
