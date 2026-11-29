import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the line trim inside `NoTabDraw.from`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("No tab line box")
struct NoTabDrawLineBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(NoTabDrawLineBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(NoTabDrawLineBox.blankScalars.count == 5)
        #expect(NoTabDrawLineBox.blankScalars.contains(" "))
        #expect(NoTabDrawLineBox.blankScalars.contains("\t"))
        #expect(NoTabDrawLineBox.blankScalars.contains("\n"))
        #expect(NoTabDrawLineBox.blankScalars.contains("\r"))
        #expect(NoTabDrawLineBox.blankScalars.contains("\u{00A0}"))
        #expect(!NoTabDrawLineBox.blankScalars.contains("\u{200B}"))
        #expect(!NoTabDrawLineBox.blankScalars.contains("\u{000B}"))
        #expect(!NoTabDrawLineBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedLine() {
        #expect(NoTabDrawLineBox.trimmedLine("\u{200B}") == "\u{200B}")
        #expect(NoTabDrawLineBox.trimmedLine(" \u{200B} ") == "\u{200B}")
        #expect(NoTabDrawLineBox.trimmedLine("\t\u{200B}\n") == "\u{200B}")
        #expect(NoTabDrawLineBox.trimmedLine("\u{200B}Chrome") == "\u{200B}Chrome")
        #expect(NoTabDrawLineBox.trimmedLine("Chrome\u{200B}") == "Chrome\u{200B}")
        #expect(NoTabDrawLineBox.trimmedLine("H\u{200B}i") == "H\u{200B}i")
        #expect(NoTabDrawLineBox.trimmedLine(" \t\n\r\u{00A0}") == "")
        #expect(NoTabDrawLineBox.trimmedLine("") == "")
        #expect(NoTabDrawLineBox.trimmedLine("\u{000B}Chrome") == "\u{000B}Chrome")
        #expect(NoTabDrawLineBox.trimmedLine("\u{3000}Chrome") == "\u{3000}Chrome")
        #expect(NoTabDrawLineBox.trimmedLine(" \tChrome\r\n") == "Chrome")
        #expect(NoTabDrawLineBox.trimmedLine("\u{00A0}Chrome\u{00A0}") == "Chrome")
        #expect(NoTabDrawLineBox.trimmedLine("Chrome") == "Chrome")
        #expect(NoTabDrawLineBox.trimmedLine("\n") == "")
        #expect(NoTabDrawLineBox.trimmedLine("\r") == "")
        #expect(NoTabDrawLineBox.trimmedLine("\n\u{200B}\r") == "\u{200B}")
        #expect(NoTabDrawLineBox.trimmedLine("\n\u{200B}\n") == "\u{200B}")
        #expect(NoTabDrawLineBox.trimmedLine("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(NoTabDrawLineBox.trimmedLine("a\nb") == "a\nb")
    }

    @Test func aZeroWidthSpaceStaysOffTheNoTabLine() {
        let line = NoTabDraw.line
        #expect(NoTabDraw.from(line: "\u{200B}" + line) == nil)
        #expect(NoTabDraw.from(line: line + "\u{200B}") == nil)
        #expect(NoTabDraw.from(line: " \u{200B}" + line) == nil)
        #expect(NoTabDraw.from(line: "\u{000B}" + line) == nil)
        #expect(NoTabDraw.from(line: "\u{3000}" + line) == nil)
        #expect(NoTabDraw.from(line: "\u{200B}") == nil)
        #expect(NoTabDraw.from(line: " " + line + " ") != nil)
        #expect(NoTabDraw.from(line: "\t" + line + "\r") != nil)
        #expect(NoTabDraw.from(line: "\u{00A0}" + line + "\u{00A0}") != nil)
        #expect(NoTabDraw.from(line: "\n" + line) != nil)
        #expect(NoTabDraw.from(line: line) != nil)
        let planned = NoTabDraw.from(line: " \t" + line + "\r\n")
        #expect(planned != nil)
        #expect(planned?.boltCaption(at: 0) == "Chrome")
    }
}
