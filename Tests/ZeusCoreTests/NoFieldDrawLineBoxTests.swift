import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the line trim inside `NoFieldDraw.from`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("No field line box")
struct NoFieldDrawLineBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(NoFieldDrawLineBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(NoFieldDrawLineBox.blankScalars.count == 5)
        #expect(NoFieldDrawLineBox.blankScalars.contains(" "))
        #expect(NoFieldDrawLineBox.blankScalars.contains("\t"))
        #expect(NoFieldDrawLineBox.blankScalars.contains("\n"))
        #expect(NoFieldDrawLineBox.blankScalars.contains("\r"))
        #expect(NoFieldDrawLineBox.blankScalars.contains("\u{00A0}"))
        #expect(!NoFieldDrawLineBox.blankScalars.contains("\u{200B}"))
        #expect(!NoFieldDrawLineBox.blankScalars.contains("\u{000B}"))
        #expect(!NoFieldDrawLineBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedLine() {
        #expect(NoFieldDrawLineBox.trimmedLine("\u{200B}") == "\u{200B}")
        #expect(NoFieldDrawLineBox.trimmedLine(" \u{200B} ") == "\u{200B}")
        #expect(NoFieldDrawLineBox.trimmedLine("\t\u{200B}\n") == "\u{200B}")
        #expect(NoFieldDrawLineBox.trimmedLine("\u{200B}Field") == "\u{200B}Field")
        #expect(NoFieldDrawLineBox.trimmedLine("Field\u{200B}") == "Field\u{200B}")
        #expect(NoFieldDrawLineBox.trimmedLine("H\u{200B}i") == "H\u{200B}i")
        #expect(NoFieldDrawLineBox.trimmedLine(" \t\n\r\u{00A0}") == "")
        #expect(NoFieldDrawLineBox.trimmedLine("") == "")
        #expect(NoFieldDrawLineBox.trimmedLine("\u{000B}Field") == "\u{000B}Field")
        #expect(NoFieldDrawLineBox.trimmedLine("\u{3000}Field") == "\u{3000}Field")
        #expect(NoFieldDrawLineBox.trimmedLine(" \tField\r\n") == "Field")
        #expect(NoFieldDrawLineBox.trimmedLine("\u{00A0}Field\u{00A0}") == "Field")
        #expect(NoFieldDrawLineBox.trimmedLine("Field") == "Field")
        #expect(NoFieldDrawLineBox.trimmedLine("\n") == "")
        #expect(NoFieldDrawLineBox.trimmedLine("\r") == "")
        #expect(NoFieldDrawLineBox.trimmedLine("\n\u{200B}\r") == "\u{200B}")
        #expect(NoFieldDrawLineBox.trimmedLine("\n\u{200B}\n") == "\u{200B}")
        #expect(NoFieldDrawLineBox.trimmedLine("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(NoFieldDrawLineBox.trimmedLine("a\nb") == "a\nb")
    }

    @Test func aZeroWidthSpaceStaysOffTheNoFieldLine() {
        let line = NoFieldDraw.line
        #expect(NoFieldDraw.from(line: "\u{200B}" + line) == nil)
        #expect(NoFieldDraw.from(line: line + "\u{200B}") == nil)
        #expect(NoFieldDraw.from(line: " \u{200B}" + line) == nil)
        #expect(NoFieldDraw.from(line: "\u{000B}" + line) == nil)
        #expect(NoFieldDraw.from(line: "\u{3000}" + line) == nil)
        #expect(NoFieldDraw.from(line: "\u{200B}") == nil)
        #expect(NoFieldDraw.from(line: " " + line + " ") != nil)
        #expect(NoFieldDraw.from(line: "\t" + line + "\r") != nil)
        #expect(NoFieldDraw.from(line: "\u{00A0}" + line + "\u{00A0}") != nil)
        #expect(NoFieldDraw.from(line: "\n" + line) != nil)
        #expect(NoFieldDraw.from(line: line) != nil)
        let planned = NoFieldDraw.from(line: " \t" + line + "\r\n")
        #expect(planned != nil)
        #expect(planned?.boltCaption(at: 0) == "Field")
    }
}
