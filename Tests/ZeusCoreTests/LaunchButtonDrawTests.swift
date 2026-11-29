import Testing
@testable import ZeusCore

struct LaunchButtonDrawTests {
    private func cards(_ plan: LaunchButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheNewChatStartButtonSays() {
        let busy = LaunchButtonDraw.plan(start: "Busy", gate: "Hidden")
        #expect(cards(busy) == ["Launch", "Start: Busy", "Gate: Hidden"])
        #expect(LaunchButtonAsk.line(start: "Hidden", gate: "Hidden") == "The new chat start button is hidden, and Allow once is hidden.")
        #expect(LaunchButtonAsk.line(start: "Hidden", gate: "Shown") == "The new chat start button is hidden, and the button says Allow once.")
        #expect(LaunchButtonAsk.line(start: "Ready", gate: "Hidden") == "The button says Start, and Allow once is hidden.")
        #expect(LaunchButtonAsk.line(start: "Dim", gate: "Hidden") == "The button says Start, and it is dim, and Allow once is hidden.")
        #expect(LaunchButtonAsk.line(start: "Busy", gate: "Hidden") == "The button says Starting\u{2026}, and Allow once is hidden.")
        #expect(busy.boltCaption(at: 0) == "Launch")
        #expect(busy.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Gate: Hidden")
        #expect(busy.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(LaunchButtonDraw.plan(start: "Ready", gate: "Shown")) == ["Launch", "Can't"])
        #expect(LaunchButtonAsk.line(start: "Busy", gate: "Shown") == "I can't read the new chat start button.")
    }

    @Test func theFormAndTheSessionSendStayOffThisAsk() {
        #expect(LaunchButtonAsk.matches("what does the new chat start button say"))
        #expect(LaunchButtonAsk.matches("Hey Zeus, does the new chat start button say starting?"))
        #expect(LaunchButtonAsk.matches("how's the new chat start button set"))
        #expect(LaunchButtonAsk.matches("is allow once on the chat page"))
        #expect(!LaunchButtonAsk.matches("how is the new chat form set"))
        #expect(!LaunchButtonAsk.matches("is a new chat open"))
        #expect(!LaunchButtonAsk.matches("what does the session send button say"))
        #expect(!LaunchButtonAsk.matches("what does the enroll button say"))
        #expect(!LaunchButtonAsk.matches("what does the explanation playback button say"))
    }
}
