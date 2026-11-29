import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the line trim inside `TodoMissDraw.from`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("To-do miss line box")
struct TodoMissDrawLineBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(TodoMissDrawLineBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(TodoMissDrawLineBox.blankScalars.count == 5)
        #expect(TodoMissDrawLineBox.blankScalars.contains(" "))
        #expect(TodoMissDrawLineBox.blankScalars.contains("\t"))
        #expect(TodoMissDrawLineBox.blankScalars.contains("\n"))
        #expect(TodoMissDrawLineBox.blankScalars.contains("\r"))
        #expect(TodoMissDrawLineBox.blankScalars.contains("\u{00A0}"))
        #expect(!TodoMissDrawLineBox.blankScalars.contains("\u{200B}"))
        #expect(!TodoMissDrawLineBox.blankScalars.contains("\u{000B}"))
        #expect(!TodoMissDrawLineBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedLine() {
        let line = TodoMissDraw.line
        #expect(TodoMissDrawLineBox.trimmedLine("\u{200B}") == "\u{200B}")
        #expect(TodoMissDrawLineBox.trimmedLine(" \u{200B} ") == "\u{200B}")
        #expect(TodoMissDrawLineBox.trimmedLine("\t\u{200B}\n") == "\u{200B}")
        #expect(TodoMissDrawLineBox.trimmedLine("\u{200B}" + line) == "\u{200B}" + line)
        #expect(TodoMissDrawLineBox.trimmedLine(line + "\u{200B}") == line + "\u{200B}")
        #expect(TodoMissDrawLineBox.trimmedLine("I couldn't\u{200B} add that to-do.") == "I couldn't\u{200B} add that to-do.")
        #expect(TodoMissDrawLineBox.trimmedLine(" \t\n\r\u{00A0}") == "")
        #expect(TodoMissDrawLineBox.trimmedLine("") == "")
        #expect(TodoMissDrawLineBox.trimmedLine("\u{000B}" + line) == "\u{000B}" + line)
        #expect(TodoMissDrawLineBox.trimmedLine("\u{3000}" + line) == "\u{3000}" + line)
        #expect(TodoMissDrawLineBox.trimmedLine(" \t" + line + "\r\n") == line)
        #expect(TodoMissDrawLineBox.trimmedLine("\u{00A0}" + line + "\u{00A0}") == line)
        #expect(TodoMissDrawLineBox.trimmedLine(line) == line)
        #expect(TodoMissDrawLineBox.trimmedLine("\n") == "")
        #expect(TodoMissDrawLineBox.trimmedLine("\r") == "")
        #expect(TodoMissDrawLineBox.trimmedLine("\n\u{200B}\r") == "\u{200B}")
        #expect(TodoMissDrawLineBox.trimmedLine("\n\u{200B}\n") == "\u{200B}")
        #expect(TodoMissDrawLineBox.trimmedLine("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(TodoMissDrawLineBox.trimmedLine("\u{3000}") == "\u{3000}")
        #expect(TodoMissDrawLineBox.trimmedLine("\u{000B}") == "\u{000B}")
        #expect(TodoMissDrawLineBox.trimmedLine("a\nb") == "a\nb")
    }

    @Test func aZeroWidthSpaceStaysOffTheToDoMissLine() {
        let line = TodoMissDraw.line
        #expect(TodoMissDraw.from(line: "\u{200B}" + line) == nil)
        #expect(TodoMissDraw.from(line: line + "\u{200B}") == nil)
        #expect(TodoMissDraw.from(line: " \u{200B}" + line) == nil)
        #expect(TodoMissDraw.from(line: "\u{000B}" + line) == nil)
        #expect(TodoMissDraw.from(line: line + "\u{000B}") == nil)
        #expect(TodoMissDraw.from(line: "\u{3000}" + line) == nil)
        #expect(TodoMissDraw.from(line: line + "\u{3000}") == nil)
        #expect(TodoMissDraw.from(line: "\u{200B}") == nil)
        #expect(TodoMissDraw.from(line: " " + line + " ") != nil)
        #expect(TodoMissDraw.from(line: "\t" + line + "\r") != nil)
        #expect(TodoMissDraw.from(line: "\u{00A0}" + line + "\u{00A0}") != nil)
        #expect(TodoMissDraw.from(line: "\n" + line) != nil)
        #expect(TodoMissDraw.from(line: line) != nil)
        let planned = TodoMissDraw.from(line: " \t" + line + "\r\n")
        #expect(planned != nil)
        #expect(planned?.boltCaption(at: 0) == "To-do")
        #expect(planned?.boltCaption(at: ExplainBeatSchedule.gap) == "Not added")
    }
}
