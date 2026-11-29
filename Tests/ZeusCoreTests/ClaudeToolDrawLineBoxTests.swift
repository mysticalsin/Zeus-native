import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the line trim inside `ClaudeToolDraw.from`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Claude tool line box")
struct ClaudeToolDrawLineBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(ClaudeToolDrawLineBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(ClaudeToolDrawLineBox.blankScalars.count == 5)
        #expect(ClaudeToolDrawLineBox.blankScalars.contains(" "))
        #expect(ClaudeToolDrawLineBox.blankScalars.contains("\t"))
        #expect(ClaudeToolDrawLineBox.blankScalars.contains("\n"))
        #expect(ClaudeToolDrawLineBox.blankScalars.contains("\r"))
        #expect(ClaudeToolDrawLineBox.blankScalars.contains("\u{00A0}"))
        #expect(!ClaudeToolDrawLineBox.blankScalars.contains("\u{200B}"))
        #expect(!ClaudeToolDrawLineBox.blankScalars.contains("\u{000B}"))
        #expect(!ClaudeToolDrawLineBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedLine() {
        #expect(ClaudeToolDrawLineBox.trimmedLine("\u{200B}") == "\u{200B}")
        #expect(ClaudeToolDrawLineBox.trimmedLine(" \u{200B} ") == "\u{200B}")
        #expect(ClaudeToolDrawLineBox.trimmedLine("\t\u{200B}\n") == "\u{200B}")
        #expect(ClaudeToolDrawLineBox.trimmedLine("\u{200B}Fail") == "\u{200B}Fail")
        #expect(ClaudeToolDrawLineBox.trimmedLine("Fail\u{200B}") == "Fail\u{200B}")
        #expect(ClaudeToolDrawLineBox.trimmedLine("H\u{200B}i") == "H\u{200B}i")
        #expect(ClaudeToolDrawLineBox.trimmedLine(" \t\n\r\u{00A0}") == "")
        #expect(ClaudeToolDrawLineBox.trimmedLine("") == "")
        #expect(ClaudeToolDrawLineBox.trimmedLine("\u{000B}Fail") == "\u{000B}Fail")
        #expect(ClaudeToolDrawLineBox.trimmedLine("\u{3000}Fail") == "\u{3000}Fail")
        #expect(ClaudeToolDrawLineBox.trimmedLine(" \tFail\r\n") == "Fail")
        #expect(ClaudeToolDrawLineBox.trimmedLine("\u{00A0}Fail\u{00A0}") == "Fail")
        #expect(ClaudeToolDrawLineBox.trimmedLine("Fail") == "Fail")
        #expect(ClaudeToolDrawLineBox.trimmedLine("\n") == "")
        #expect(ClaudeToolDrawLineBox.trimmedLine("\r") == "")
        #expect(ClaudeToolDrawLineBox.trimmedLine("\n\u{200B}\r") == "\u{200B}")
        #expect(ClaudeToolDrawLineBox.trimmedLine("\n\u{200B}\n") == "\u{200B}")
        #expect(ClaudeToolDrawLineBox.trimmedLine("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
    }

    @Test func aZeroWidthSpaceStaysOffTheClaudeLine() {
        let line = ClaudeToolDraw.line
        #expect(ClaudeToolDraw.from(line: "\u{200B}" + line) == nil)
        #expect(ClaudeToolDraw.from(line: line + "\u{200B}") == nil)
        #expect(ClaudeToolDraw.from(line: " \u{200B}" + line) == nil)
        #expect(ClaudeToolDraw.from(line: "\u{000B}" + line) == nil)
        #expect(ClaudeToolDraw.from(line: "\u{3000}" + line) == nil)
        #expect(ClaudeToolDraw.from(line: "\u{200B}") == nil)
        #expect(ClaudeToolDraw.from(line: " " + line + " ") != nil)
        #expect(ClaudeToolDraw.from(line: "\t" + line + "\r") != nil)
        #expect(ClaudeToolDraw.from(line: "\u{00A0}" + line + "\u{00A0}") != nil)
        #expect(ClaudeToolDraw.from(line: "\n" + line) != nil)
        #expect(ClaudeToolDraw.from(line: line) != nil)
        let planned = ClaudeToolDraw.from(line: " \t" + line + "\r\n")
        #expect(planned != nil)
        #expect(planned?.boltCaption(at: 0) == "Claude")
    }
}
