import Testing
@testable import ZeusCore

struct ChimeButtonDrawTests {
    private func cards(_ plan: ChimeButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheChimeButtonSays() {
        let mixed = ChimeButtonDraw.plan(lock: "Built", wake: "File")
        #expect(cards(mixed) == ["Chime", "Lock: Built", "Wake: File"])
        #expect(ChimeButtonAsk.line(lock: "Away", wake: "Away") == "The chime buttons are hidden.")
        #expect(ChimeButtonAsk.line(lock: "Off", wake: "Off") == "On lock, Play is dim and Use default is dim, on wake, Play is dim and Use default is dim, and Choose sound can be pressed on both rows.")
        #expect(ChimeButtonAsk.line(lock: "Off", wake: "Pick") == "On lock, Play is dim and Use default is dim, on wake, Play is dim and the button says Use default, and Choose sound can be pressed on both rows.")
        #expect(ChimeButtonAsk.line(lock: "Built", wake: "File") == "On lock, the button says Play and Use default is dim, on wake, the buttons say Play and Use default, and Choose sound can be pressed on both rows.")
        #expect(mixed.boltCaption(at: 0) == "Chime")
        #expect(mixed.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Wake: File")
        #expect(mixed.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(ChimeButtonDraw.plan(lock: "Off", wake: "Built")) == ["Chime", "Can't"])
        #expect(ChimeButtonAsk.line(lock: "File", wake: "Pick") == "I can't read the chime button.")
    }

    @Test func theLockChimeAndTheLimitButtonStayOffThisAsk() {
        #expect(ChimeButtonAsk.matches("what does the chime button say"))
        #expect(ChimeButtonAsk.matches("Hey Zeus, does the chime button say play?"))
        #expect(ChimeButtonAsk.matches("how's the chime button set"))
        #expect(ChimeButtonAsk.matches("does the chime button say use default"))
        #expect(ChimeButtonAsk.matches("is the chime button hidden"))
        #expect(!ChimeButtonAsk.matches("how is lock and wake set"))
        #expect(!ChimeButtonAsk.matches("how is the lock chime"))
        #expect(!ChimeButtonAsk.matches("how loud are the lock chimes"))
        #expect(!ChimeButtonAsk.matches("can the lock chimes play"))
        #expect(!ChimeButtonAsk.matches("what does the limit button say"))
    }
}
