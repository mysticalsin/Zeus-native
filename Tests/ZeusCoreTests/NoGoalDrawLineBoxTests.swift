import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the line trim inside `NoGoalDraw.from`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("No goal line box")
struct NoGoalDrawLineBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(NoGoalDrawLineBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(NoGoalDrawLineBox.blankScalars.count == 5)
        #expect(NoGoalDrawLineBox.blankScalars.contains(" "))
        #expect(NoGoalDrawLineBox.blankScalars.contains("\t"))
        #expect(NoGoalDrawLineBox.blankScalars.contains("\n"))
        #expect(NoGoalDrawLineBox.blankScalars.contains("\r"))
        #expect(NoGoalDrawLineBox.blankScalars.contains("\u{00A0}"))
        #expect(!NoGoalDrawLineBox.blankScalars.contains("\u{200B}"))
        #expect(!NoGoalDrawLineBox.blankScalars.contains("\u{000B}"))
        #expect(!NoGoalDrawLineBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedLine() {
        #expect(NoGoalDrawLineBox.trimmedLine("\u{200B}") == "\u{200B}")
        #expect(NoGoalDrawLineBox.trimmedLine(" \u{200B} ") == "\u{200B}")
        #expect(NoGoalDrawLineBox.trimmedLine("\t\u{200B}\n") == "\u{200B}")
        #expect(NoGoalDrawLineBox.trimmedLine("\u{200B}Goal") == "\u{200B}Goal")
        #expect(NoGoalDrawLineBox.trimmedLine("Goal\u{200B}") == "Goal\u{200B}")
        #expect(NoGoalDrawLineBox.trimmedLine("H\u{200B}i") == "H\u{200B}i")
        #expect(NoGoalDrawLineBox.trimmedLine(" \t\n\r\u{00A0}") == "")
        #expect(NoGoalDrawLineBox.trimmedLine("") == "")
        #expect(NoGoalDrawLineBox.trimmedLine("\u{000B}Goal") == "\u{000B}Goal")
        #expect(NoGoalDrawLineBox.trimmedLine("\u{3000}Goal") == "\u{3000}Goal")
        #expect(NoGoalDrawLineBox.trimmedLine(" \tGoal\r\n") == "Goal")
        #expect(NoGoalDrawLineBox.trimmedLine("\u{00A0}Goal\u{00A0}") == "Goal")
        #expect(NoGoalDrawLineBox.trimmedLine("Goal") == "Goal")
        #expect(NoGoalDrawLineBox.trimmedLine("\n") == "")
        #expect(NoGoalDrawLineBox.trimmedLine("\r") == "")
        #expect(NoGoalDrawLineBox.trimmedLine("\n\u{200B}\r") == "\u{200B}")
        #expect(NoGoalDrawLineBox.trimmedLine("\n\u{200B}\n") == "\u{200B}")
        #expect(NoGoalDrawLineBox.trimmedLine("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(NoGoalDrawLineBox.trimmedLine("a\nb") == "a\nb")
    }

    @Test func aZeroWidthSpaceStaysOffTheNoGoalLine() {
        let line = NoGoalDraw.line
        #expect(NoGoalDraw.from(line: "\u{200B}" + line) == nil)
        #expect(NoGoalDraw.from(line: line + "\u{200B}") == nil)
        #expect(NoGoalDraw.from(line: " \u{200B}" + line) == nil)
        #expect(NoGoalDraw.from(line: "\u{000B}" + line) == nil)
        #expect(NoGoalDraw.from(line: "\u{3000}" + line) == nil)
        #expect(NoGoalDraw.from(line: "\u{200B}") == nil)
        #expect(NoGoalDraw.from(line: " " + line + " ") != nil)
        #expect(NoGoalDraw.from(line: "\t" + line + "\r") != nil)
        #expect(NoGoalDraw.from(line: "\u{00A0}" + line + "\u{00A0}") != nil)
        #expect(NoGoalDraw.from(line: "\n" + line) != nil)
        #expect(NoGoalDraw.from(line: line) != nil)
        let planned = NoGoalDraw.from(line: " \t" + line + "\r\n")
        #expect(planned != nil)
        #expect(planned?.boltCaption(at: 0) == "Goal")
    }
}
