import Testing
@testable import ZeusCore

struct NotesButtonDrawTests {
    private func cards(_ plan: NotesButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheTakeNotesButtonSays() {
        let both = NotesButtonDraw.plan(notes: "Shown", mic: "Shown")
        #expect(cards(both) == ["Notes", "Take notes: Shown", "Microphone: Shown"])
        #expect(NotesButtonAsk.line(notes: "Hidden", mic: "Hidden") == "Take notes is hidden, and Open Microphone settings is hidden.")
        #expect(NotesButtonAsk.line(notes: "Shown", mic: "Hidden") == "The button says Take notes, and Open Microphone settings is hidden.")
        #expect(NotesButtonAsk.line(notes: "Hidden", mic: "Shown") == "Take notes is hidden, and the button says Open Microphone settings.")
        #expect(NotesButtonAsk.line(notes: "Shown", mic: "Shown") == "The button says Take notes, and the button says Open Microphone settings.")
        #expect(both.boltCaption(at: 0) == "Notes")
        #expect(both.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Microphone: Shown")
        #expect(both.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(NotesButtonDraw.plan(notes: "Open", mic: "Shown")) == ["Notes", "Can't"])
        #expect(NotesButtonAsk.line(notes: "Shown", mic: "Off") == "I can't read the take notes button.")
    }

    @Test func theUpNextCardAndTheConfirmButtonsStayOffThisAsk() {
        #expect(NotesButtonAsk.matches("what does the take notes button say"))
        #expect(NotesButtonAsk.matches("Hey Zeus, is take notes on the scribe page?"))
        #expect(NotesButtonAsk.matches("how's the take notes button set"))
        #expect(NotesButtonAsk.matches("does the scribe page say open microphone settings"))
        #expect(NotesButtonAsk.matches("is the take notes button hidden"))
        #expect(!NotesButtonAsk.matches("is a meeting waiting on scribe"))
        #expect(!NotesButtonAsk.matches("how is scribe set"))
        #expect(!NotesButtonAsk.matches("scribe settings"))
        #expect(!NotesButtonAsk.matches("what does the confirm button say"))
        #expect(!NotesButtonAsk.matches("what does the meeting card button say"))
        #expect(!NotesButtonAsk.matches("what does the microphone allow button say"))
    }
}
