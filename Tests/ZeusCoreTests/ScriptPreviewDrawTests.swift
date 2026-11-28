import Testing
@testable import ZeusCore

struct ScriptPreviewDrawTests {
    private func cards(_ plan: ScriptPreviewDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whetherTheScriptPreviewFitsEveryBlock() {
        let cut = ScriptPreviewDraw.plan(screen: "Preview", blocks: "13", fit: "Some")
        #expect(cards(cut) == ["Script", "Screen: Preview", "Blocks: 13", "Fit: Some"])
        #expect(ScriptPreviewAsk.line(screen: "Preview", blocks: "13", fit: "Some") == "The script has 13 blocks, and the preview fits 12 of them.")
        #expect(cut.boltCaption(at: 0) == "Script")
        #expect(cut.boltCaption(at: ExplainBeatSchedule.gap * 3 + 0.001) == "Fit: Some")
        #expect(cut.guideBolt(at: ExplainBeatSchedule.gap * 3 + 0.001) == TalkDraw.Point(x: 920, y: 320))
        #expect(ScriptPreviewAsk.line(screen: "Preview", blocks: "0", fit: "All") == "The script preview has no blocks.")
        #expect(ScriptPreviewAsk.line(screen: "Preview", blocks: "1", fit: "All") == "The script preview has 1 block, and it fits.")
        #expect(ScriptPreviewAsk.line(screen: "Preview", blocks: "4", fit: "All") == "The script preview has 4 blocks, and all of them fit.")
        #expect(ScriptPreviewAsk.line(screen: "Preview", blocks: "12", fit: "All") == "The script preview has 12 blocks, and all of them fit.")
        #expect(ScriptPreviewAsk.line(screen: "Full", blocks: "0", fit: "All") == "The full script is on screen, and it has no blocks.")
        #expect(ScriptPreviewAsk.line(screen: "Full", blocks: "1", fit: "All") == "The full script is on screen, and it has 1 block.")
        #expect(ScriptPreviewAsk.line(screen: "Full", blocks: "40", fit: "All") == "The full script is on screen, and it has 40 blocks.")
        #expect(cards(ScriptPreviewDraw.plan(screen: "Preview", blocks: "13", fit: "All")) == ["Script", "Can't"])
        #expect(cards(ScriptPreviewDraw.plan(screen: "Full", blocks: "4", fit: "Some")) == ["Script", "Can't"])
        #expect(ScriptPreviewAsk.line(screen: "Preview", blocks: "1000", fit: "Some") == "I can't read the script preview.")
    }

    @Test func theWordCountStaysOffThisAsk() {
        #expect(ScriptPreviewAsk.matches("how many blocks are in the script"))
        #expect(ScriptPreviewAsk.matches("Hey Zeus, does the script preview fit?"))
        #expect(ScriptPreviewAsk.matches("how's the script preview set"))
        #expect(ScriptPreviewAsk.matches("is the script preview cut off"))
        #expect(!ScriptPreviewAsk.matches("how is the prompter"))
        #expect(!ScriptPreviewAsk.matches("how many words in the script"))
        #expect(!ScriptPreviewAsk.matches("how many cues"))
        #expect(!ScriptPreviewAsk.matches("is the prompter rolling"))
        #expect(!ScriptPreviewAsk.matches("does the dictation history show every one"))
        #expect(!ScriptPreviewAsk.matches("how many agents are listed"))
    }
}
