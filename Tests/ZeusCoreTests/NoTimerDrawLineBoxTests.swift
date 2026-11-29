import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the line trim inside `NoTimerDraw.from`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("No timer line box")
struct NoTimerDrawLineBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(NoTimerDrawLineBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(NoTimerDrawLineBox.blankScalars.count == 5)
        #expect(NoTimerDrawLineBox.blankScalars.contains(" "))
        #expect(NoTimerDrawLineBox.blankScalars.contains("\t"))
        #expect(NoTimerDrawLineBox.blankScalars.contains("\n"))
        #expect(NoTimerDrawLineBox.blankScalars.contains("\r"))
        #expect(NoTimerDrawLineBox.blankScalars.contains("\u{00A0}"))
        #expect(!NoTimerDrawLineBox.blankScalars.contains("\u{200B}"))
        #expect(!NoTimerDrawLineBox.blankScalars.contains("\u{000B}"))
        #expect(!NoTimerDrawLineBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedLine() {
        #expect(NoTimerDrawLineBox.trimmedLine("\u{200B}") == "\u{200B}")
        #expect(NoTimerDrawLineBox.trimmedLine(" \u{200B} ") == "\u{200B}")
        #expect(NoTimerDrawLineBox.trimmedLine("\t\u{200B}\n") == "\u{200B}")
        #expect(NoTimerDrawLineBox.trimmedLine("\u{200B}Timer") == "\u{200B}Timer")
        #expect(NoTimerDrawLineBox.trimmedLine("Timer\u{200B}") == "Timer\u{200B}")
        #expect(NoTimerDrawLineBox.trimmedLine("H\u{200B}i") == "H\u{200B}i")
        #expect(NoTimerDrawLineBox.trimmedLine(" \t\n\r\u{00A0}") == "")
        #expect(NoTimerDrawLineBox.trimmedLine("") == "")
        #expect(NoTimerDrawLineBox.trimmedLine("\u{000B}Timer") == "\u{000B}Timer")
        #expect(NoTimerDrawLineBox.trimmedLine("\u{3000}Timer") == "\u{3000}Timer")
        #expect(NoTimerDrawLineBox.trimmedLine(" \tTimer\r\n") == "Timer")
        #expect(NoTimerDrawLineBox.trimmedLine("\u{00A0}Timer\u{00A0}") == "Timer")
        #expect(NoTimerDrawLineBox.trimmedLine("Timer") == "Timer")
        #expect(NoTimerDrawLineBox.trimmedLine("\n") == "")
        #expect(NoTimerDrawLineBox.trimmedLine("\r") == "")
        #expect(NoTimerDrawLineBox.trimmedLine("\n\u{200B}\r") == "\u{200B}")
        #expect(NoTimerDrawLineBox.trimmedLine("\n\u{200B}\n") == "\u{200B}")
        #expect(NoTimerDrawLineBox.trimmedLine("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(NoTimerDrawLineBox.trimmedLine("a\nb") == "a\nb")
    }

    @Test func aZeroWidthSpaceStaysOffTheNoTimerLine() {
        let line = NoTimerDraw.line
        #expect(NoTimerDraw.from(line: "\u{200B}" + line) == nil)
        #expect(NoTimerDraw.from(line: line + "\u{200B}") == nil)
        #expect(NoTimerDraw.from(line: " \u{200B}" + line) == nil)
        #expect(NoTimerDraw.from(line: "\u{000B}" + line) == nil)
        #expect(NoTimerDraw.from(line: "\u{3000}" + line) == nil)
        #expect(NoTimerDraw.from(line: "\u{200B}") == nil)
        #expect(NoTimerDraw.from(line: " " + line + " ") != nil)
        #expect(NoTimerDraw.from(line: "\t" + line + "\r") != nil)
        #expect(NoTimerDraw.from(line: "\u{00A0}" + line + "\u{00A0}") != nil)
        #expect(NoTimerDraw.from(line: "\n" + line) != nil)
        #expect(NoTimerDraw.from(line: line) != nil)
        let planned = NoTimerDraw.from(line: " \t" + line + "\r\n")
        #expect(planned != nil)
        #expect(planned?.boltCaption(at: 0) == "Timer")
    }
}
