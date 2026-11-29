import Testing
@testable import ZeusCore

struct KeepButtonDrawTests {
    private func cards(_ plan: KeepButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheKeepSavedButtonSays() {
        let asking = KeepButtonDraw.plan(keep: "Shown", retry: "Hidden")
        #expect(cards(asking) == ["Keep", "Keep: Shown", "Retry: Hidden"])
        #expect(KeepButtonAsk.line(keep: "Away", retry: "Away") == "Recordly is not in the editor, so Keep saved and Retry save are hidden.")
        #expect(KeepButtonAsk.line(keep: "Hidden", retry: "Hidden") == "Keep saved is hidden, and Retry save is hidden.")
        #expect(KeepButtonAsk.line(keep: "Hidden", retry: "Shown") == "Keep saved is hidden, and the button says Retry save.")
        #expect(KeepButtonAsk.line(keep: "Shown", retry: "Hidden") == "The buttons say Keep saved, Cancel, Discard recording, and Discard and delete file. Retry save is hidden.")
        #expect(asking.boltCaption(at: 0) == "Keep")
        #expect(asking.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Retry: Hidden")
        #expect(asking.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(KeepButtonDraw.plan(keep: "Shown", retry: "Shown")) == ["Keep", "Can't"])
        #expect(KeepButtonAsk.line(keep: "Shown", retry: "Shown") == "I can't read the keep saved button.")
    }

    @Test func theNewButtonAndTheTeachButtonStayOffThisAsk() {
        #expect(KeepButtonAsk.matches("what does the keep saved button say"))
        #expect(KeepButtonAsk.matches("Hey Zeus, is discard recording on the recordly editor?"))
        #expect(KeepButtonAsk.matches("how's the keep saved button set"))
        #expect(KeepButtonAsk.matches("is retry save on the recordly editor"))
        #expect(KeepButtonAsk.matches("is the keep saved button hidden"))
        #expect(!KeepButtonAsk.matches("what does the recordly new button say"))
        #expect(!KeepButtonAsk.matches("is recordly asking before a new recording"))
        #expect(!KeepButtonAsk.matches("is the recordly new button dim"))
        #expect(!KeepButtonAsk.matches("what does the teach button say"))
        #expect(!KeepButtonAsk.matches("what does the explanation prompt button say"))
    }
}
