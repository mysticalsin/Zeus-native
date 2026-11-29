import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the short-line trim inside `FocusSessionDraw.shortLine`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Focus session line box")
struct FocusSessionDrawLineBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(FocusSessionDrawLineBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(FocusSessionDrawLineBox.blankScalars.count == 5)
        #expect(FocusSessionDrawLineBox.blankScalars.contains(" "))
        #expect(FocusSessionDrawLineBox.blankScalars.contains("\t"))
        #expect(FocusSessionDrawLineBox.blankScalars.contains("\n"))
        #expect(FocusSessionDrawLineBox.blankScalars.contains("\r"))
        #expect(FocusSessionDrawLineBox.blankScalars.contains("\u{00A0}"))
        #expect(!FocusSessionDrawLineBox.blankScalars.contains("\u{200B}"))
        #expect(!FocusSessionDrawLineBox.blankScalars.contains("\u{000B}"))
        #expect(!FocusSessionDrawLineBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedLine() {
        #expect(FocusSessionDrawLineBox.trimmedLine("\u{200B}") == "\u{200B}")
        #expect(FocusSessionDrawLineBox.trimmedLine(" \u{200B} ") == "\u{200B}")
        #expect(FocusSessionDrawLineBox.trimmedLine("\t\u{200B}\n") == "\u{200B}")
        #expect(FocusSessionDrawLineBox.trimmedLine("\u{200B}Focus") == "\u{200B}Focus")
        #expect(FocusSessionDrawLineBox.trimmedLine("Focus\u{200B}") == "Focus\u{200B}")
        #expect(FocusSessionDrawLineBox.trimmedLine("F\u{200B}i") == "F\u{200B}i")
        #expect(FocusSessionDrawLineBox.trimmedLine(" \t\n\r\u{00A0}") == "")
        #expect(FocusSessionDrawLineBox.trimmedLine("") == "")
        #expect(FocusSessionDrawLineBox.trimmedLine("\u{000B}Focus") == "\u{000B}Focus")
        #expect(FocusSessionDrawLineBox.trimmedLine("\u{3000}Focus") == "\u{3000}Focus")
        #expect(FocusSessionDrawLineBox.trimmedLine(" \tFocus\r\n") == "Focus")
        #expect(FocusSessionDrawLineBox.trimmedLine("\u{00A0}Focus\u{00A0}") == "Focus")
        #expect(FocusSessionDrawLineBox.trimmedLine("Focus") == "Focus")
        #expect(FocusSessionDrawLineBox.trimmedLine("\n") == "")
        #expect(FocusSessionDrawLineBox.trimmedLine("\r") == "")
        #expect(FocusSessionDrawLineBox.trimmedLine("\n\u{200B}\r") == "\u{200B}")
        #expect(FocusSessionDrawLineBox.trimmedLine("\n\u{200B}\n") == "\u{200B}")
        #expect(FocusSessionDrawLineBox.trimmedLine("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
    }

    @Test func aZeroWidthSpaceStaysOnTheBoltCaption() {
        #expect(caption("\u{200B}Focus") == "\u{200B}Focus")
        #expect(caption("Focus\u{200B}") == "Focus\u{200B}")
        #expect(caption(" \u{200B} ") == "\u{200B}")
        #expect(caption("\t\u{200B}\n") == "\u{200B}")
        #expect(caption("\u{200B}") == "\u{200B}")
        #expect(caption("Paused") == "Paused")
        #expect(FocusSessionDraw.paused().boltCaption(at: ExplainBeatSchedule.gap) == "Paused")
        #expect(caption("\u{000B}Focus") == "Focus")
        #expect(caption("\u{3000}Focus") == "Focus")
        #expect(caption(" \tPaused\r\n") == "Paused")
        #expect(caption("\u{00A0}Paused\u{00A0}") == "Paused")
    }

    private func caption(_ card: String) -> String {
        let plan = FocusSessionDraw(
            draw: TalkDraw(screen: 1, marks: []),
            schedule: ExplainBeatSchedule(indexes: [0, 1]),
            lead: "Focus",
            cards: [card]
        )
        return plan.boltCaption(at: ExplainBeatSchedule.gap)
    }
}
