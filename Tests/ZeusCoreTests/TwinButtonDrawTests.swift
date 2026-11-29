import Testing
@testable import ZeusCore

struct TwinButtonDrawTests {
    private func cards(_ plan: TwinButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheExtraAgentButtonSays() {
        let open = TwinButtonDraw.plan(cursor: "Repair", gemini: "Connect")
        #expect(cards(open) == ["Twin", "Cursor: Repair", "Gemini: Connect"])
        #expect(TwinButtonAsk.line(cursor: "Away", gemini: "Away") == "The extra agent buttons are hidden.")
        #expect(TwinButtonAsk.line(cursor: "Repair", gemini: "Connect") == "The Cursor button says Repair, and the Gemini button says Connect. Check again is beside each.")
        #expect(TwinButtonAsk.line(cursor: "Busy", gemini: "Sign") == "The Cursor button is working, and the Gemini button says Sign in. Check again is beside each.")
        #expect(TwinButtonAsk.line(cursor: "Install", gemini: "Busy") == "The Cursor button says Install, and the Gemini button is working. Check again is beside each.")
        #expect(open.boltCaption(at: 0) == "Twin")
        #expect(open.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Gemini: Connect")
        #expect(open.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(TwinButtonDraw.plan(cursor: "Away", gemini: "Repair")) == ["Twin", "Can't"])
        #expect(TwinButtonAsk.line(cursor: "Connect", gemini: "Away") == "I can't read the extra agent button.")
    }

    @Test func claudeCodexAndOfferedAgentsStayOffThisAsk() {
        #expect(TwinButtonAsk.matches("what does the extra agent button say"))
        #expect(TwinButtonAsk.matches("Hey Zeus, does the cursor agent button say repair?"))
        #expect(TwinButtonAsk.matches("how's the extra agent button set"))
        #expect(TwinButtonAsk.matches("does the gemini agent button say connect"))
        #expect(TwinButtonAsk.matches("is the extra agent button working"))
        #expect(!TwinButtonAsk.matches("what does the agent connect button say"))
        #expect(!TwinButtonAsk.matches("which agents are offered"))
        #expect(!TwinButtonAsk.matches("what does the local model button say"))
        #expect(!TwinButtonAsk.matches("is cursor offered"))
    }
}
