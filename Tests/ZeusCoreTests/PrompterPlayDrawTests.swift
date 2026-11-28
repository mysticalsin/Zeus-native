import Testing
@testable import ZeusCore

struct PrompterPlayDrawTests {
    private func cards(_ plan: PrompterPlayDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatThePrompterButtonSays() {
        let counting = PrompterPlayDraw.plan(see: "Open", button: "Pause", count: "3")
        #expect(cards(counting) == ["Play", "See: Open", "Button: Pause", "Count: 3"])
        #expect(PrompterPlayAsk.line(see: "Closed", button: "Hidden", count: "Hidden") == "The prompter window is closed, so the play button is hidden.")
        #expect(PrompterPlayAsk.line(see: "Open", button: "Start", count: "Hidden") == "The prompter button says Start.")
        #expect(PrompterPlayAsk.line(see: "Open", button: "Pause", count: "Hidden") == "The prompter button says Pause.")
        #expect(PrompterPlayAsk.line(see: "Open", button: "Pause", count: "2") == "The prompter button says Pause, and the countdown says 2.")
        #expect(PrompterPlayAsk.line(see: "Open", button: "Pause", count: "1") == "The prompter button says Pause, and the countdown says 1.")
        #expect(counting.boltCaption(at: 0) == "Play")
        #expect(counting.boltCaption(at: ExplainBeatSchedule.gap * 3 + 0.001) == "Count: 3")
        #expect(counting.guideBolt(at: ExplainBeatSchedule.gap * 3 + 0.001) == TalkDraw.Point(x: 920, y: 320))
        #expect(cards(PrompterPlayDraw.plan(see: "Open", button: "Start", count: "3")) == ["Play", "Can't"])
        #expect(cards(PrompterPlayDraw.plan(see: "Closed", button: "Start", count: "Hidden")) == ["Play", "Can't"])
        #expect(PrompterPlayAsk.line(see: "Open", button: "Pause", count: "4") == "I can't read the prompter button.")
    }

    @Test func theScriptControlsAndTheSwitchesStayOffThisAsk() {
        #expect(PrompterPlayAsk.matches("what does the prompter button say"))
        #expect(PrompterPlayAsk.matches("Hey Zeus, is the prompter countdown up?"))
        #expect(PrompterPlayAsk.matches("how's the prompter button set"))
        #expect(PrompterPlayAsk.matches("does the prompter button say pause"))
        #expect(!PrompterPlayAsk.matches("how is the prompter set"))
        #expect(!PrompterPlayAsk.matches("how is the prompter script set"))
        #expect(!PrompterPlayAsk.matches("how dim is the prompter"))
        #expect(!PrompterPlayAsk.matches("is the volume mark on the bar"))
        #expect(!PrompterPlayAsk.matches("is the clipboard page holding clips"))
        #expect(!PrompterPlayAsk.matches("prompter settings"))
    }
}
