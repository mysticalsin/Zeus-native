import Testing
@testable import ZeusCore

struct ModeWriteDrawTests {
    private func cards(_ plan: ModeWriteDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheDictationModeButtonSays() {
        let fresh = ModeWriteDraw.plan(kind: "New", save: "Dim")
        #expect(cards(fresh) == ["Write", "Kind: New", "Save: Dim"])
        #expect(ModeWriteAsk.line(kind: "Hidden", save: "Hidden") == "The dictation mode button is hidden.")
        #expect(ModeWriteAsk.line(kind: "New", save: "Dim") == "A new mode is open, the button says Save mode, and it is dim. Cancel is beside it.")
        #expect(ModeWriteAsk.line(kind: "Edit", save: "Ready") == "A saved mode is open, and the button says Save mode. Cancel is beside it.")
        #expect(fresh.boltCaption(at: 0) == "Write")
        #expect(fresh.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Save: Dim")
        #expect(fresh.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(ModeWriteDraw.plan(kind: "Hidden", save: "Ready")) == ["Write", "Can't"])
        #expect(ModeWriteAsk.line(kind: "Edit", save: "Gone") == "I can't read the dictation mode button.")
    }

    @Test func theModeInUseAndTheSpeechKeyStayOffThisAsk() {
        #expect(ModeWriteAsk.matches("what does the dictation mode button say"))
        #expect(ModeWriteAsk.matches("Hey Zeus, is the dictation mode button dim?"))
        #expect(ModeWriteAsk.matches("how's the dictation mode button set"))
        #expect(ModeWriteAsk.matches("is a new dictation mode being written"))
        #expect(!ModeWriteAsk.matches("which dictation mode"))
        #expect(!ModeWriteAsk.matches("how is the dictation mode"))
        #expect(!ModeWriteAsk.matches("how many extra dictation modes"))
        #expect(!ModeWriteAsk.matches("what does the speech key button say"))
        #expect(!ModeWriteAsk.matches("is dictation enabled"))
    }
}
