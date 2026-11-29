import Testing
@testable import ZeusCore

struct DictationChipDrawTests {
    private func cards(_ plan: DictationChipDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whetherTheDictationChipRewrites() {
        let custom = DictationChipDraw.plan(kind: "Custom", work: "Rewrite")
        #expect(cards(custom) == ["Chip", "Kind: Custom", "Work: Rewrite"])
        #expect(DictationChipAsk.line(kind: "Built", work: "Plain") == "The dictation chip is a built-in mode, and it stays on this Mac.")
        #expect(DictationChipAsk.line(kind: "Built", work: "Rewrite") == "The dictation chip is a built-in mode, and it rewrites with a plan.")
        #expect(DictationChipAsk.line(kind: "Custom", work: "Plain") == "The dictation chip is a custom mode, and it stays on this Mac.")
        #expect(DictationChipAsk.line(kind: "Custom", work: "Rewrite") == "The dictation chip is a custom mode, and it rewrites with a plan.")
        #expect(custom.boltCaption(at: 0) == "Chip")
        #expect(custom.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Work: Rewrite")
        #expect(custom.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(DictationChipDraw.plan(kind: "Extra", work: "Plain")) == ["Chip", "Can't"])
        #expect(DictationChipAsk.line(kind: "Built", work: "Cloud") == "I can't read the dictation chip.")
    }

    @Test func theModeNameStaysOffThisAsk() {
        #expect(DictationChipAsk.matches("is the dictation chip a rewrite"))
        #expect(DictationChipAsk.matches("Hey Zeus, is the dictation chip custom?"))
        #expect(DictationChipAsk.matches("how's the dictation chip set"))
        #expect(DictationChipAsk.matches("is the dictation chip built in"))
        #expect(!DictationChipAsk.matches("which dictation mode"))
        #expect(!DictationChipAsk.matches("does dictation switch by app"))
        #expect(!DictationChipAsk.matches("is dictation on"))
        #expect(!DictationChipAsk.matches("does the tab row fit"))
        #expect(!DictationChipAsk.matches("is the chat line empty"))
        #expect(!DictationChipAsk.matches("is a file over the shelf"))
    }
}
