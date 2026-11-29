import Testing
@testable import ZeusCore

struct ModeButtonDrawTests {
    private func cards(_ plan: ModeButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whetherTheShuffleButtonIsOnTheMusicPage() {
        let dim = ModeButtonDraw.plan(mix: "Dim", again: "Ready")
        #expect(cards(dim) == ["Modes", "Mix: Dim", "Again: Ready"])
        #expect(ModeButtonAsk.line(mix: "Hidden", again: "Hidden") == "Shuffle and Repeat are not on the music page.")
        #expect(ModeButtonAsk.line(mix: "Ready", again: "Ready") == "Shuffle and Repeat are ready on the music page.")
        #expect(ModeButtonAsk.line(mix: "Dim", again: "Dim") == "Shuffle and Repeat are on the music page, and both are waiting to be read.")
        #expect(ModeButtonAsk.line(mix: "Dim", again: "Ready") == "Shuffle is waiting to be read, and Repeat is ready.")
        #expect(ModeButtonAsk.line(mix: "Ready", again: "Hidden") == "Shuffle is ready, and Repeat is not on the music page.")
        #expect(dim.boltCaption(at: 0) == "Modes")
        #expect(dim.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Again: Ready")
        #expect(dim.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(ModeButtonDraw.plan(mix: "Gone", again: "Ready")) == ["Modes", "Can't"])
        #expect(ModeButtonAsk.line(mix: "Ready", again: "Gone") == "I can't read the shuffle and repeat buttons.")
    }

    @Test func shuffleBeingOnAndThePlayButtonStayOffThisAsk() {
        #expect(ModeButtonAsk.matches("is the shuffle button on the music page"))
        #expect(ModeButtonAsk.matches("Hey Zeus, is the repeat button dim?"))
        #expect(ModeButtonAsk.matches("how's the music mode button set"))
        #expect(ModeButtonAsk.matches("is shuffle waiting to be read on the music page"))
        #expect(!ModeButtonAsk.matches("is shuffle on"))
        #expect(!ModeButtonAsk.matches("how is repeat set"))
        #expect(!ModeButtonAsk.matches("how is playback set"))
        #expect(!ModeButtonAsk.matches("music mode settings"))
        #expect(!ModeButtonAsk.matches("what does the play button say"))
        #expect(!ModeButtonAsk.matches("are skip buttons on the music card"))
        #expect(!ModeButtonAsk.matches("is the lyrics button drawn"))
        #expect(!ModeButtonAsk.matches("what does the prompter slides menu say"))
    }
}
