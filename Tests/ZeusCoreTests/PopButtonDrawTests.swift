import Testing
@testable import ZeusCore

struct PopButtonDrawTests {
    private func cards(_ plan: PopButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheClaudePanelButtonSays() {
        let open = PopButtonDraw.plan(gate: "Ask", code: "Disconnect")
        #expect(cards(open) == ["Pop", "Gate: Ask", "Code: Disconnect"])
        #expect(PopButtonAsk.line(gate: "Away", code: "Away") == "The menu panel is closed, so Turn On and Connect Claude Code are hidden.")
        #expect(PopButtonAsk.line(gate: "Ask", code: "Connect") == "A permission button says Turn On. The button says Connect Claude Code.")
        #expect(PopButtonAsk.line(gate: "Ask", code: "Disconnect") == "A permission button says Turn On. The button says Disconnect.")
        #expect(PopButtonAsk.line(gate: "Clear", code: "Connect") == "Turn On is hidden. The button says Connect Claude Code.")
        #expect(PopButtonAsk.line(gate: "Clear", code: "Disconnect") == "Turn On is hidden. The button says Disconnect.")
        #expect(open.boltCaption(at: 0) == "Pop")
        #expect(open.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Code: Disconnect")
        #expect(open.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(PopButtonDraw.plan(gate: "Away", code: "Connect")) == ["Pop", "Can't"])
        #expect(PopButtonAsk.line(gate: "Ask", code: "Away") == "I can't read the claude panel button.")
    }

    @Test func theChromeRowAndAgentCardStayOffThisAsk() {
        #expect(PopButtonAsk.matches("what does the claude panel button say"))
        #expect(PopButtonAsk.matches("Hey Zeus, does the claude panel button say connect?"))
        #expect(PopButtonAsk.matches("how's the claude panel button set"))
        #expect(PopButtonAsk.matches("does a permission button say turn on"))
        #expect(PopButtonAsk.matches("is the claude panel button hidden"))
        #expect(!PopButtonAsk.matches("what does the panel chrome button say"))
        #expect(!PopButtonAsk.matches("does the panel say finish setup"))
        #expect(!PopButtonAsk.matches("what does the agent connect button say"))
        #expect(!PopButtonAsk.matches("does the claude agent button say install"))
        #expect(!PopButtonAsk.matches("what does the validate button say"))
        #expect(!PopButtonAsk.matches("what does the restart button say"))
    }
}
