import Testing
@testable import ZeusCore

struct PrompterStartDrawTests {
    private func cards(_ plan: PrompterStartDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatThePrompterStartButtonSays() {
        let dim = PrompterStartDraw.plan(see: "Setup", start: "Dim", hear: "Off")
        #expect(cards(dim) == ["Start", "See: Setup", "Start: Dim", "Hear: Off"])
        #expect(PrompterStartAsk.line(see: "Live", start: "Hidden", hear: "Hidden") == "The prompter is rolling, so Start and Follow my voice are hidden.")
        #expect(PrompterStartAsk.line(see: "Setup", start: "Dim", hear: "Off") == "Start is dim, and Follow my voice is off. Edit, Paste, Window, and Slides are on the page.")
        #expect(PrompterStartAsk.line(see: "Setup", start: "Dim", hear: "On") == "Start is dim, and Follow my voice is on. Edit, Paste, Window, and Slides are on the page.")
        #expect(PrompterStartAsk.line(see: "Setup", start: "Ready", hear: "On") == "Start is ready, and Follow my voice is on. Edit, Paste, Window, and Slides are on the page.")
        #expect(PrompterStartAsk.line(see: "Setup", start: "Ready", hear: "Off") == "Start is ready, and Follow my voice is off. Edit, Paste, Window, and Slides are on the page.")
        #expect(dim.boltCaption(at: 0) == "Start")
        #expect(dim.boltCaption(at: ExplainBeatSchedule.gap * 3 + 0.001) == "Hear: Off")
        #expect(dim.guideBolt(at: ExplainBeatSchedule.gap * 3 + 0.001) == TalkDraw.Point(x: 920, y: 320))
        #expect(cards(PrompterStartDraw.plan(see: "Live", start: "Dim", hear: "Hidden")) == ["Start", "Can't"])
        #expect(cards(PrompterStartDraw.plan(see: "Setup", start: "Hidden", hear: "On")) == ["Start", "Can't"])
        #expect(PrompterStartAsk.line(see: "Setup", start: "Ready", hear: "Hidden") == "I can't read the prompter start button.")
    }

    @Test func theRollingButtonsAndTheSwitchListStayOffThisAsk() {
        #expect(PrompterStartAsk.matches("what does the prompter start button say"))
        #expect(PrompterStartAsk.matches("Hey Zeus, is the prompter start button dim?"))
        #expect(PrompterStartAsk.matches("how's the prompter start button set"))
        #expect(PrompterStartAsk.matches("are edit and paste on the prompter page"))
        #expect(!PrompterStartAsk.matches("what does the prompter pause button say"))
        #expect(!PrompterStartAsk.matches("is the prompter rolling"))
        #expect(!PrompterStartAsk.matches("how is the prompter"))
        #expect(!PrompterStartAsk.matches("how is the prompter set"))
        #expect(!PrompterStartAsk.matches("does the prompter follow my words"))
        #expect(!PrompterStartAsk.matches("is an equaliser app playing"))
    }
}
