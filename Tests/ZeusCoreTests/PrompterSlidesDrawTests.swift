import Testing
@testable import ZeusCore

struct PrompterSlidesDrawTests {
    private func cards(_ plan: PrompterSlidesDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatThePrompterSlidesMenuSays() {
        let live = PrompterSlidesDraw.plan(menu: "Stop", rec: "Live")
        #expect(cards(live) == ["Slides", "Menu: Stop", "Rec: Live"])
        #expect(PrompterSlidesAsk.line(menu: "Hidden", rec: "Hidden") == "The prompter window is closed, so Follow slides and Rec are hidden.")
        #expect(PrompterSlidesAsk.line(menu: "Follow", rec: "Rec") == "The menu says Follow slides, and the button says Rec.")
        #expect(PrompterSlidesAsk.line(menu: "Stop", rec: "Live") == "The menu says Stop following slides, and the button says Stop recording.")
        #expect(live.boltCaption(at: 0) == "Slides")
        #expect(live.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Rec: Live")
        #expect(live.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(PrompterSlidesDraw.plan(menu: "Hidden", rec: "Live")) == ["Slides", "Can't"])
        #expect(PrompterSlidesAsk.line(menu: "Follow", rec: "Gone") == "I can't read the prompter slides menu.")
    }

    @Test func thePlayButtonAndTheSetupPageStayOffThisAsk() {
        #expect(PrompterSlidesAsk.matches("what does the prompter slides menu say"))
        #expect(PrompterSlidesAsk.matches("Hey Zeus, is follow slides on the prompter menu?"))
        #expect(PrompterSlidesAsk.matches("how's the prompter slides menu set"))
        #expect(PrompterSlidesAsk.matches("does the prompter rec button say stop"))
        #expect(!PrompterSlidesAsk.matches("what does the prompter button say"))
        #expect(!PrompterSlidesAsk.matches("what does the prompter start button say"))
        #expect(!PrompterSlidesAsk.matches("what does the prompter pause button say"))
        #expect(!PrompterSlidesAsk.matches("how dim is the prompter"))
        #expect(!PrompterSlidesAsk.matches("does the prompter follow my words"))
        #expect(!PrompterSlidesAsk.matches("is follow my voice on the prompter setup"))
        #expect(!PrompterSlidesAsk.matches("what does the alert under the notch say"))
    }
}
