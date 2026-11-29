import Testing
@testable import ZeusCore

struct TrackPlaceDrawTests {
    private func cards(_ plan: TrackPlaceDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func howFarThroughTheTrack() {
        let empty = TrackPlaceDraw.plan(play: "None", through: "Hidden")
        #expect(cards(empty) == ["Place", "Play: None", "Through: Hidden"])
        #expect(TrackPlaceAsk.line(play: "None", through: "Hidden") == "Nothing is playing.")
        #expect(empty.boltCaption(at: 0) == "Place")
        #expect(empty.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Through: Hidden")
        #expect(empty.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(TrackPlaceAsk.line(play: "Playing", through: "Hidden") == "A track is playing, and its length is unknown.")
        #expect(TrackPlaceAsk.line(play: "Paused", through: "Hidden") == "A track is paused, and its length is unknown.")
        #expect(TrackPlaceAsk.line(play: "Playing", through: "0") == "A track is playing, at the start.")
        #expect(TrackPlaceAsk.line(play: "Playing", through: "1") == "A track is playing, 1 percent through.")
        #expect(TrackPlaceAsk.line(play: "Playing", through: "40") == "A track is playing, 40 percent through.")
        #expect(TrackPlaceAsk.line(play: "Paused", through: "100") == "A track is paused, at the end.")
        #expect(cards(TrackPlaceDraw.plan(play: "None", through: "40")) == ["Place", "Can't"])
        #expect(TrackPlaceAsk.line(play: "Playing", through: "101") == "I can't read how far the track has gone.")
    }

    @Test func theTrackTitleStaysOffThisAsk() {
        #expect(TrackPlaceAsk.matches("how far through the track"))
        #expect(TrackPlaceAsk.matches("Hey Zeus, is the track paused?"))
        #expect(TrackPlaceAsk.matches("how far is the song"))
        #expect(!TrackPlaceAsk.matches("what is playing"))
        #expect(!TrackPlaceAsk.matches("is shuffle on"))
        #expect(!TrackPlaceAsk.matches("are lyrics showing"))
        #expect(!TrackPlaceAsk.matches("is a session reply open"))
        #expect(!TrackPlaceAsk.matches("is downloads access allowed"))
    }
}
