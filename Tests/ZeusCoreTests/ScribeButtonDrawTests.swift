import Testing
@testable import ZeusCore

struct ScribeButtonDrawTests {
    private func cards(_ plan: ScribeButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheScribeNoticeButtonSays() {
        let ask = ScribeButtonDraw.plan(face: "Up", act: "Ask", more: "Waiting")
        #expect(cards(ask) == ["Buttons", "Face: Up", "Act: Ask", "More: Waiting"])
        #expect(ScribeButtonAsk.line(face: "Clear", act: "Hidden", more: "Hidden") == "Scribe has no storage notice, so those buttons are hidden.")
        #expect(ScribeButtonAsk.line(face: "Up", act: "Save", more: "Only") == "The notice says Retry save and Discard meeting.")
        #expect(ScribeButtonAsk.line(face: "Up", act: "Ask", more: "Waiting") == "The notice says Keep meeting and Discard meeting, and another notice is waiting.")
        #expect(ScribeButtonAsk.line(face: "Up", act: "Retry", more: "Only") == "The notice says Try again and Dismiss.")
        #expect(ScribeButtonAsk.line(face: "Up", act: "Close", more: "Waiting") == "The notice says Dismiss, and another notice is waiting.")
        #expect(ask.boltCaption(at: 0) == "Buttons")
        #expect(ask.boltCaption(at: ExplainBeatSchedule.gap * 3 + 0.001) == "More: Waiting")
        #expect(ask.guideBolt(at: ExplainBeatSchedule.gap * 3 + 0.001) == TalkDraw.Point(x: 920, y: 320))
        #expect(cards(ScribeButtonDraw.plan(face: "Clear", act: "Close", more: "Hidden")) == ["Buttons", "Can't"])
        #expect(cards(ScribeButtonDraw.plan(face: "Up", act: "Hidden", more: "Only")) == ["Buttons", "Can't"])
        #expect(ScribeButtonAsk.line(face: "Up", act: "Save", more: "Hidden") == "I can't read the Scribe notice buttons.")
    }

    @Test func theNoticeKindAndThePrompterStayOffThisAsk() {
        #expect(ScribeButtonAsk.matches("what does the scribe notice button say"))
        #expect(ScribeButtonAsk.matches("Hey Zeus, is dismiss on the scribe notice?"))
        #expect(ScribeButtonAsk.matches("how's the scribe notice button set"))
        #expect(ScribeButtonAsk.matches("does the scribe notice say keep meeting"))
        #expect(!ScribeButtonAsk.matches("does scribe have a storage notice"))
        #expect(!ScribeButtonAsk.matches("is scribe asking before a discard"))
        #expect(!ScribeButtonAsk.matches("is a scribe meeting unsaved"))
        #expect(!ScribeButtonAsk.matches("how many scribe notices are waiting"))
        #expect(!ScribeButtonAsk.matches("what does the prompter pause button say"))
        #expect(!ScribeButtonAsk.matches("what does the done to-do button say"))
    }
}
