import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the line trim inside `ScrollRangeDraw.from`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Scroll range line box")
struct ScrollRangeDrawLineBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(ScrollRangeDrawLineBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(ScrollRangeDrawLineBox.blankScalars.count == 5)
        #expect(ScrollRangeDrawLineBox.blankScalars.contains(" "))
        #expect(ScrollRangeDrawLineBox.blankScalars.contains("\t"))
        #expect(ScrollRangeDrawLineBox.blankScalars.contains("\n"))
        #expect(ScrollRangeDrawLineBox.blankScalars.contains("\r"))
        #expect(ScrollRangeDrawLineBox.blankScalars.contains("\u{00A0}"))
        #expect(!ScrollRangeDrawLineBox.blankScalars.contains("\u{200B}"))
        #expect(!ScrollRangeDrawLineBox.blankScalars.contains("\u{000B}"))
        #expect(!ScrollRangeDrawLineBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedLine() {
        #expect(ScrollRangeDrawLineBox.trimmedLine("\u{200B}") == "\u{200B}")
        #expect(ScrollRangeDrawLineBox.trimmedLine(" \u{200B} ") == "\u{200B}")
        #expect(ScrollRangeDrawLineBox.trimmedLine("\t\u{200B}\n") == "\u{200B}")
        #expect(ScrollRangeDrawLineBox.trimmedLine("\u{200B}Scroll") == "\u{200B}Scroll")
        #expect(ScrollRangeDrawLineBox.trimmedLine("Scroll\u{200B}") == "Scroll\u{200B}")
        #expect(ScrollRangeDrawLineBox.trimmedLine("S\u{200B}croll") == "S\u{200B}croll")
        #expect(ScrollRangeDrawLineBox.trimmedLine(" \t\n\r\u{00A0}") == "")
        #expect(ScrollRangeDrawLineBox.trimmedLine("") == "")
        #expect(ScrollRangeDrawLineBox.trimmedLine("\u{000B}Scroll") == "\u{000B}Scroll")
        #expect(ScrollRangeDrawLineBox.trimmedLine("\u{3000}Scroll") == "\u{3000}Scroll")
        #expect(ScrollRangeDrawLineBox.trimmedLine(" \tScroll\r\n") == "Scroll")
        #expect(ScrollRangeDrawLineBox.trimmedLine("\u{00A0}Scroll\u{00A0}") == "Scroll")
        #expect(ScrollRangeDrawLineBox.trimmedLine("Scroll") == "Scroll")
        #expect(ScrollRangeDrawLineBox.trimmedLine("\n") == "")
        #expect(ScrollRangeDrawLineBox.trimmedLine("\r") == "")
        #expect(ScrollRangeDrawLineBox.trimmedLine("\n\u{200B}\r") == "\u{200B}")
        #expect(ScrollRangeDrawLineBox.trimmedLine("\n\u{200B}\n") == "\u{200B}")
        #expect(ScrollRangeDrawLineBox.trimmedLine("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(ScrollRangeDrawLineBox.trimmedLine("a\nb") == "a\nb")
    }

    @Test func aZeroWidthSpaceStaysOffTheRangeLine() {
        let line = ScrollRangeDraw.line
        #expect(ScrollRangeDraw.from(line: "\u{200B}" + line) == nil)
        #expect(ScrollRangeDraw.from(line: line + "\u{200B}") == nil)
        #expect(ScrollRangeDraw.from(line: " \u{200B}" + line) == nil)
        #expect(ScrollRangeDraw.from(line: "\u{000B}" + line) == nil)
        #expect(ScrollRangeDraw.from(line: "\u{3000}" + line) == nil)
        #expect(ScrollRangeDraw.from(line: "\u{200B}") == nil)
        #expect(ScrollRangeDraw.from(line: "\u{000B}") == nil)
        #expect(ScrollRangeDraw.from(line: "\u{3000}") == nil)
        #expect(ScrollRangeDraw.from(line: " " + line + " ") != nil)
        #expect(ScrollRangeDraw.from(line: "\t" + line + "\r") != nil)
        #expect(ScrollRangeDraw.from(line: "\u{00A0}" + line + "\u{00A0}") != nil)
        #expect(ScrollRangeDraw.from(line: "\n" + line) != nil)
        #expect(ScrollRangeDraw.from(line: line) != nil)
        let planned = ScrollRangeDraw.from(line: " \t" + line + "\r\n")
        #expect(planned != nil)
        #expect(planned?.boltCaption(at: 0) == "Scroll")
    }
}
