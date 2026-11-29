import Testing
@testable import ZeusCore

struct ScriptButtonDrawTests {
    private func cards(_ plan: ScriptButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatThePrompterScriptButtonSays() {
        let open = ScriptButtonDraw.plan(see: "Open", reload: "Shown")
        #expect(cards(open) == ["Import", "See: Open", "Reload: Shown"])
        #expect(ScriptButtonAsk.line(see: "Away", reload: "Away") == "The prompter script buttons are hidden.")
        #expect(ScriptButtonAsk.line(see: "Open", reload: "Hidden") == "The menu says Import Script\u{2026} and Edit Script\u{2026}. Reload Speaker Notes is hidden.")
        #expect(ScriptButtonAsk.line(see: "Open", reload: "Shown") == "The menu says Import Script\u{2026} and Edit Script\u{2026}, and the button says Reload Speaker Notes.")
        #expect(open.boltCaption(at: 0) == "Import")
        #expect(open.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Reload: Shown")
        #expect(open.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(ScriptButtonDraw.plan(see: "Away", reload: "Shown")) == ["Import", "Can't"])
        #expect(ScriptButtonAsk.line(see: "Open", reload: "Away") == "I can't read the prompter script button.")
    }

    @Test func followSlidesAndTheDirectConnectionStayOffThisAsk() {
        #expect(ScriptButtonAsk.matches("what does the prompter script button say"))
        #expect(ScriptButtonAsk.matches("Hey Zeus, does the prompter script button say import script?"))
        #expect(ScriptButtonAsk.matches("how's the prompter script button set"))
        #expect(ScriptButtonAsk.matches("does the prompter script button say reload speaker notes"))
        #expect(ScriptButtonAsk.matches("is reload speaker notes hidden"))
        #expect(!ScriptButtonAsk.matches("what does the prompter slides menu say"))
        #expect(!ScriptButtonAsk.matches("is follow slides on the prompter menu"))
        #expect(!ScriptButtonAsk.matches("what does the prompter notes button say"))
        #expect(!ScriptButtonAsk.matches("what does the direct connection button say"))
    }
}
