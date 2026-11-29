import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the line trim inside `LinkMissDraw.from`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Link miss line box")
struct LinkMissDrawLineBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(LinkMissDrawLineBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(LinkMissDrawLineBox.blankScalars.count == 5)
        #expect(LinkMissDrawLineBox.blankScalars.contains(" "))
        #expect(LinkMissDrawLineBox.blankScalars.contains("\t"))
        #expect(LinkMissDrawLineBox.blankScalars.contains("\n"))
        #expect(LinkMissDrawLineBox.blankScalars.contains("\r"))
        #expect(LinkMissDrawLineBox.blankScalars.contains("\u{00A0}"))
        #expect(!LinkMissDrawLineBox.blankScalars.contains("\u{200B}"))
        #expect(!LinkMissDrawLineBox.blankScalars.contains("\u{000B}"))
        #expect(!LinkMissDrawLineBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedLine() {
        #expect(LinkMissDrawLineBox.trimmedLine("\u{200B}") == "\u{200B}")
        #expect(LinkMissDrawLineBox.trimmedLine(" \u{200B} ") == "\u{200B}")
        #expect(LinkMissDrawLineBox.trimmedLine("\t\u{200B}\n") == "\u{200B}")
        #expect(LinkMissDrawLineBox.trimmedLine("\u{200B}Link") == "\u{200B}Link")
        #expect(LinkMissDrawLineBox.trimmedLine("Link\u{200B}") == "Link\u{200B}")
        #expect(LinkMissDrawLineBox.trimmedLine("L\u{200B}ink") == "L\u{200B}ink")
        #expect(LinkMissDrawLineBox.trimmedLine(" \t\n\r\u{00A0}") == "")
        #expect(LinkMissDrawLineBox.trimmedLine("") == "")
        #expect(LinkMissDrawLineBox.trimmedLine("\u{000B}Link") == "\u{000B}Link")
        #expect(LinkMissDrawLineBox.trimmedLine("\u{3000}Link") == "\u{3000}Link")
        #expect(LinkMissDrawLineBox.trimmedLine(" \tLink\r\n") == "Link")
        #expect(LinkMissDrawLineBox.trimmedLine("\u{00A0}Link\u{00A0}") == "Link")
        #expect(LinkMissDrawLineBox.trimmedLine("Link") == "Link")
        #expect(LinkMissDrawLineBox.trimmedLine("\n") == "")
        #expect(LinkMissDrawLineBox.trimmedLine("\r") == "")
        #expect(LinkMissDrawLineBox.trimmedLine("\n\u{200B}\r") == "\u{200B}")
        #expect(LinkMissDrawLineBox.trimmedLine("\n\u{200B}\n") == "\u{200B}")
        #expect(LinkMissDrawLineBox.trimmedLine("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
    }

    @Test func aZeroWidthSpaceStaysOffTheLinkLine() {
        let line = LinkMissDraw.line
        #expect(LinkMissDraw.from(line: "\u{200B}" + line) == nil)
        #expect(LinkMissDraw.from(line: line + "\u{200B}") == nil)
        #expect(LinkMissDraw.from(line: " \u{200B}" + line) == nil)
        #expect(LinkMissDraw.from(line: "\u{000B}" + line) == nil)
        #expect(LinkMissDraw.from(line: "\u{3000}" + line) == nil)
        #expect(LinkMissDraw.from(line: "\u{200B}") == nil)
        #expect(LinkMissDraw.from(line: " " + line + " ") != nil)
        #expect(LinkMissDraw.from(line: "\t" + line + "\r") != nil)
        #expect(LinkMissDraw.from(line: "\u{00A0}" + line + "\u{00A0}") != nil)
        #expect(LinkMissDraw.from(line: "\n" + line) != nil)
        #expect(LinkMissDraw.from(line: line) != nil)
        let planned = LinkMissDraw.from(line: " \t" + line + "\r\n")
        #expect(planned != nil)
        #expect(planned?.boltCaption(at: 0) == "Link")
    }
}
