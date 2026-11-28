import Testing
@testable import ZeusCore

struct YouButtonDrawTests {
    private func cards(_ plan: YouButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheAboutYouButtonSays() {
        let start = YouButtonDraw.plan(face: "Start", back: "Hidden")
        #expect(cards(start) == ["You", "Face: Start", "Back: Hidden"])
        #expect(YouButtonAsk.line(face: "Away", back: "Away") == "The about you buttons are hidden.")
        #expect(YouButtonAsk.line(face: "Start", back: "Hidden") == "The buttons say Not Now and Get Started, and Back is hidden.")
        #expect(YouButtonAsk.line(face: "Skip", back: "Shown") == "The button says Skip, and Back is beside it.")
        #expect(YouButtonAsk.line(face: "Go", back: "Shown") == "The button says Continue, and Back is beside it.")
        #expect(YouButtonAsk.line(face: "Dim", back: "Shown") == "Continue is dim, and Back is beside it.")
        #expect(YouButtonAsk.line(face: "Save", back: "Shown") == "The buttons say Don't Save and Save Note, and Back is beside it.")
        #expect(YouButtonAsk.line(face: "Soft", back: "Shown") == "Don't Save is beside Back, and Save Note is dim.")
        #expect(YouButtonAsk.line(face: "Done", back: "Hidden") == "The button says Done, and Back is hidden.")
        #expect(YouButtonAsk.line(face: "Filed", back: "Hidden") == "The buttons say Done and Show in Finder, and Back is hidden.")
        #expect(start.boltCaption(at: 0) == "You")
        #expect(start.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Back: Hidden")
        #expect(start.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(YouButtonDraw.plan(face: "Start", back: "Shown")) == ["You", "Can't"])
        #expect(YouButtonAsk.line(face: "Go", back: "Hidden") == "I can't read the about you button.")
    }

    @Test func theSavedNameAndTheJevButtonStayOffThisAsk() {
        #expect(YouButtonAsk.matches("what does the about you button say"))
        #expect(YouButtonAsk.matches("Hey Zeus, does the about you button say get started?"))
        #expect(YouButtonAsk.matches("how's the about you button set"))
        #expect(YouButtonAsk.matches("does the about you button say save note"))
        #expect(YouButtonAsk.matches("is the about you button hidden"))
        #expect(!YouButtonAsk.matches("has zeus been taught about you"))
        #expect(!YouButtonAsk.matches("about you settings"))
        #expect(!YouButtonAsk.matches("how is teach zeus set"))
        #expect(!YouButtonAsk.matches("is your name saved"))
        #expect(!YouButtonAsk.matches("what does the jev button say"))
    }
}
