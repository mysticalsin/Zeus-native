import Testing
@testable import ZeusCore

struct ExtraModeDrawTests {
    private func cards(_ plan: ExtraModeDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func extraModesAndWhichKindIsInUse() {
        let usual = ExtraModeDraw.plan(extra: "0", using: "Built-in")
        #expect(cards(usual) == ["Extra", "Extra: 0", "Using: Built-in"])
        #expect(ExtraModeAsk.line(extra: "0", using: "Built-in") == "No extra dictation modes are saved, and the one in use is built in.")
        #expect(usual.boltCaption(at: 0) == "Extra")
        #expect(usual.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Using: Built-in")
        #expect(usual.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(ExtraModeAsk.line(extra: "1", using: "Yours") == "1 extra dictation mode is saved, and the one in use is one you added.")
        #expect(ExtraModeAsk.line(extra: "3", using: "Built-in") == "3 extra dictation modes are saved, and the one in use is built in.")
        #expect(cards(ExtraModeDraw.plan(extra: "0", using: "Yours")) == ["Extra", "Can't"])
        #expect(ExtraModeAsk.line(extra: "100", using: "Built-in") == "I can't read the extra dictation modes.")
    }

    @Test func theBuiltInModeStaysOffThisAsk() {
        #expect(ExtraModeAsk.matches("how many extra dictation modes"))
        #expect(ExtraModeAsk.matches("Hey Zeus, is a custom dictation mode in use?"))
        #expect(ExtraModeAsk.matches("did you add a dictation mode"))
        #expect(!ExtraModeAsk.matches("which dictation mode"))
        #expect(!ExtraModeAsk.matches("does dictation switch by app"))
        #expect(!ExtraModeAsk.matches("is the polyglot bar pinned"))
        #expect(!ExtraModeAsk.matches("how is the usage meter set"))
    }
}
