import Testing
@testable import ZeusCore

struct SourceButtonDrawTests {
    private func cards(_ plan: SourceButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatThePolyglotSourceButtonSays() {
        let open = SourceButtonDraw.plan(row: "Dim", pick: "Mac audio")
        #expect(cards(open) == ["Feed", "Row: Dim", "Pick: Mac audio"])
        #expect(SourceButtonAsk.line(row: "Away", pick: "Away") == "The Polyglot source buttons are hidden.")
        #expect(SourceButtonAsk.line(row: "Ready", pick: "Microphone") == "The Microphone button is checked, and the source buttons can be pressed.")
        #expect(SourceButtonAsk.line(row: "Ready", pick: "Both") == "The Both button is checked, and the source buttons can be pressed.")
        #expect(SourceButtonAsk.line(row: "Dim", pick: "Mac audio") == "The Mac audio button is checked, and the source buttons are dim.")
        #expect(open.boltCaption(at: 0) == "Feed")
        #expect(open.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Pick: Mac audio")
        #expect(open.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(SourceButtonDraw.plan(row: "Away", pick: "Microphone")) == ["Feed", "Can't"])
        #expect(SourceButtonAsk.line(row: "Ready", pick: "Away") == "I can't read the polyglot source button.")
    }

    @Test func thePolyglotSetupAndTheMemoryResetStayOffThisAsk() {
        #expect(SourceButtonAsk.matches("what does the polyglot source button say"))
        #expect(SourceButtonAsk.matches("Hey Zeus, does the polyglot source button say microphone?"))
        #expect(SourceButtonAsk.matches("how's the polyglot source button set"))
        #expect(SourceButtonAsk.matches("does the polyglot source button say mac audio"))
        #expect(SourceButtonAsk.matches("is the polyglot source button dim"))
        #expect(!SourceButtonAsk.matches("how is polyglot set"))
        #expect(!SourceButtonAsk.matches("what does the polyglot start button say"))
        #expect(!SourceButtonAsk.matches("what does the polyglot banner button say"))
        #expect(!SourceButtonAsk.matches("what does the memory reset button say"))
        #expect(!SourceButtonAsk.matches("is the polyglot bar pinned"))
    }
}
