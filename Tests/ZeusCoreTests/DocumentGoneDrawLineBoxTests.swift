import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the line trim inside `DocumentGoneDraw.from`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Document gone line box")
struct DocumentGoneDrawLineBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(DocumentGoneDrawLineBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(DocumentGoneDrawLineBox.blankScalars.count == 5)
        #expect(DocumentGoneDrawLineBox.blankScalars.contains(" "))
        #expect(DocumentGoneDrawLineBox.blankScalars.contains("\t"))
        #expect(DocumentGoneDrawLineBox.blankScalars.contains("\n"))
        #expect(DocumentGoneDrawLineBox.blankScalars.contains("\r"))
        #expect(DocumentGoneDrawLineBox.blankScalars.contains("\u{00A0}"))
        #expect(!DocumentGoneDrawLineBox.blankScalars.contains("\u{200B}"))
        #expect(!DocumentGoneDrawLineBox.blankScalars.contains("\u{000B}"))
        #expect(!DocumentGoneDrawLineBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedLine() {
        #expect(DocumentGoneDrawLineBox.trimmedLine("\u{200B}") == "\u{200B}")
        #expect(DocumentGoneDrawLineBox.trimmedLine(" \u{200B} ") == "\u{200B}")
        #expect(DocumentGoneDrawLineBox.trimmedLine("\t\u{200B}\n") == "\u{200B}")
        #expect(DocumentGoneDrawLineBox.trimmedLine("\u{200B}Gone") == "\u{200B}Gone")
        #expect(DocumentGoneDrawLineBox.trimmedLine("Gone\u{200B}") == "Gone\u{200B}")
        #expect(DocumentGoneDrawLineBox.trimmedLine("G\u{200B}one") == "G\u{200B}one")
        #expect(DocumentGoneDrawLineBox.trimmedLine(" \t\n\r\u{00A0}") == "")
        #expect(DocumentGoneDrawLineBox.trimmedLine("") == "")
        #expect(DocumentGoneDrawLineBox.trimmedLine("\u{000B}Gone") == "\u{000B}Gone")
        #expect(DocumentGoneDrawLineBox.trimmedLine("\u{3000}Gone") == "\u{3000}Gone")
        #expect(DocumentGoneDrawLineBox.trimmedLine(" \tGone\r\n") == "Gone")
        #expect(DocumentGoneDrawLineBox.trimmedLine("\u{00A0}Gone\u{00A0}") == "Gone")
        #expect(DocumentGoneDrawLineBox.trimmedLine("Gone") == "Gone")
        #expect(DocumentGoneDrawLineBox.trimmedLine("\n") == "")
        #expect(DocumentGoneDrawLineBox.trimmedLine("\r") == "")
        #expect(DocumentGoneDrawLineBox.trimmedLine("\n\u{200B}\r") == "\u{200B}")
        #expect(DocumentGoneDrawLineBox.trimmedLine("\n\u{200B}\n") == "\u{200B}")
        #expect(DocumentGoneDrawLineBox.trimmedLine("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
    }

    @Test func aZeroWidthSpaceStaysOffTheGoneLine() {
        let line = DocumentGoneDraw.line
        #expect(DocumentGoneDraw.from(line: "\u{200B}" + line) == nil)
        #expect(DocumentGoneDraw.from(line: line + "\u{200B}") == nil)
        #expect(DocumentGoneDraw.from(line: " \u{200B}" + line) == nil)
        #expect(DocumentGoneDraw.from(line: "\u{000B}" + line) == nil)
        #expect(DocumentGoneDraw.from(line: "\u{3000}" + line) == nil)
        #expect(DocumentGoneDraw.from(line: "\u{200B}") == nil)
        #expect(DocumentGoneDraw.from(line: " " + line + " ") != nil)
        #expect(DocumentGoneDraw.from(line: "\t" + line + "\r") != nil)
        #expect(DocumentGoneDraw.from(line: "\u{00A0}" + line + "\u{00A0}") != nil)
        #expect(DocumentGoneDraw.from(line: "\n" + line) != nil)
        #expect(DocumentGoneDraw.from(line: line) != nil)
        let planned = DocumentGoneDraw.from(line: " \t" + line + "\r\n")
        #expect(planned != nil)
        #expect(planned?.boltCaption(at: 0) == "Document")
    }
}
