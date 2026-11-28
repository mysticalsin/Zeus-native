import Testing
@testable import ZeusCore

struct InstallButtonDrawTests {
    private func cards(_ plan: InstallButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheInstallRowButtonSays() {
        let open = InstallButtonDraw.plan(copy: "Shown", docs: "Shown")
        #expect(cards(open) == ["Install", "Copy: Shown", "Docs: Shown"])
        #expect(InstallButtonAsk.line(copy: "Away", docs: "Away") == "The install row buttons are hidden.")
        #expect(InstallButtonAsk.line(copy: "Hidden", docs: "Hidden") == "The install row is closed, so Copy and Docs are hidden.")
        #expect(InstallButtonAsk.line(copy: "Hidden", docs: "Shown") == "Copy is hidden, and the button says Docs.")
        #expect(InstallButtonAsk.line(copy: "Shown", docs: "Shown") == "The button says Copy, and the button says Docs.")
        #expect(open.boltCaption(at: 0) == "Install")
        #expect(open.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Docs: Shown")
        #expect(open.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(InstallButtonDraw.plan(copy: "Shown", docs: "Hidden")) == ["Install", "Can't"])
        #expect(InstallButtonAsk.line(copy: "Shown", docs: "Hidden") == "I can't read the install row button.")
    }

    @Test func connectAndSaveKeyStayOffThisAsk() {
        #expect(InstallButtonAsk.matches("what does the install row button say"))
        #expect(InstallButtonAsk.matches("Hey Zeus, does the install row button say copy?"))
        #expect(InstallButtonAsk.matches("how's the install row button set"))
        #expect(InstallButtonAsk.matches("does the install row button say docs"))
        #expect(InstallButtonAsk.matches("is the install row button hidden"))
        #expect(!InstallButtonAsk.matches("what does the any llm button say"))
        #expect(!InstallButtonAsk.matches("what does the connection button say"))
        #expect(!InstallButtonAsk.matches("how is any llm set"))
        #expect(!InstallButtonAsk.matches("what does the graph view button say"))
    }
}
