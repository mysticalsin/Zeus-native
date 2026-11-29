import Testing
@testable import ZeusCore

struct TabButtonDrawTests {
    private func cards(_ plan: TabButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheTabMoveButtonSays() {
        let both = TabButtonDraw.plan(move: "Shown", wait: "Dim")
        #expect(cards(both) == ["Move", "Move: Shown", "Wait: Dim"])
        #expect(TabButtonAsk.line(move: "Away", wait: "Away") == "The tab move buttons are hidden.")
        #expect(TabButtonAsk.line(move: "Hidden", wait: "Ready") == "Move earlier and Move later are hidden, and a tab switch can be turned on.")
        #expect(TabButtonAsk.line(move: "Shown", wait: "Ready") == "The buttons say Move earlier and Move later, and a tab switch can be turned on.")
        #expect(TabButtonAsk.line(move: "Shown", wait: "Dim") == "The buttons say Move earlier and Move later, and a tab switch is dim.")
        #expect(both.boltCaption(at: 0) == "Move")
        #expect(both.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Wait: Dim")
        #expect(both.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(TabButtonDraw.plan(move: "Hidden", wait: "Dim")) == ["Move", "Can't"])
        #expect(TabButtonAsk.line(move: "Hidden", wait: "Dim") == "I can't read the tab move button.")
    }

    @Test func theTabListAndTheAssignButtonStayOffThisAsk() {
        #expect(TabButtonAsk.matches("what does the tab move button say"))
        #expect(TabButtonAsk.matches("Hey Zeus, is move earlier on a top bar tab?"))
        #expect(TabButtonAsk.matches("how's the tab move button set"))
        #expect(TabButtonAsk.matches("is a top bar tab switch dim"))
        #expect(TabButtonAsk.matches("is the tab move button hidden"))
        #expect(!TabButtonAsk.matches("which tabs are on"))
        #expect(!TabButtonAsk.matches("how is the top bar"))
        #expect(!TabButtonAsk.matches("top bar tabs"))
        #expect(!TabButtonAsk.matches("what does the assign button say"))
        #expect(!TabButtonAsk.matches("what does the add event button say"))
    }
}
