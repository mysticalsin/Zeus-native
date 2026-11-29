import Testing
@testable import ZeusCore

struct RestartButtonDrawTests {
    private func cards(_ plan: RestartButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheRestartButtonSays() {
        let open = RestartButtonDraw.plan(see: "Here", link: "Down")
        #expect(cards(open) == ["Boot", "See: Here", "Link: Down"])
        #expect(RestartButtonAsk.line(see: "Away", link: "Away") == "The restart button is hidden.")
        #expect(RestartButtonAsk.line(see: "Here", link: "Up") == "The button says Restart. The local connection is up.")
        #expect(RestartButtonAsk.line(see: "Here", link: "Down") == "The button says Restart. The local connection is offline.")
        #expect(open.boltCaption(at: 0) == "Boot")
        #expect(open.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Link: Down")
        #expect(open.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(RestartButtonDraw.plan(see: "Away", link: "Up")) == ["Boot", "Can't"])
        #expect(RestartButtonAsk.line(see: "Here", link: "Away") == "I can't read the restart button.")
    }

    @Test func theSystemAudioAndRestartZeusStayOffThisAsk() {
        #expect(RestartButtonAsk.matches("what does the restart button say"))
        #expect(RestartButtonAsk.matches("Hey Zeus, does the restart button say restart?"))
        #expect(RestartButtonAsk.matches("how's the restart button set"))
        #expect(RestartButtonAsk.matches("is the local connection offline"))
        #expect(RestartButtonAsk.matches("is the restart button hidden"))
        #expect(!RestartButtonAsk.matches("what does the system audio button say"))
        #expect(!RestartButtonAsk.matches("does the permission page say restart zeus"))
        #expect(!RestartButtonAsk.matches("what does the dictation copy button say"))
        #expect(!RestartButtonAsk.matches("is system audio allowed"))
        #expect(!RestartButtonAsk.matches("how is the waves set"))
    }
}
