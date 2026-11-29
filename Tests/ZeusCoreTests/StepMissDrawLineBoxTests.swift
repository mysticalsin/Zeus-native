import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the line trim inside `StepMissDraw.from`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Step miss line box")
struct StepMissDrawLineBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(StepMissDrawLineBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(StepMissDrawLineBox.blankScalars.count == 5)
        #expect(StepMissDrawLineBox.blankScalars.contains(" "))
        #expect(StepMissDrawLineBox.blankScalars.contains("\t"))
        #expect(StepMissDrawLineBox.blankScalars.contains("\n"))
        #expect(StepMissDrawLineBox.blankScalars.contains("\r"))
        #expect(StepMissDrawLineBox.blankScalars.contains("\u{00A0}"))
        #expect(!StepMissDrawLineBox.blankScalars.contains("\u{200B}"))
        #expect(!StepMissDrawLineBox.blankScalars.contains("\u{000B}"))
        #expect(!StepMissDrawLineBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedLine() {
        #expect(StepMissDrawLineBox.trimmedLine("\u{200B}") == "\u{200B}")
        #expect(StepMissDrawLineBox.trimmedLine(" \u{200B} ") == "\u{200B}")
        #expect(StepMissDrawLineBox.trimmedLine("\t\u{200B}\n") == "\u{200B}")
        #expect(StepMissDrawLineBox.trimmedLine("\u{200B}I couldn't make sense of that browser step.") == "\u{200B}I couldn't make sense of that browser step.")
        #expect(StepMissDrawLineBox.trimmedLine("I couldn't make sense of that browser step.\u{200B}") == "I couldn't make sense of that browser step.\u{200B}")
        #expect(StepMissDrawLineBox.trimmedLine("browser\u{200B}step") == "browser\u{200B}step")
        #expect(StepMissDrawLineBox.trimmedLine(" \t\n\r\u{00A0}") == "")
        #expect(StepMissDrawLineBox.trimmedLine("") == "")
        #expect(StepMissDrawLineBox.trimmedLine("\u{000B}I couldn't make sense of that browser step.") == "\u{000B}I couldn't make sense of that browser step.")
        #expect(StepMissDrawLineBox.trimmedLine("\u{3000}I couldn't make sense of that browser step.") == "\u{3000}I couldn't make sense of that browser step.")
        #expect(StepMissDrawLineBox.trimmedLine(" \tI couldn't make sense of that browser step.\r\n") == "I couldn't make sense of that browser step.")
        #expect(StepMissDrawLineBox.trimmedLine("\u{00A0}I couldn't make sense of that browser step.\u{00A0}") == "I couldn't make sense of that browser step.")
        #expect(StepMissDrawLineBox.trimmedLine("I couldn't make sense of that browser step.") == "I couldn't make sense of that browser step.")
        #expect(StepMissDrawLineBox.trimmedLine("\n") == "")
        #expect(StepMissDrawLineBox.trimmedLine("\r") == "")
        #expect(StepMissDrawLineBox.trimmedLine("\n\u{200B}\r") == "\u{200B}")
        #expect(StepMissDrawLineBox.trimmedLine("\n\u{200B}\n") == "\u{200B}")
        #expect(StepMissDrawLineBox.trimmedLine("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(StepMissDrawLineBox.trimmedLine("a\nb") == "a\nb")
    }

    @Test func aZeroWidthSpaceStaysOffTheStepMissLine() {
        let line = StepMissDraw.line
        #expect(StepMissDraw.from(line: "\u{200B}" + line) == nil)
        #expect(StepMissDraw.from(line: line + "\u{200B}") == nil)
        #expect(StepMissDraw.from(line: " \u{200B}" + line) == nil)
        #expect(StepMissDraw.from(line: "\u{000B}" + line) == nil)
        #expect(StepMissDraw.from(line: "\u{3000}" + line) == nil)
        #expect(StepMissDraw.from(line: "\u{200B}") == nil)
        #expect(StepMissDraw.from(line: "\u{000B}") == nil)
        #expect(StepMissDraw.from(line: "\u{3000}") == nil)
        #expect(StepMissDraw.from(line: " " + line + " ") != nil)
        #expect(StepMissDraw.from(line: "\t" + line + "\r") != nil)
        #expect(StepMissDraw.from(line: "\u{00A0}" + line + "\u{00A0}") != nil)
        #expect(StepMissDraw.from(line: "\n" + line) != nil)
        #expect(StepMissDraw.from(line: line) != nil)
        let planned = StepMissDraw.from(line: " \t" + line + "\r\n")
        #expect(planned != nil)
        #expect(planned?.boltCaption(at: 0) == "Browser")
    }
}
