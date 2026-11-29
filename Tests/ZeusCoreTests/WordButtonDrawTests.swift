import Testing
@testable import ZeusCore

struct WordButtonDrawTests {
    private func cards(_ plan: WordButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheKeywordResetButtonSays() {
        let open = WordButtonDraw.plan(see: "Here", list: "Custom")
        #expect(cards(open) == ["Phrase", "See: Here", "List: Custom"])
        #expect(WordButtonAsk.line(see: "Away", list: "Away") == "The keyword reset button is hidden.")
        #expect(WordButtonAsk.line(see: "Here", list: "Default") == "The button says Reset the default words. Approve, deny, and open already use the default words.")
        #expect(WordButtonAsk.line(see: "Here", list: "Custom") == "The button says Reset the default words. A keyword list is your own.")
        #expect(open.boltCaption(at: 0) == "Phrase")
        #expect(open.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "List: Custom")
        #expect(open.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(WordButtonDraw.plan(see: "Away", list: "Custom")) == ["Phrase", "Can't"])
        #expect(WordButtonAsk.line(see: "Here", list: "Away") == "I can't read the keyword reset button.")
    }

    @Test func theApprovalWordsAndTheShortcutMenuStayOffThisAsk() {
        #expect(WordButtonAsk.matches("what does the keyword reset button say"))
        #expect(WordButtonAsk.matches("Hey Zeus, does the keyword reset button say reset the default words?"))
        #expect(WordButtonAsk.matches("how's the keyword reset button set"))
        #expect(WordButtonAsk.matches("is a keyword list your own"))
        #expect(WordButtonAsk.matches("do the keyword lists use the default words"))
        #expect(!WordButtonAsk.matches("how are approval words set"))
        #expect(!WordButtonAsk.matches("are approval keywords on"))
        #expect(!WordButtonAsk.matches("does zeus listen for approval words"))
        #expect(!WordButtonAsk.matches("what does the shortcut menu button say"))
        #expect(!WordButtonAsk.matches("what does the kokoro button say"))
    }
}
