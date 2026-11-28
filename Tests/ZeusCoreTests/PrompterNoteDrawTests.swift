import Testing
@testable import ZeusCore

struct PrompterNoteDrawTests {
    private func cards(_ plan: PrompterNoteDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatThePrompterNotesButtonSays() {
        let both = PrompterNoteDraw.plan(see: "Open", word: "Both")
        #expect(cards(both) == ["Notes", "See: Open", "Word: Both"])
        #expect(PrompterNoteAsk.line(see: "Away", word: "Hidden") == "The prompter window is closed, so Try again and Open Settings are hidden.")
        #expect(PrompterNoteAsk.line(see: "Open", word: "Hidden") == "The prompter window is open, and Try again is hidden.")
        #expect(PrompterNoteAsk.line(see: "Open", word: "Again") == "The prompter notes button says Try again.")
        #expect(both.boltCaption(at: 0) == "Notes")
        #expect(both.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Word: Both")
        #expect(both.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(PrompterNoteDraw.plan(see: "Away", word: "Again")) == ["Notes", "Can't"])
        #expect(PrompterNoteAsk.line(see: "Open", word: "Gone") == "I can't read the prompter notes button.")
    }

    @Test func thePlayButtonAndTheSlidesMenuStayOffThisAsk() {
        #expect(PrompterNoteAsk.matches("what does the prompter notes button say"))
        #expect(PrompterNoteAsk.matches("Hey Zeus, does the prompter notes button say try again?"))
        #expect(PrompterNoteAsk.matches("how's the prompter notes button set"))
        #expect(PrompterNoteAsk.matches("is open settings on the prompter notes"))
        #expect(!PrompterNoteAsk.matches("what does the prompter button say"))
        #expect(!PrompterNoteAsk.matches("what does the prompter slides menu say"))
        #expect(!PrompterNoteAsk.matches("what does the prompter start button say"))
        #expect(!PrompterNoteAsk.matches("what does the language pack button say"))
        #expect(!PrompterNoteAsk.matches("how is the prompter window set"))
    }
}
