import Testing
@testable import ZeusCore

struct DeskButtonDrawTests {
    private func cards(_ plan: DeskButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheAppRowButtonSays() {
        let open = DeskButtonDraw.plan(chat: "Open", grok: "Install")
        #expect(cards(open) == ["Desk", "Chat: Open", "Grok: Install"])
        #expect(DeskButtonAsk.line(chat: "Away", grok: "Away") == "The app row buttons are hidden.")
        #expect(DeskButtonAsk.line(chat: "Install", grok: "Open") == "The ChatGPT button says Install, and the Grok Bot button says Open. Check again is beside each.")
        #expect(DeskButtonAsk.line(chat: "Busy", grok: "Install") == "The ChatGPT button is working, and the Grok Bot button says Install. Check again is beside each.")
        #expect(DeskButtonAsk.line(chat: "Open", grok: "Busy") == "The ChatGPT button says Open, and the Grok Bot button is working. Check again is beside each.")
        #expect(open.boltCaption(at: 0) == "Desk")
        #expect(open.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Grok: Install")
        #expect(open.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(DeskButtonDraw.plan(chat: "Away", grok: "Open")) == ["Desk", "Can't"])
        #expect(DeskButtonAsk.line(chat: "Open", grok: "Away") == "I can't read the app row button.")
    }

    @Test func theAgentConnectAndTheExportChipStayOffThisAsk() {
        #expect(DeskButtonAsk.matches("what does the app row button say"))
        #expect(DeskButtonAsk.matches("Hey Zeus, does the chatgpt button say install?"))
        #expect(DeskButtonAsk.matches("how's the app row button set"))
        #expect(DeskButtonAsk.matches("does the grok button say open"))
        #expect(DeskButtonAsk.matches("is the app row button working"))
        #expect(!DeskButtonAsk.matches("what does the agent connect button say"))
        #expect(!DeskButtonAsk.matches("what does the export chip say"))
        #expect(!DeskButtonAsk.matches("which agents are offered"))
        #expect(!DeskButtonAsk.matches("what does the connection button say"))
    }
}
