import Testing
@testable import ZeusCore

struct BlockButtonDrawTests {
    private func cards(_ plan: BlockButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheTranscriptBlockButtonSays() {
        let both = BlockButtonDraw.plan(reassign: "Open", words: "Open")
        #expect(cards(both) == ["Block", "Reassign: Open", "Words: Open"])
        #expect(BlockButtonAsk.line(reassign: "Away", words: "Away") == "The transcript block buttons are hidden.")
        #expect(BlockButtonAsk.line(reassign: "Closed", words: "Closed") == "The menu says Reassign this block to, and Assign selected words to.")
        #expect(BlockButtonAsk.line(reassign: "Open", words: "Closed") == "Reassign this block to is open, and Assign selected words to is in the menu.")
        #expect(BlockButtonAsk.line(reassign: "Closed", words: "Open") == "Reassign this block to is in the menu, and Assign selected words to is open.")
        #expect(BlockButtonAsk.line(reassign: "Open", words: "Open") == "Reassign this block to is open, and Assign selected words to is open.")
        #expect(both.boltCaption(at: 0) == "Block")
        #expect(both.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Words: Open")
        #expect(both.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(BlockButtonDraw.plan(reassign: "Open", words: "Away")) == ["Block", "Can't"])
        #expect(BlockButtonAsk.line(reassign: "Away", words: "Open") == "I can't read the transcript block button.")
    }

    @Test func theMeetingCopyAndTheMemoryWindowStayOffThisAsk() {
        #expect(BlockButtonAsk.matches("what does the transcript block button say"))
        #expect(BlockButtonAsk.matches("Hey Zeus, is reassign this block on the transcript?"))
        #expect(BlockButtonAsk.matches("how's the transcript block button set"))
        #expect(BlockButtonAsk.matches("is assign selected words on the transcript"))
        #expect(BlockButtonAsk.matches("is the transcript block button hidden"))
        #expect(!BlockButtonAsk.matches("what does the meeting copy button say"))
        #expect(!BlockButtonAsk.matches("does the scribe transcript line have a problem"))
        #expect(!BlockButtonAsk.matches("what does the memory window button say"))
        #expect(!BlockButtonAsk.matches("what does the capture display button say"))
        #expect(!BlockButtonAsk.matches("is a speaker name waiting to be confirmed"))
    }
}
