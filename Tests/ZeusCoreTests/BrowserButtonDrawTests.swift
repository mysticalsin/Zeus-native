import Testing
@testable import ZeusCore

struct BrowserButtonDrawTests {
    private func cards(_ plan: BrowserButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheSeparateBrowserButtonSays() {
        let dim = BrowserButtonDraw.plan(see: "Here", face: "Dim")
        #expect(cards(dim) == ["Browser", "See: Here", "Face: Dim"])
        #expect(BrowserButtonAsk.line(see: "Away", face: "Hidden") == "The separate browser button is hidden.")
        #expect(BrowserButtonAsk.line(see: "Here", face: "Setup") == "The separate browser button says Set up.")
        #expect(BrowserButtonAsk.line(see: "Here", face: "Dim") == "The separate browser button says Set up, and it is dim.")
        #expect(BrowserButtonAsk.line(see: "Here", face: "Again") == "The separate browser button says Check again.")
        #expect(dim.boltCaption(at: 0) == "Browser")
        #expect(dim.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Face: Dim")
        #expect(dim.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(BrowserButtonDraw.plan(see: "Away", face: "Again")) == ["Browser", "Can't"])
        #expect(BrowserButtonAsk.line(see: "Here", face: "Gone") == "I can't read the separate browser button.")
    }

    @Test func theToolListAndTheVoiceDesignStayOffThisAsk() {
        #expect(BrowserButtonAsk.matches("what does the separate browser button say"))
        #expect(BrowserButtonAsk.matches("Hey Zeus, does the separate browser button say set up?"))
        #expect(BrowserButtonAsk.matches("how's the separate browser button set"))
        #expect(BrowserButtonAsk.matches("is the separate browser button dim"))
        #expect(!BrowserButtonAsk.matches("how is the separate browser set"))
        #expect(!BrowserButtonAsk.matches("is uv ready"))
        #expect(!BrowserButtonAsk.matches("which browser does the agent use"))
        #expect(!BrowserButtonAsk.matches("what does the voice design button say"))
        #expect(!BrowserButtonAsk.matches("separate browser settings"))
    }
}
