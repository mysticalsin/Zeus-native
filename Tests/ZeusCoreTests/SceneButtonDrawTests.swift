import Testing
@testable import ZeusCore

struct SceneButtonDrawTests {
    private func cards(_ plan: SceneButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheSceneSendButtonSays() {
        let both = SceneButtonDraw.plan(send: "Ready", snap: "Shown")
        #expect(cards(both) == ["Scene", "Send: Ready", "Snap: Shown"])
        #expect(SceneButtonAsk.line(send: "Hidden", snap: "Hidden") == "The visual explanation is not up, so the send button and Remove snapshot are hidden.")
        #expect(SceneButtonAsk.line(send: "Ready", snap: "Hidden") == "The send button is ready, and Remove snapshot is hidden.")
        #expect(SceneButtonAsk.line(send: "Ready", snap: "Shown") == "The send button is ready, and Remove snapshot is on the page.")
        #expect(SceneButtonAsk.line(send: "Dim", snap: "Hidden") == "The send button is dim, and Remove snapshot is hidden.")
        #expect(SceneButtonAsk.line(send: "Dim", snap: "Shown") == "The send button is dim, and Remove snapshot is on the page.")
        #expect(both.boltCaption(at: 0) == "Scene")
        #expect(both.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Snap: Shown")
        #expect(both.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(SceneButtonDraw.plan(send: "Hidden", snap: "Shown")) == ["Scene", "Can't"])
        #expect(SceneButtonAsk.line(send: "Ready", snap: "Off") == "I can't read the scene send button.")
    }

    @Test func undoAndTheUpdateButtonStayOffThisAsk() {
        #expect(SceneButtonAsk.matches("what does the scene send button say"))
        #expect(SceneButtonAsk.matches("Hey Zeus, is the scene send button dim?"))
        #expect(SceneButtonAsk.matches("how's the scene send button set"))
        #expect(SceneButtonAsk.matches("is remove snapshot on the visual explanation"))
        #expect(SceneButtonAsk.matches("is the scene send button ready"))
        #expect(!SceneButtonAsk.matches("what does the undo button say"))
        #expect(!SceneButtonAsk.matches("what does the session send button say"))
        #expect(!SceneButtonAsk.matches("is the session send button dim"))
        #expect(!SceneButtonAsk.matches("what does the update button say"))
        #expect(!SceneButtonAsk.matches("what does the explanation playback button say"))
        #expect(!SceneButtonAsk.matches("what does the license card button say"))
    }
}
