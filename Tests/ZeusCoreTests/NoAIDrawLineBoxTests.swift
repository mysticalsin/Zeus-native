import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the line trim inside `NoAIDraw.from`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("No AI line box")
struct NoAIDrawLineBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(NoAIDrawLineBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(NoAIDrawLineBox.blankScalars.count == 5)
        #expect(NoAIDrawLineBox.blankScalars.contains(" "))
        #expect(NoAIDrawLineBox.blankScalars.contains("\t"))
        #expect(NoAIDrawLineBox.blankScalars.contains("\n"))
        #expect(NoAIDrawLineBox.blankScalars.contains("\r"))
        #expect(NoAIDrawLineBox.blankScalars.contains("\u{00A0}"))
        #expect(!NoAIDrawLineBox.blankScalars.contains("\u{200B}"))
        #expect(!NoAIDrawLineBox.blankScalars.contains("\u{000B}"))
        #expect(!NoAIDrawLineBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedLine() {
        #expect(NoAIDrawLineBox.trimmedLine("\u{200B}") == "\u{200B}")
        #expect(NoAIDrawLineBox.trimmedLine(" \u{200B} ") == "\u{200B}")
        #expect(NoAIDrawLineBox.trimmedLine("\t\u{200B}\n") == "\u{200B}")
        #expect(NoAIDrawLineBox.trimmedLine("\u{200B}Connect") == "\u{200B}Connect")
        #expect(NoAIDrawLineBox.trimmedLine("Connect\u{200B}") == "Connect\u{200B}")
        #expect(NoAIDrawLineBox.trimmedLine("H\u{200B}i") == "H\u{200B}i")
        #expect(NoAIDrawLineBox.trimmedLine(" \t\n\r\u{00A0}") == "")
        #expect(NoAIDrawLineBox.trimmedLine("") == "")
        #expect(NoAIDrawLineBox.trimmedLine("\u{000B}Connect") == "\u{000B}Connect")
        #expect(NoAIDrawLineBox.trimmedLine("\u{3000}Connect") == "\u{3000}Connect")
        #expect(NoAIDrawLineBox.trimmedLine(" \tConnect\r\n") == "Connect")
        #expect(NoAIDrawLineBox.trimmedLine("\u{00A0}Connect\u{00A0}") == "Connect")
        #expect(NoAIDrawLineBox.trimmedLine("Connect") == "Connect")
        #expect(NoAIDrawLineBox.trimmedLine("\n") == "")
        #expect(NoAIDrawLineBox.trimmedLine("\r") == "")
        #expect(NoAIDrawLineBox.trimmedLine("\n\u{200B}\r") == "\u{200B}")
        #expect(NoAIDrawLineBox.trimmedLine("\n\u{200B}\n") == "\u{200B}")
        #expect(NoAIDrawLineBox.trimmedLine("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(NoAIDrawLineBox.trimmedLine("a\nb") == "a\nb")
    }

    @Test func aZeroWidthSpaceStaysOffTheNoAILine() {
        let line = NoAIDraw.line
        #expect(NoAIDraw.from(line: "\u{200B}" + line) == nil)
        #expect(NoAIDraw.from(line: line + "\u{200B}") == nil)
        #expect(NoAIDraw.from(line: " \u{200B}" + line) == nil)
        #expect(NoAIDraw.from(line: "\u{000B}" + line) == nil)
        #expect(NoAIDraw.from(line: "\u{3000}" + line) == nil)
        #expect(NoAIDraw.from(line: "\u{200B}") == nil)
        #expect(NoAIDraw.from(line: " " + line + " ") != nil)
        #expect(NoAIDraw.from(line: "\t" + line + "\r") != nil)
        #expect(NoAIDraw.from(line: "\u{00A0}" + line + "\u{00A0}") != nil)
        #expect(NoAIDraw.from(line: "\n" + line) != nil)
        #expect(NoAIDraw.from(line: line) != nil)
        let planned = NoAIDraw.from(line: " \t" + line + "\r\n")
        #expect(planned != nil)
        #expect(planned?.boltCaption(at: 0) == "Browser")
    }
}
