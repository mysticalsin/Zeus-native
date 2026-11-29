import Testing
@testable import ZeusCore

struct PrompterMoveDrawTests {
    private func cards(_ plan: PrompterMoveDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatThePrompterPauseButtonSays() {
        let pause = PrompterMoveDraw.plan(see: "Here", play: "Pause", hear: "Off")
        #expect(cards(pause) == ["Move", "See: Here", "Play: Pause", "Hear: Off"])
        #expect(PrompterMoveAsk.line(see: "Away", play: "Hidden", hear: "Hidden") == "The prompter is on its setup page, so those buttons are hidden.")
        #expect(PrompterMoveAsk.line(see: "Here", play: "Pause", hear: "On") == "The button says Pause, Next cue and Stop are on the page, and voice follow is on.")
        #expect(PrompterMoveAsk.line(see: "Here", play: "Pause", hear: "Off") == "The button says Pause, Next cue and Stop are on the page, and voice follow is off.")
        #expect(PrompterMoveAsk.line(see: "Here", play: "Resume", hear: "On") == "The button says Resume, Next cue and Stop are on the page, and voice follow is on.")
        #expect(PrompterMoveAsk.line(see: "Here", play: "Resume", hear: "Off") == "The button says Resume, Next cue and Stop are on the page, and voice follow is off.")
        #expect(pause.boltCaption(at: 0) == "Move")
        #expect(pause.boltCaption(at: ExplainBeatSchedule.gap * 3 + 0.001) == "Hear: Off")
        #expect(pause.guideBolt(at: ExplainBeatSchedule.gap * 3 + 0.001) == TalkDraw.Point(x: 920, y: 320))
        #expect(cards(PrompterMoveDraw.plan(see: "Away", play: "Pause", hear: "Hidden")) == ["Move", "Can't"])
        #expect(cards(PrompterMoveDraw.plan(see: "Here", play: "Hidden", hear: "On")) == ["Move", "Can't"])
        #expect(PrompterMoveAsk.line(see: "Here", play: "Pause", hear: "Hidden") == "I can't read the prompter buttons.")
    }

    @Test func theWindowPlayButtonAndTheScriptStayOffThisAsk() {
        #expect(PrompterMoveAsk.matches("what does the prompter pause button say"))
        #expect(PrompterMoveAsk.matches("Hey Zeus, is voice follow on the rolling prompter?"))
        #expect(PrompterMoveAsk.matches("how's the prompter transport set"))
        #expect(PrompterMoveAsk.matches("is next cue on the rolling prompter"))
        #expect(!PrompterMoveAsk.matches("what does the prompter button say"))
        #expect(!PrompterMoveAsk.matches("does the prompter button say pause"))
        #expect(!PrompterMoveAsk.matches("is the prompter rolling"))
        #expect(!PrompterMoveAsk.matches("how is the prompter"))
        #expect(!PrompterMoveAsk.matches("how is the prompter script set"))
        #expect(!PrompterMoveAsk.matches("what does the done to-do button say"))
    }
}
