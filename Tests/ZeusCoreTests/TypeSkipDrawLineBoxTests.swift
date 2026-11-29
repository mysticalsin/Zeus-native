import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the line trim inside `TypeSkipDraw.from`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Type skip line box")
struct TypeSkipDrawLineBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(TypeSkipDrawLineBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(TypeSkipDrawLineBox.blankScalars.count == 5)
        #expect(TypeSkipDrawLineBox.blankScalars.contains(" "))
        #expect(TypeSkipDrawLineBox.blankScalars.contains("\t"))
        #expect(TypeSkipDrawLineBox.blankScalars.contains("\n"))
        #expect(TypeSkipDrawLineBox.blankScalars.contains("\r"))
        #expect(TypeSkipDrawLineBox.blankScalars.contains("\u{00A0}"))
        #expect(!TypeSkipDrawLineBox.blankScalars.contains("\u{200B}"))
        #expect(!TypeSkipDrawLineBox.blankScalars.contains("\u{000B}"))
        #expect(!TypeSkipDrawLineBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedLine() {
        let line = TypeSkipDraw.line
        #expect(TypeSkipDrawLineBox.trimmedLine("\u{200B}") == "\u{200B}")
        #expect(TypeSkipDrawLineBox.trimmedLine(" \u{200B} ") == "\u{200B}")
        #expect(TypeSkipDrawLineBox.trimmedLine("\t\u{200B}\n") == "\u{200B}")
        #expect(TypeSkipDrawLineBox.trimmedLine("\u{200B}" + line) == "\u{200B}" + line)
        #expect(TypeSkipDrawLineBox.trimmedLine(line + "\u{200B}") == line + "\u{200B}")
        #expect(TypeSkipDrawLineBox.trimmedLine("Okay, I didn't\u{200B} type anything.") == "Okay, I didn't\u{200B} type anything.")
        #expect(TypeSkipDrawLineBox.trimmedLine(" \t\n\r\u{00A0}") == "")
        #expect(TypeSkipDrawLineBox.trimmedLine("") == "")
        #expect(TypeSkipDrawLineBox.trimmedLine("\u{000B}" + line) == "\u{000B}" + line)
        #expect(TypeSkipDrawLineBox.trimmedLine("\u{3000}" + line) == "\u{3000}" + line)
        #expect(TypeSkipDrawLineBox.trimmedLine(" \t" + line + "\r\n") == line)
        #expect(TypeSkipDrawLineBox.trimmedLine("\u{00A0}" + line + "\u{00A0}") == line)
        #expect(TypeSkipDrawLineBox.trimmedLine(line) == line)
        #expect(TypeSkipDrawLineBox.trimmedLine("\n") == "")
        #expect(TypeSkipDrawLineBox.trimmedLine("\r") == "")
        #expect(TypeSkipDrawLineBox.trimmedLine("\n\u{200B}\r") == "\u{200B}")
        #expect(TypeSkipDrawLineBox.trimmedLine("\n\u{200B}\n") == "\u{200B}")
        #expect(TypeSkipDrawLineBox.trimmedLine("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(TypeSkipDrawLineBox.trimmedLine("\u{3000}") == "\u{3000}")
        #expect(TypeSkipDrawLineBox.trimmedLine("\u{000B}") == "\u{000B}")
        #expect(TypeSkipDrawLineBox.trimmedLine("a\nb") == "a\nb")
    }

    @Test func aZeroWidthSpaceStaysOffTheTypeSkipLine() {
        let line = TypeSkipDraw.line
        #expect(TypeSkipDraw.from(line: "\u{200B}" + line) == nil)
        #expect(TypeSkipDraw.from(line: line + "\u{200B}") == nil)
        #expect(TypeSkipDraw.from(line: " \u{200B}" + line) == nil)
        #expect(TypeSkipDraw.from(line: "\u{000B}" + line) == nil)
        #expect(TypeSkipDraw.from(line: line + "\u{000B}") == nil)
        #expect(TypeSkipDraw.from(line: "\u{3000}" + line) == nil)
        #expect(TypeSkipDraw.from(line: line + "\u{3000}") == nil)
        #expect(TypeSkipDraw.from(line: "\u{200B}") == nil)
        #expect(TypeSkipDraw.from(line: " " + line + " ") != nil)
        #expect(TypeSkipDraw.from(line: "\t" + line + "\r") != nil)
        #expect(TypeSkipDraw.from(line: "\u{00A0}" + line + "\u{00A0}") != nil)
        #expect(TypeSkipDraw.from(line: "\n" + line) != nil)
        #expect(TypeSkipDraw.from(line: line) != nil)
        let planned = TypeSkipDraw.from(line: " \t" + line + "\r\n")
        #expect(planned != nil)
        #expect(planned?.boltCaption(at: 0) == "Type")
        #expect(planned?.boltCaption(at: ExplainBeatSchedule.gap) == "No")
    }
}
