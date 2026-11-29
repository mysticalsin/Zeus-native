import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the line trim inside `UnusableStepsDraw.from`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Unusable steps line box")
struct UnusableStepsDrawLineBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(UnusableStepsDrawLineBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(UnusableStepsDrawLineBox.blankScalars.count == 5)
        #expect(UnusableStepsDrawLineBox.blankScalars.contains(" "))
        #expect(UnusableStepsDrawLineBox.blankScalars.contains("\t"))
        #expect(UnusableStepsDrawLineBox.blankScalars.contains("\n"))
        #expect(UnusableStepsDrawLineBox.blankScalars.contains("\r"))
        #expect(UnusableStepsDrawLineBox.blankScalars.contains("\u{00A0}"))
        #expect(!UnusableStepsDrawLineBox.blankScalars.contains("\u{200B}"))
        #expect(!UnusableStepsDrawLineBox.blankScalars.contains("\u{000B}"))
        #expect(!UnusableStepsDrawLineBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedLine() {
        let line = UnusableStepsDraw.line
        #expect(UnusableStepsDrawLineBox.trimmedLine("\u{200B}") == "\u{200B}")
        #expect(UnusableStepsDrawLineBox.trimmedLine(" \u{200B} ") == "\u{200B}")
        #expect(UnusableStepsDrawLineBox.trimmedLine("\t\u{200B}\n") == "\u{200B}")
        #expect(UnusableStepsDrawLineBox.trimmedLine("\u{200B}" + line) == "\u{200B}" + line)
        #expect(UnusableStepsDrawLineBox.trimmedLine(line + "\u{200B}") == line + "\u{200B}")
        #expect(UnusableStepsDrawLineBox.trimmedLine("the AI kept giving\u{200B} steps I couldn't use.") == "the AI kept giving\u{200B} steps I couldn't use.")
        #expect(UnusableStepsDrawLineBox.trimmedLine(" \t\n\r\u{00A0}") == "")
        #expect(UnusableStepsDrawLineBox.trimmedLine("") == "")
        #expect(UnusableStepsDrawLineBox.trimmedLine("\u{000B}" + line) == "\u{000B}" + line)
        #expect(UnusableStepsDrawLineBox.trimmedLine("\u{3000}" + line) == "\u{3000}" + line)
        #expect(UnusableStepsDrawLineBox.trimmedLine(" \t" + line + "\r\n") == line)
        #expect(UnusableStepsDrawLineBox.trimmedLine("\u{00A0}" + line + "\u{00A0}") == line)
        #expect(UnusableStepsDrawLineBox.trimmedLine(line) == line)
        #expect(UnusableStepsDrawLineBox.trimmedLine("\n") == "")
        #expect(UnusableStepsDrawLineBox.trimmedLine("\r") == "")
        #expect(UnusableStepsDrawLineBox.trimmedLine("\n\u{200B}\r") == "\u{200B}")
        #expect(UnusableStepsDrawLineBox.trimmedLine("\n\u{200B}\n") == "\u{200B}")
        #expect(UnusableStepsDrawLineBox.trimmedLine("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(UnusableStepsDrawLineBox.trimmedLine("\u{3000}") == "\u{3000}")
        #expect(UnusableStepsDrawLineBox.trimmedLine("\u{000B}") == "\u{000B}")
        #expect(UnusableStepsDrawLineBox.trimmedLine("a\nb") == "a\nb")
    }

    @Test func aZeroWidthSpaceStaysOffTheUnusableStepsLine() {
        let line = UnusableStepsDraw.line
        #expect(UnusableStepsDraw.from(line: "\u{200B}" + line) == nil)
        #expect(UnusableStepsDraw.from(line: line + "\u{200B}") == nil)
        #expect(UnusableStepsDraw.from(line: " \u{200B}" + line) == nil)
        #expect(UnusableStepsDraw.from(line: "\u{000B}" + line) == nil)
        #expect(UnusableStepsDraw.from(line: line + "\u{000B}") == nil)
        #expect(UnusableStepsDraw.from(line: "\u{3000}" + line) == nil)
        #expect(UnusableStepsDraw.from(line: line + "\u{3000}") == nil)
        #expect(UnusableStepsDraw.from(line: "\u{200B}") == nil)
        #expect(UnusableStepsDraw.from(line: " " + line + " ") != nil)
        #expect(UnusableStepsDraw.from(line: "\t" + line + "\r") != nil)
        #expect(UnusableStepsDraw.from(line: "\u{00A0}" + line + "\u{00A0}") != nil)
        #expect(UnusableStepsDraw.from(line: "\n" + line) != nil)
        #expect(UnusableStepsDraw.from(line: line) != nil)
        let planned = UnusableStepsDraw.from(line: " \t" + line + "\r\n")
        #expect(planned != nil)
        #expect(planned?.boltCaption(at: 0) == "Steps")
        #expect(planned?.boltCaption(at: ExplainBeatSchedule.gap) == "Unused")
    }
}
