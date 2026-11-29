import Testing
@testable import ZeusCore

struct KokoroButtonDrawTests {
    private func cards(_ plan: KokoroButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheKokoroButtonSays() {
        let open = KokoroButtonDraw.plan(row: "Ready", menu: "Shown")
        #expect(cards(open) == ["Booth", "Row: Ready", "Menu: Shown"])
        #expect(KokoroButtonAsk.line(row: "Away", menu: "Away") == "The Kokoro button is hidden.")
        #expect(KokoroButtonAsk.line(row: "Set", menu: "Hidden") == "The button says Set up Kokoro. The Kokoro voice menu is hidden.")
        #expect(KokoroButtonAsk.line(row: "Wait", menu: "Hidden") == "Set up Kokoro is hidden. The Kokoro voice menu is hidden.")
        #expect(KokoroButtonAsk.line(row: "Ready", menu: "Shown") == "Set up Kokoro is hidden. The Kokoro voice menu is on the page.")
        #expect(open.boltCaption(at: 0) == "Booth")
        #expect(open.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Menu: Shown")
        #expect(open.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(KokoroButtonDraw.plan(row: "Set", menu: "Shown")) == ["Booth", "Can't"])
        #expect(KokoroButtonAsk.line(row: "Ready", menu: "Hidden") == "I can't read the Kokoro button.")
    }

    @Test func theKokoroSetupAndTheEndpointTestStayOffThisAsk() {
        #expect(KokoroButtonAsk.matches("what does the kokoro button say"))
        #expect(KokoroButtonAsk.matches("Hey Zeus, does the kokoro button say set up kokoro?"))
        #expect(KokoroButtonAsk.matches("how's the kokoro button set"))
        #expect(KokoroButtonAsk.matches("is the kokoro voice menu hidden"))
        #expect(KokoroButtonAsk.matches("is set up kokoro hidden"))
        #expect(!KokoroButtonAsk.matches("how is kokoro set"))
        #expect(!KokoroButtonAsk.matches("is kokoro ready"))
        #expect(!KokoroButtonAsk.matches("is kokoro set up"))
        #expect(!KokoroButtonAsk.matches("which kokoro voice is chosen"))
        #expect(!KokoroButtonAsk.matches("what does the endpoint test button say"))
    }
}
