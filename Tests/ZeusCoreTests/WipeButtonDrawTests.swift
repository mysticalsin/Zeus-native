import Testing
@testable import ZeusCore

struct WipeButtonDrawTests {
    private func cards(_ plan: WipeButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheSavedVoiceButtonSays() {
        let ready = WipeButtonDraw.plan(wipe: "Ready", keep: "Hidden")
        #expect(cards(ready) == ["Saved", "Wipe: Ready", "Keep: Hidden"])
        #expect(WipeButtonAsk.line(wipe: "Away", keep: "Away") == "The saved voice buttons are hidden.")
        #expect(WipeButtonAsk.line(wipe: "Dim", keep: "Hidden") == "Delete all is dim, Keep is hidden, and no saved voice says Delete.")
        #expect(WipeButtonAsk.line(wipe: "Ready", keep: "Hidden") == "The button says Delete all, each saved voice says Delete, and Keep is hidden.")
        #expect(WipeButtonAsk.line(wipe: "Again", keep: "Shown") == "The buttons say Delete all and Keep, and each saved voice says Delete.")
        #expect(ready.boltCaption(at: 0) == "Saved")
        #expect(ready.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Keep: Hidden")
        #expect(ready.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(WipeButtonDraw.plan(wipe: "Dim", keep: "Shown")) == ["Saved", "Can't"])
        #expect(WipeButtonAsk.line(wipe: "Ready", keep: "Shown") == "I can't read the saved voice button.")
    }

    @Test func theSpeakerModelAndTheKeepAwakeButtonStayOffThisAsk() {
        #expect(WipeButtonAsk.matches("what does the saved voice button say"))
        #expect(WipeButtonAsk.matches("Hey Zeus, does the saved voice button say delete all?"))
        #expect(WipeButtonAsk.matches("how's the saved voice button set"))
        #expect(WipeButtonAsk.matches("is keep on the saved voices"))
        #expect(WipeButtonAsk.matches("is the saved voice button hidden"))
        #expect(!WipeButtonAsk.matches("what does the speaker model button say"))
        #expect(!WipeButtonAsk.matches("how is speaker recognition set"))
        #expect(!WipeButtonAsk.matches("what does the keep awake button say"))
        #expect(!WipeButtonAsk.matches("what does the keep saved button say"))
    }
}
