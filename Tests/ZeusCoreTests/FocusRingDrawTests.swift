import Testing
@testable import ZeusCore

struct FocusRingDrawTests {
    private func cards(_ plan: FocusRingDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheFocusRingSaysAndHowFarAroundItIs() {
        let running = FocusRingDraw.plan(word: "Focus", around: "40")
        #expect(cards(running) == ["Ring", "Word: Focus", "Around: 40"])
        #expect(FocusRingAsk.line(word: "Focus", around: "40") == "Focus is running, and the ring is 40 percent around.")
        #expect(running.boltCaption(at: 0) == "Ring")
        #expect(running.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Around: 40")
        #expect(running.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(FocusRingAsk.line(word: "Ready", around: "None") == "Focus is ready, and the ring is empty.")
        #expect(FocusRingAsk.line(word: "Focus", around: "0") == "Focus is running, and the ring is at the start.")
        #expect(FocusRingAsk.line(word: "Focus", around: "1") == "Focus is running, and the ring is 1 percent around.")
        #expect(FocusRingAsk.line(word: "Focus", around: "100") == "Focus is running, and the ring is full.")
        #expect(FocusRingAsk.line(word: "Break", around: "40") == "A break is on, and the ring is 40 percent around.")
        #expect(FocusRingAsk.line(word: "Paused", around: "0") == "Focus is paused, and the ring is at the start.")
        #expect(FocusRingAsk.line(word: "Paused", around: "100") == "Focus is paused, and the ring is full.")
        #expect(cards(FocusRingDraw.plan(word: "Ready", around: "40")) == ["Ring", "Can't"])
        #expect(cards(FocusRingDraw.plan(word: "Focus", around: "None")) == ["Ring", "Can't"])
        #expect(FocusRingAsk.line(word: "Break", around: "101") == "I can't read the focus ring.")
    }

    @Test func theSavedLengthsStayOffThisAsk() {
        #expect(FocusRingAsk.matches("what does the focus ring say"))
        #expect(FocusRingAsk.matches("Hey Zeus, how far around is the focus ring?"))
        #expect(FocusRingAsk.matches("how's the focus ring set"))
        #expect(FocusRingAsk.matches("is a break on the focus ring"))
        #expect(!FocusRingAsk.matches("is focus running"))
        #expect(!FocusRingAsk.matches("is focus paused"))
        #expect(!FocusRingAsk.matches("how is the focus clock set"))
        #expect(!FocusRingAsk.matches("how long is a focus round"))
        #expect(!FocusRingAsk.matches("how many rounds"))
        #expect(!FocusRingAsk.matches("how many forecast hours"))
    }
}
