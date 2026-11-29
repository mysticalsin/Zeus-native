import Testing
@testable import ZeusCore

struct StickyButtonDrawTests {
    private func cards(_ plan: StickyButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheStickyButtonSays() {
        let both = StickyButtonDraw.plan(look: "Mixed", place: "Float")
        #expect(cards(both) == ["Stick", "Look: Mixed", "Place: Float"])
        #expect(StickyButtonAsk.line(look: "Away", place: "Away") == "No sticky is open, so Edit and Tuck are hidden.")
        #expect(StickyButtonAsk.line(look: "Edit", place: "Tuck") == "The button says Edit, and the other button says Tuck into screen edge.")
        #expect(StickyButtonAsk.line(look: "Preview", place: "Float") == "The button says Preview, and the other button says Float.")
        #expect(StickyButtonAsk.line(look: "Mixed", place: "Mixed") == "Edit and Preview are both on stickies, and Float and Tuck are both on stickies.")
        #expect(both.boltCaption(at: 0) == "Stick")
        #expect(both.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Place: Float")
        #expect(both.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(StickyButtonDraw.plan(look: "Edit", place: "Away")) == ["Stick", "Can't"])
        #expect(StickyButtonAsk.line(look: "Preview", place: "Away") == "I can't read the sticky buttons.")
    }

    @Test func savedStickiesAndTheMacVoiceStayOffThisAsk() {
        #expect(StickyButtonAsk.matches("what does the sticky button say"))
        #expect(StickyButtonAsk.matches("Hey Zeus, does the sticky button say preview?"))
        #expect(StickyButtonAsk.matches("how's the sticky button set"))
        #expect(StickyButtonAsk.matches("is tuck on a sticky"))
        #expect(!StickyButtonAsk.matches("how are stickies set"))
        #expect(!StickyButtonAsk.matches("is a sticky tucked away"))
        #expect(!StickyButtonAsk.matches("is make sticky on a chat message"))
        #expect(!StickyButtonAsk.matches("what does the mac voice button say"))
        #expect(!StickyButtonAsk.matches("what does the new chat start button say"))
    }
}
