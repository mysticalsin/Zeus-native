import Testing
@testable import ZeusCore

struct MusicButtonsDrawTests {
    private func cards(_ plan: MusicButtonsDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatThePlayButtonSaysAndWhichSkipButtonsAreDrawn() {
        let paused = MusicButtonsDraw.plan(play: "Pause", skip: "Both")
        #expect(cards(paused) == ["Buttons", "Play: Pause", "Skip: Both"])
        #expect(MusicButtonsAsk.line(play: "Pause", skip: "Both") == "The music button says Pause, and both skip buttons are on the card.")
        #expect(paused.boltCaption(at: 0) == "Buttons")
        #expect(paused.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Skip: Both")
        #expect(paused.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(MusicButtonsAsk.line(play: "Play", skip: "Both") == "The music button says Play, and both skip buttons are on the card.")
        #expect(MusicButtonsAsk.line(play: "Play", skip: "Next") == "The music button says Play, and only the next button is on the card.")
        #expect(MusicButtonsAsk.line(play: "Pause", skip: "Back") == "The music button says Pause, and only the previous button is on the card.")
        #expect(MusicButtonsAsk.line(play: "Play", skip: "None") == "The music button says Play, and no skip buttons are on the card.")
        #expect(MusicButtonsAsk.line(play: "Pause", skip: "None") == "The music button says Pause, and no skip buttons are on the card.")
        #expect(cards(MusicButtonsDraw.plan(play: "Stop", skip: "Both")) == ["Buttons", "Can't"])
        #expect(MusicButtonsAsk.line(play: "Play", skip: "All") == "I can't read the music buttons.")
    }

    @Test func theTrackNameStaysOffThisAsk() {
        #expect(MusicButtonsAsk.matches("what does the play button say"))
        #expect(MusicButtonsAsk.matches("Hey Zeus, are skip buttons on the music card?"))
        #expect(MusicButtonsAsk.matches("how's the music button row set"))
        #expect(MusicButtonsAsk.matches("is the play button ready to pause"))
        #expect(!MusicButtonsAsk.matches("what is playing"))
        #expect(!MusicButtonsAsk.matches("is shuffle on"))
        #expect(!MusicButtonsAsk.matches("how far through the track"))
        #expect(!MusicButtonsAsk.matches("are lyrics showing"))
        #expect(!MusicButtonsAsk.matches("what does the focus ring say"))
        #expect(!MusicButtonsAsk.matches("is today a busy day"))
    }
}
