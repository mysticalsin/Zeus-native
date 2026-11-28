import Testing
@testable import ZeusCore

struct NoteButtonDrawTests {
    private func cards(_ plan: NoteButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheNewStickyButtonSays() {
        let both = NoteButtonDraw.plan(page: "Shown", note: "Shown")
        #expect(cards(both) == ["Note", "Page: Shown", "Note: Shown"])
        #expect(NoteButtonAsk.line(page: "Hidden", note: "Hidden") == "New sticky is hidden in Settings, and it is hidden on a note.")
        #expect(NoteButtonAsk.line(page: "Shown", note: "Hidden") == "The settings button says New sticky, and it is hidden on a note.")
        #expect(NoteButtonAsk.line(page: "Hidden", note: "Shown") == "New sticky is hidden in Settings, and the note says New sticky, Delete, and Save to brain.")
        #expect(NoteButtonAsk.line(page: "Shown", note: "Shown") == "The settings button says New sticky, and the note says New sticky, Delete, and Save to brain.")
        #expect(both.boltCaption(at: 0) == "Note")
        #expect(both.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Note: Shown")
        #expect(both.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(NoteButtonDraw.plan(page: "Away", note: "Shown")) == ["Note", "Can't"])
        #expect(NoteButtonAsk.line(page: "Away", note: "Hidden") == "I can't read the new sticky button.")
    }

    @Test func theStickyEditAndThePrompterSizeStayOffThisAsk() {
        #expect(NoteButtonAsk.matches("what does the new sticky button say"))
        #expect(NoteButtonAsk.matches("Hey Zeus, does the new sticky button say new sticky?"))
        #expect(NoteButtonAsk.matches("how's the new sticky button set"))
        #expect(NoteButtonAsk.matches("is delete on an open sticky"))
        #expect(NoteButtonAsk.matches("is the new sticky button hidden"))
        #expect(!NoteButtonAsk.matches("what does the sticky button say"))
        #expect(!NoteButtonAsk.matches("does the sticky button say float"))
        #expect(!NoteButtonAsk.matches("is tuck on a sticky"))
        #expect(!NoteButtonAsk.matches("what does the prompter size button say"))
    }
}
