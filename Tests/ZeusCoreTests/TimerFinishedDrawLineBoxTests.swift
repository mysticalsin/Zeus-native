import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the line trim inside `TimerFinishedDraw.from`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Finished timer line box")
struct TimerFinishedDrawLineBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(TimerFinishedDrawLineBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(TimerFinishedDrawLineBox.blankScalars.count == 5)
        #expect(TimerFinishedDrawLineBox.blankScalars.contains(" "))
        #expect(TimerFinishedDrawLineBox.blankScalars.contains("\t"))
        #expect(TimerFinishedDrawLineBox.blankScalars.contains("\n"))
        #expect(TimerFinishedDrawLineBox.blankScalars.contains("\r"))
        #expect(TimerFinishedDrawLineBox.blankScalars.contains("\u{00A0}"))
        #expect(!TimerFinishedDrawLineBox.blankScalars.contains("\u{200B}"))
        #expect(!TimerFinishedDrawLineBox.blankScalars.contains("\u{000B}"))
        #expect(!TimerFinishedDrawLineBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedLine() {
        let line = TimerFinishedDraw.line
        #expect(TimerFinishedDrawLineBox.trimmedLine("\u{200B}") == "\u{200B}")
        #expect(TimerFinishedDrawLineBox.trimmedLine(" \u{200B} ") == "\u{200B}")
        #expect(TimerFinishedDrawLineBox.trimmedLine("\t\u{200B}\n") == "\u{200B}")
        #expect(TimerFinishedDrawLineBox.trimmedLine("\u{200B}" + line) == "\u{200B}" + line)
        #expect(TimerFinishedDrawLineBox.trimmedLine(line + "\u{200B}") == line + "\u{200B}")
        #expect(TimerFinishedDrawLineBox.trimmedLine("Time's\u{200B} up.") == "Time's\u{200B} up.")
        #expect(TimerFinishedDrawLineBox.trimmedLine(" \t\n\r\u{00A0}") == "")
        #expect(TimerFinishedDrawLineBox.trimmedLine("") == "")
        #expect(TimerFinishedDrawLineBox.trimmedLine("\u{000B}" + line) == "\u{000B}" + line)
        #expect(TimerFinishedDrawLineBox.trimmedLine("\u{3000}" + line) == "\u{3000}" + line)
        #expect(TimerFinishedDrawLineBox.trimmedLine(" \t" + line + "\r\n") == line)
        #expect(TimerFinishedDrawLineBox.trimmedLine("\u{00A0}" + line + "\u{00A0}") == line)
        #expect(TimerFinishedDrawLineBox.trimmedLine(line) == line)
        #expect(TimerFinishedDrawLineBox.trimmedLine("\n") == "")
        #expect(TimerFinishedDrawLineBox.trimmedLine("\r") == "")
        #expect(TimerFinishedDrawLineBox.trimmedLine("\n\u{200B}\r") == "\u{200B}")
        #expect(TimerFinishedDrawLineBox.trimmedLine("\n\u{200B}\n") == "\u{200B}")
        #expect(TimerFinishedDrawLineBox.trimmedLine("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(TimerFinishedDrawLineBox.trimmedLine("\u{3000}") == "\u{3000}")
        #expect(TimerFinishedDrawLineBox.trimmedLine("\u{000B}") == "\u{000B}")
        #expect(TimerFinishedDrawLineBox.trimmedLine("a\nb") == "a\nb")
    }

    @Test func aZeroWidthSpaceStaysOffTheFinishedTimerLine() {
        let line = TimerFinishedDraw.line
        #expect(TimerFinishedDraw.from(line: "\u{200B}" + line) == nil)
        #expect(TimerFinishedDraw.from(line: line + "\u{200B}") == nil)
        #expect(TimerFinishedDraw.from(line: " \u{200B}" + line) == nil)
        #expect(TimerFinishedDraw.from(line: "\u{000B}" + line) == nil)
        #expect(TimerFinishedDraw.from(line: line + "\u{000B}") == nil)
        #expect(TimerFinishedDraw.from(line: "\u{3000}" + line) == nil)
        #expect(TimerFinishedDraw.from(line: line + "\u{3000}") == nil)
        #expect(TimerFinishedDraw.from(line: "\u{200B}") == nil)
        #expect(TimerFinishedDraw.from(line: " " + line + " ") != nil)
        #expect(TimerFinishedDraw.from(line: "\t" + line + "\r") != nil)
        #expect(TimerFinishedDraw.from(line: "\u{00A0}" + line + "\u{00A0}") != nil)
        #expect(TimerFinishedDraw.from(line: "\n" + line) != nil)
        #expect(TimerFinishedDraw.from(line: line) != nil)
        let planned = TimerFinishedDraw.from(line: " \t" + line + "\r\n")
        #expect(planned != nil)
        #expect(planned?.boltCaption(at: 0) == "Timer")
        #expect(planned?.boltCaption(at: ExplainBeatSchedule.gap) == "Time's up")
    }
}
