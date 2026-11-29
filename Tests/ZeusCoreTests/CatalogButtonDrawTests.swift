import Testing
@testable import ZeusCore

struct CatalogButtonDrawTests {
    private func cards(_ plan: CatalogButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheVoicePreviewButtonSays() {
        let both = CatalogButtonDraw.plan(list: "Load", hear: "Stop")
        #expect(cards(both) == ["Pick", "List: Load", "Hear: Stop"])
        #expect(CatalogButtonAsk.line(list: "Hidden", hear: "Hidden") == "Load voices is hidden, and the preview button is hidden.")
        #expect(CatalogButtonAsk.line(list: "Load", hear: "Preview") == "The button says Load voices, and a preview button says Preview.")
        #expect(CatalogButtonAsk.line(list: "Busy", hear: "Loading") == "Voices are loading, and a preview button says Loading.")
        #expect(CatalogButtonAsk.line(list: "Menu", hear: "Stop") == "The voice list is open, and a preview button says Stop.")
        #expect(both.boltCaption(at: 0) == "Pick")
        #expect(both.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Hear: Stop")
        #expect(both.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(CatalogButtonDraw.plan(list: "Gone", hear: "Preview")) == ["Pick", "Can't"])
        #expect(CatalogButtonAsk.line(list: "Load", hear: "Play") == "I can't read the voice preview button.")
    }

    @Test func theTestVoiceAndTheStickyStayOffThisAsk() {
        #expect(CatalogButtonAsk.matches("what does the voice preview button say"))
        #expect(CatalogButtonAsk.matches("Hey Zeus, does the voice preview button say stop?"))
        #expect(CatalogButtonAsk.matches("how's the voice preview button set"))
        #expect(CatalogButtonAsk.matches("does the voice page say load voices"))
        #expect(!CatalogButtonAsk.matches("what does the test voice button say"))
        #expect(!CatalogButtonAsk.matches("which cloud voices"))
        #expect(!CatalogButtonAsk.matches("how is kokoro set"))
        #expect(!CatalogButtonAsk.matches("what does the mac voice button say"))
        #expect(!CatalogButtonAsk.matches("what does the sticky button say"))
    }
}
