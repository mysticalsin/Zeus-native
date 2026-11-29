import Testing
@testable import ZeusCore

struct RelateButtonDrawTests {
    private func cards(_ plan: RelateButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheRelatedPagesButtonSays() {
        let open = RelateButtonDraw.plan(link: "Ready", rows: "Shown")
        #expect(cards(open) == ["Relate", "Link: Ready", "Rows: Shown"])
        #expect(RelateButtonAsk.line(link: "Away", rows: "Away") == "The related pages buttons are hidden.")
        #expect(RelateButtonAsk.line(link: "Dim", rows: "Hidden") == "Explore connections\u{2026} is dim, and the related page buttons are hidden.")
        #expect(RelateButtonAsk.line(link: "Ready", rows: "Hidden") == "The button says Explore connections\u{2026}, and the related page buttons are hidden.")
        #expect(RelateButtonAsk.line(link: "Ready", rows: "Shown") == "The button says Explore connections\u{2026}, and the related page buttons are on the page.")
        #expect(open.boltCaption(at: 0) == "Relate")
        #expect(open.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Rows: Shown")
        #expect(open.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(RelateButtonDraw.plan(link: "Dim", rows: "Shown")) == ["Relate", "Can't"])
        #expect(RelateButtonAsk.line(link: "Ready", rows: "Away") == "I can't read the related pages button.")
    }

    @Test func theMemoryPageAndThePrompterScriptStayOffThisAsk() {
        #expect(RelateButtonAsk.matches("what does the related pages button say"))
        #expect(RelateButtonAsk.matches("Hey Zeus, does the related pages button say explore connections?"))
        #expect(RelateButtonAsk.matches("how's the related pages button set"))
        #expect(RelateButtonAsk.matches("is explore connections dim"))
        #expect(RelateButtonAsk.matches("are the related page buttons hidden"))
        #expect(!RelateButtonAsk.matches("what does the memory page button say"))
        #expect(!RelateButtonAsk.matches("what does the forget meeting button say"))
        #expect(!RelateButtonAsk.matches("what does the graph view button say"))
        #expect(!RelateButtonAsk.matches("what does the connection button say"))
        #expect(!RelateButtonAsk.matches("what does the prompter script button say"))
    }
}
