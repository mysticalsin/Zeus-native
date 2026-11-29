import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the line trim inside `ElementMissDraw.from`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Element miss line box")
struct ElementMissDrawLineBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(ElementMissDrawLineBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(ElementMissDrawLineBox.blankScalars.count == 5)
        #expect(ElementMissDrawLineBox.blankScalars.contains(" "))
        #expect(ElementMissDrawLineBox.blankScalars.contains("\t"))
        #expect(ElementMissDrawLineBox.blankScalars.contains("\n"))
        #expect(ElementMissDrawLineBox.blankScalars.contains("\r"))
        #expect(ElementMissDrawLineBox.blankScalars.contains("\u{00A0}"))
        #expect(!ElementMissDrawLineBox.blankScalars.contains("\u{200B}"))
        #expect(!ElementMissDrawLineBox.blankScalars.contains("\u{000B}"))
        #expect(!ElementMissDrawLineBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedLine() {
        #expect(ElementMissDrawLineBox.trimmedLine("\u{200B}") == "\u{200B}")
        #expect(ElementMissDrawLineBox.trimmedLine(" \u{200B} ") == "\u{200B}")
        #expect(ElementMissDrawLineBox.trimmedLine("\t\u{200B}\n") == "\u{200B}")
        #expect(ElementMissDrawLineBox.trimmedLine("\u{200B}3") == "\u{200B}3")
        #expect(ElementMissDrawLineBox.trimmedLine("3\u{200B}") == "3\u{200B}")
        #expect(ElementMissDrawLineBox.trimmedLine("H\u{200B}i") == "H\u{200B}i")
        #expect(ElementMissDrawLineBox.trimmedLine(" \t\n\r\u{00A0}") == "")
        #expect(ElementMissDrawLineBox.trimmedLine("") == "")
        #expect(ElementMissDrawLineBox.trimmedLine("\u{000B}3") == "\u{000B}3")
        #expect(ElementMissDrawLineBox.trimmedLine("\u{3000}3") == "\u{3000}3")
        #expect(ElementMissDrawLineBox.trimmedLine(" \t3\r\n") == "3")
        #expect(ElementMissDrawLineBox.trimmedLine("\u{00A0}3\u{00A0}") == "3")
        #expect(ElementMissDrawLineBox.trimmedLine("3") == "3")
        #expect(ElementMissDrawLineBox.trimmedLine("\n") == "")
        #expect(ElementMissDrawLineBox.trimmedLine("\r") == "")
        #expect(ElementMissDrawLineBox.trimmedLine("\n\u{200B}\r") == "\u{200B}")
        #expect(ElementMissDrawLineBox.trimmedLine("\n\u{200B}\n") == "\u{200B}")
        #expect(ElementMissDrawLineBox.trimmedLine("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
    }

    @Test func aZeroWidthSpaceStaysOffTheElementLine() {
        let line = "There's no element 3 on this page."
        #expect(ElementMissDraw.from(line: "\u{200B}" + line) == nil)
        #expect(ElementMissDraw.from(line: line + "\u{200B}") == nil)
        #expect(ElementMissDraw.from(line: " \u{200B}" + line) == nil)
        #expect(ElementMissDraw.from(line: "\u{000B}" + line) == nil)
        #expect(ElementMissDraw.from(line: "\u{3000}" + line) == nil)
        #expect(ElementMissDraw.from(line: "\u{200B}") == nil)
        #expect(ElementMissDraw.from(line: " " + line + " ") != nil)
        #expect(ElementMissDraw.from(line: "\t" + line + "\r") != nil)
        #expect(ElementMissDraw.from(line: "\u{00A0}" + line + "\u{00A0}") != nil)
        #expect(ElementMissDraw.from(line: "\n" + line) != nil)
        #expect(ElementMissDraw.from(line: line) != nil)
        let planned = ElementMissDraw.from(line: " \t" + line + "\r\n")
        #expect(planned != nil)
        #expect(planned?.boltCaption(at: 0) == "Element")
        #expect(planned?.number == "3")
    }
}
