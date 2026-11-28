import Testing
@testable import ZeusCore

struct MemoryReviewDrawTests {
    private func cards(_ plan: MemoryReviewDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func howManyMemoryPagesNeedReview() {
        let waiting = MemoryReviewDraw.plan(file: "Clear", wait: "2", share: "1")
        #expect(cards(waiting) == ["Review", "File: Clear", "Wait: 2", "Share: 1"])
        #expect(MemoryReviewAsk.line(file: "Unread", wait: "Hidden", share: "Hidden") == "The memory pages could not be read, so review is hidden.")
        #expect(MemoryReviewAsk.line(file: "Clear", wait: "0", share: "0") == "No memory pages need review, and none are shared.")
        #expect(MemoryReviewAsk.line(file: "Clear", wait: "1", share: "0") == "1 memory page needs review, so it cannot be exported, and none are shared.")
        #expect(MemoryReviewAsk.line(file: "Clear", wait: "4", share: "0") == "4 memory pages need review, so they cannot be exported, and none are shared.")
        #expect(MemoryReviewAsk.line(file: "Clear", wait: "0", share: "1") == "No memory pages need review, and 1 is shared.")
        #expect(MemoryReviewAsk.line(file: "Clear", wait: "2", share: "1") == "2 memory pages need review, so they cannot be exported, and 1 is shared.")
        #expect(MemoryReviewAsk.line(file: "Clear", wait: "0", share: "3") == "No memory pages need review, and 3 are shared.")
        #expect(waiting.boltCaption(at: 0) == "Review")
        #expect(waiting.boltCaption(at: ExplainBeatSchedule.gap * 3 + 0.001) == "Share: 1")
        #expect(waiting.guideBolt(at: ExplainBeatSchedule.gap * 3 + 0.001) == TalkDraw.Point(x: 920, y: 320))
        #expect(cards(MemoryReviewDraw.plan(file: "Unread", wait: "1", share: "Hidden")) == ["Review", "Can't"])
        #expect(cards(MemoryReviewDraw.plan(file: "Clear", wait: "Hidden", share: "0")) == ["Review", "Can't"])
        #expect(MemoryReviewAsk.line(file: "Clear", wait: "1000", share: "0") == "I can't read the memory review.")
    }

    @Test func theSavedCountAndTheBannersStayOffThisAsk() {
        #expect(MemoryReviewAsk.matches("how many memory pages need review"))
        #expect(MemoryReviewAsk.matches("Hey Zeus, are any memory pages shared?"))
        #expect(MemoryReviewAsk.matches("how's the memory review set"))
        #expect(MemoryReviewAsk.matches("can a memory page that needs review be exported"))
        #expect(!MemoryReviewAsk.matches("how many memory pages"))
        #expect(!MemoryReviewAsk.matches("how many memory pages are pinned"))
        #expect(!MemoryReviewAsk.matches("could memory settings be read"))
        #expect(!MemoryReviewAsk.matches("is memory learning on"))
        #expect(!MemoryReviewAsk.matches("what does the focus button say"))
        #expect(!MemoryReviewAsk.matches("what does the prompter button say"))
    }
}
