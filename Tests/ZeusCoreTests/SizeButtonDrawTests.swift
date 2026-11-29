import Testing
@testable import ZeusCore

struct SizeButtonDrawTests {
    private func cards(_ plan: SizeButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatThePrompterSizeButtonSays() {
        let words = SizeButtonDraw.plan(text: "Shown", speed: "Hidden")
        #expect(cards(words) == ["Size", "Text: Shown", "Speed: Hidden"])
        #expect(SizeButtonAsk.line(text: "Away", speed: "Away") == "The prompter size buttons are hidden.")
        #expect(SizeButtonAsk.line(text: "Shown", speed: "Hidden") == "The buttons say Smaller text and Larger text, and Faster is hidden.")
        #expect(SizeButtonAsk.line(text: "Shown", speed: "Shown") == "The buttons say Smaller text and Larger text, and the buttons say Slower and Faster.")
        #expect(words.boltCaption(at: 0) == "Size")
        #expect(words.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Speed: Hidden")
        #expect(words.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(SizeButtonDraw.plan(text: "Away", speed: "Shown")) == ["Size", "Can't"])
        #expect(SizeButtonAsk.line(text: "Shown", speed: "Away") == "I can't read the prompter size button.")
    }

    @Test func thePrompterPlayAndTheUseVoiceStayOffThisAsk() {
        #expect(SizeButtonAsk.matches("what does the prompter size button say"))
        #expect(SizeButtonAsk.matches("Hey Zeus, does the prompter size button say smaller text?"))
        #expect(SizeButtonAsk.matches("how's the prompter size button set"))
        #expect(SizeButtonAsk.matches("is faster on the prompter window"))
        #expect(SizeButtonAsk.matches("is the prompter size button hidden"))
        #expect(!SizeButtonAsk.matches("what does the prompter button say"))
        #expect(!SizeButtonAsk.matches("what does the prompter pause button say"))
        #expect(!SizeButtonAsk.matches("is next cue on the rolling prompter"))
        #expect(!SizeButtonAsk.matches("what does the use voice button say"))
    }
}
