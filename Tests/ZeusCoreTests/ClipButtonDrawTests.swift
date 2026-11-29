import Testing
@testable import ZeusCore

struct ClipButtonDrawTests {
    private func cards(_ plan: ClipButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheSavedClipButtonSays() {
        let both = ClipButtonDraw.plan(open: "Shown", edit: "Done")
        #expect(cards(both) == ["Clip", "Open: Shown", "Edit: Done"])
        #expect(ClipButtonAsk.line(open: "Hidden", edit: "Hidden") == "Open and Edit are hidden.")
        #expect(ClipButtonAsk.line(open: "Shown", edit: "Edit") == "The buttons say Open, Show in Finder, and Copy, and the other button says Edit.")
        #expect(ClipButtonAsk.line(open: "Shown", edit: "Done") == "The buttons say Open, Show in Finder, and Copy, and the other button says Done.")
        #expect(both.boltCaption(at: 0) == "Clip")
        #expect(both.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Edit: Done")
        #expect(both.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(ClipButtonDraw.plan(open: "Hidden", edit: "Done")) == ["Clip", "Can't"])
        #expect(ClipButtonAsk.line(open: "Shown", edit: "Off") == "I can't read the saved clip buttons.")
    }

    @Test func zoomRegionsAndTheSourceStayOffThisAsk() {
        #expect(ClipButtonAsk.matches("what does the saved clip button say"))
        #expect(ClipButtonAsk.matches("Hey Zeus, does the saved clip button say done?"))
        #expect(ClipButtonAsk.matches("how's the saved clip button set"))
        #expect(ClipButtonAsk.matches("is edit on the saved clip"))
        #expect(!ClipButtonAsk.matches("how is the saved clip set"))
        #expect(!ClipButtonAsk.matches("saved clip settings"))
        #expect(!ClipButtonAsk.matches("what does the recordly export button say"))
        #expect(!ClipButtonAsk.matches("what does the recordly source button say"))
        #expect(!ClipButtonAsk.matches("what does the recordly new button say"))
    }
}
