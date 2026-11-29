import Testing
@testable import ZeusCore

struct AskWordsDrawTests {
    private func cards(_ plan: AskWordsDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func aFreshInstallAsksOnlyForTheBuiltInWords() {
        let usual = AskWordsDraw.plan(extra: "0", builtIn: "Always")
        #expect(cards(usual) == ["Ask", "Extra: 0", "Built-in: Always"])
        #expect(AskWordsAsk.line(extra: "0", builtIn: "Always") == "No extra words always ask, and buying, sending, deleting, and posting always ask.")
        #expect(usual.boltCaption(at: 0) == "Ask")
        #expect(usual.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Built-in: Always")
        #expect(usual.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(AskWordsAsk.extraCount(" apply, invite , ") == 2)
        #expect(AskWordsAsk.extraCount("") == 0)
        #expect(AskWordsAsk.line(extra: "1", builtIn: "Always") == "1 extra word always asks, and buying, sending, deleting, and posting always ask.")
        #expect(cards(AskWordsDraw.plan(extra: "3", builtIn: "Always")) == ["Ask", "Extra: 3", "Built-in: Always"])
        #expect(cards(AskWordsDraw.plan(extra: "0", builtIn: "Sometimes")) == ["Ask", "Can't"])
        #expect(AskWordsAsk.line(extra: "apply", builtIn: "Always") == "I can't read what always asks.")
    }

    @Test func theBrowserChoiceStaysOffThisAsk() {
        #expect(AskWordsAsk.matches("what always asks"))
        #expect(AskWordsAsk.matches("Hey Zeus, do extra words always ask?"))
        #expect(AskWordsAsk.matches("browser ask settings"))
        #expect(!AskWordsAsk.matches("how is the browser agent set"))
        #expect(!AskWordsAsk.matches("which browser does the agent use"))
        #expect(!AskWordsAsk.matches("how is the admin rule set"))
        #expect(!AskWordsAsk.matches("how many apps are muted"))
    }
}

/// A zero-width space stays on the field trim inside `AskWordsAsk.extraCount`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Ask words line box")
struct AskWordsDrawLineBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(AskWordsDrawLineBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(AskWordsDrawLineBox.blankScalars.count == 5)
        #expect(AskWordsDrawLineBox.blankScalars.contains(" "))
        #expect(AskWordsDrawLineBox.blankScalars.contains("\t"))
        #expect(AskWordsDrawLineBox.blankScalars.contains("\n"))
        #expect(AskWordsDrawLineBox.blankScalars.contains("\r"))
        #expect(AskWordsDrawLineBox.blankScalars.contains("\u{00A0}"))
        #expect(!AskWordsDrawLineBox.blankScalars.contains("\u{200B}"))
        #expect(!AskWordsDrawLineBox.blankScalars.contains("\u{000B}"))
        #expect(!AskWordsDrawLineBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedLine() {
        let word = "apply"
        #expect(AskWordsDrawLineBox.trimmedLine("\u{200B}") == "\u{200B}")
        #expect(AskWordsDrawLineBox.trimmedLine(" \u{200B} ") == "\u{200B}")
        #expect(AskWordsDrawLineBox.trimmedLine("\t\u{200B}\n") == "\u{200B}")
        #expect(AskWordsDrawLineBox.trimmedLine("\u{200B}" + word) == "\u{200B}" + word)
        #expect(AskWordsDrawLineBox.trimmedLine(word + "\u{200B}") == word + "\u{200B}")
        #expect(AskWordsDrawLineBox.trimmedLine("le\u{200B}ft") == "le\u{200B}ft")
        #expect(AskWordsDrawLineBox.trimmedLine(" \t\n\r\u{00A0}") == "")
        #expect(AskWordsDrawLineBox.trimmedLine("") == "")
        #expect(AskWordsDrawLineBox.trimmedLine("\u{000B}" + word) == "\u{000B}" + word)
        #expect(AskWordsDrawLineBox.trimmedLine("\u{3000}" + word) == "\u{3000}" + word)
        #expect(AskWordsDrawLineBox.trimmedLine(" \t" + word + "\r\n") == word)
        #expect(AskWordsDrawLineBox.trimmedLine("\u{00A0}" + word + "\u{00A0}") == word)
        #expect(AskWordsDrawLineBox.trimmedLine(word) == word)
        #expect(AskWordsDrawLineBox.trimmedLine("\n") == "")
        #expect(AskWordsDrawLineBox.trimmedLine("\r") == "")
        #expect(AskWordsDrawLineBox.trimmedLine("\n\u{200B}\r") == "\u{200B}")
        #expect(AskWordsDrawLineBox.trimmedLine("\n\u{200B}\n") == "\u{200B}")
        #expect(AskWordsDrawLineBox.trimmedLine("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(AskWordsDrawLineBox.trimmedLine("\u{3000}") == "\u{3000}")
        #expect(AskWordsDrawLineBox.trimmedLine("\u{000B}") == "\u{000B}")
        #expect(AskWordsDrawLineBox.trimmedLine("a\nb") == "a\nb")
    }

    @Test func aZeroWidthSpaceStillCountsAsAnExtraField() {
        #expect(AskWordsAsk.extraCount("\u{200B}") == 1)
        #expect(AskWordsAsk.extraCount(" \u{200B} ") == 1)
        #expect(AskWordsAsk.extraCount("\t\u{200B}\n") == 1)
        #expect(AskWordsAsk.extraCount("\u{200B},invite") == 2)
        #expect(AskWordsAsk.extraCount("apply,\u{200B}") == 2)
        #expect(AskWordsAsk.extraCount("\u{000B}") == 1)
        #expect(AskWordsAsk.extraCount("\u{3000}") == 1)
        #expect(AskWordsAsk.extraCount("\u{00A0}") == 0)
        #expect(AskWordsAsk.extraCount(" \t\n\r\u{00A0}") == 0)
        #expect(AskWordsAsk.extraCount(" apply, invite , ") == 2)
        #expect(AskWordsAsk.extraCount("") == 0)
        #expect(AskWordsAsk.extraCount("\n\u{200B}\r") == 1)
        #expect(AskWordsAsk.extraCount("\n\u{200B}\n") == 1)
        #expect(AskWordsAsk.extraCount("\u{00A0}\u{200B}\u{00A0}") == 1)
        #expect(AskWordsAsk.extraCount("apply") == 1)
        #expect(AskWordsAsk.extraCount(" \tapply\r\n") == 1)
        #expect(AskWordsAsk.extraCount("\u{00A0}apply\u{00A0}") == 1)
        #expect(AskWordsAsk.extraCount(" \tapply, invite\r\n") == 2)
        #expect(AskWordsAsk.extraCount("\u{00A0}apply, invite\u{00A0}") == 2)
    }
}
