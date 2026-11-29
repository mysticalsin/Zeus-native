import Testing
@testable import ZeusCore

struct FolderButtonDrawTests {
    private func cards(_ plan: FolderButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheResearchButtonSays() {
        let both = FolderButtonDraw.plan(save: "Both", allow: "Shown")
        #expect(cards(both) == ["Folder", "Save: Both", "Allow: Shown"])
        #expect(FolderButtonAsk.line(save: "Only", allow: "Hidden") == "The button says Choose, and Default is hidden, and Allow is hidden.")
        #expect(FolderButtonAsk.line(save: "Both", allow: "Hidden") == "The buttons say Choose and Default, and Allow is hidden.")
        #expect(FolderButtonAsk.line(save: "Only", allow: "Shown") == "The button says Choose, and Default is hidden, and Allow is on the Scribe card.")
        #expect(both.boltCaption(at: 0) == "Folder")
        #expect(both.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Allow: Shown")
        #expect(both.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(FolderButtonDraw.plan(save: "Gone", allow: "Hidden")) == ["Folder", "Can't"])
        #expect(FolderButtonAsk.line(save: "Both", allow: "Off") == "I can't read the research button.")
    }

    @Test func researchDepthAndTheEqualiserStayOffThisAsk() {
        #expect(FolderButtonAsk.matches("what does the research button say"))
        #expect(FolderButtonAsk.matches("Hey Zeus, does the research button say default?"))
        #expect(FolderButtonAsk.matches("how's the research button set"))
        #expect(FolderButtonAsk.matches("is allow on the scribe card"))
        #expect(!FolderButtonAsk.matches("how is research set"))
        #expect(!FolderButtonAsk.matches("where is research saved"))
        #expect(!FolderButtonAsk.matches("how is scribe set"))
        #expect(!FolderButtonAsk.matches("what does the equaliser row button say"))
        #expect(!FolderButtonAsk.matches("what does the meeting end button say"))
    }
}
