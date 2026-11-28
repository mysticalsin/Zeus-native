import Testing
@testable import ZeusCore

struct MemoryBannerDrawTests {
    private func cards(_ plan: MemoryBannerDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheMemoryBannersSay() {
        let unread = MemoryBannerDraw.plan(file: "Unread", hold: "Hidden", pages: "Issue")
        #expect(cards(unread) == ["Banner", "File: Unread", "Hold: Hidden", "Pages: Issue"])
        #expect(MemoryBannerAsk.line(file: "Unread", hold: "Hidden", pages: "Clear") == "Memory's settings could not be read, and Reset is on the page.")
        #expect(MemoryBannerAsk.line(file: "Unread", hold: "Hidden", pages: "Issue") == "Memory's settings could not be read, Reset is on the page, and a page warning is waiting.")
        #expect(MemoryBannerAsk.line(file: "Clear", hold: "On", pages: "Clear") == "Memory has no settings banner, and the pages read cleanly.")
        #expect(MemoryBannerAsk.line(file: "Clear", hold: "Paused", pages: "Clear") == "Learning is paused, and the pages read cleanly.")
        #expect(MemoryBannerAsk.line(file: "Clear", hold: "On", pages: "Issue") == "Memory has no settings banner, and a page warning is waiting.")
        #expect(MemoryBannerAsk.line(file: "Clear", hold: "Paused", pages: "Issue") == "Learning is paused, and a page warning is waiting.")
        #expect(unread.boltCaption(at: 0) == "Banner")
        #expect(unread.boltCaption(at: ExplainBeatSchedule.gap * 3 + 0.001) == "Pages: Issue")
        #expect(unread.guideBolt(at: ExplainBeatSchedule.gap * 3 + 0.001) == TalkDraw.Point(x: 920, y: 320))
        #expect(cards(MemoryBannerDraw.plan(file: "Unread", hold: "Paused", pages: "Clear")) == ["Banner", "Can't"])
        #expect(cards(MemoryBannerDraw.plan(file: "Clear", hold: "Hidden", pages: "Clear")) == ["Banner", "Can't"])
        #expect(MemoryBannerAsk.line(file: "Missing", hold: "On", pages: "Clear") == "I can't read the Memory banners.")
    }

    @Test func learningAndThePageListStayOffThisAsk() {
        #expect(MemoryBannerAsk.matches("could memory settings be read"))
        #expect(MemoryBannerAsk.matches("Hey Zeus, is a memory page warning waiting?"))
        #expect(MemoryBannerAsk.matches("how's the memory banner set"))
        #expect(MemoryBannerAsk.matches("is the memory learning banner up"))
        #expect(!MemoryBannerAsk.matches("is memory learning on"))
        #expect(!MemoryBannerAsk.matches("is memory learning paused"))
        #expect(!MemoryBannerAsk.matches("how many memory pages are saved"))
        #expect(!MemoryBannerAsk.matches("memory learning settings"))
        #expect(!MemoryBannerAsk.matches("when do routines run"))
        #expect(!MemoryBannerAsk.matches("is the mac on power for keep awake"))
    }
}
