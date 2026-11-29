import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the line trim inside `CalendarAccessDraw.from`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Calendar access line box")
struct CalendarAccessDrawLineBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(CalendarAccessDrawLineBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(CalendarAccessDrawLineBox.blankScalars.count == 5)
        #expect(CalendarAccessDrawLineBox.blankScalars.contains(" "))
        #expect(CalendarAccessDrawLineBox.blankScalars.contains("\t"))
        #expect(CalendarAccessDrawLineBox.blankScalars.contains("\n"))
        #expect(CalendarAccessDrawLineBox.blankScalars.contains("\r"))
        #expect(CalendarAccessDrawLineBox.blankScalars.contains("\u{00A0}"))
        #expect(!CalendarAccessDrawLineBox.blankScalars.contains("\u{200B}"))
        #expect(!CalendarAccessDrawLineBox.blankScalars.contains("\u{000B}"))
        #expect(!CalendarAccessDrawLineBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedLine() {
        #expect(CalendarAccessDrawLineBox.trimmedLine("\u{200B}") == "\u{200B}")
        #expect(CalendarAccessDrawLineBox.trimmedLine(" \u{200B} ") == "\u{200B}")
        #expect(CalendarAccessDrawLineBox.trimmedLine("\t\u{200B}\n") == "\u{200B}")
        #expect(CalendarAccessDrawLineBox.trimmedLine("\u{200B}Access") == "\u{200B}Access")
        #expect(CalendarAccessDrawLineBox.trimmedLine("Access\u{200B}") == "Access\u{200B}")
        #expect(CalendarAccessDrawLineBox.trimmedLine("H\u{200B}i") == "H\u{200B}i")
        #expect(CalendarAccessDrawLineBox.trimmedLine(" \t\n\r\u{00A0}") == "")
        #expect(CalendarAccessDrawLineBox.trimmedLine("") == "")
        #expect(CalendarAccessDrawLineBox.trimmedLine("\u{000B}Access") == "\u{000B}Access")
        #expect(CalendarAccessDrawLineBox.trimmedLine("\u{3000}Access") == "\u{3000}Access")
        #expect(CalendarAccessDrawLineBox.trimmedLine(" \tAccess\r\n") == "Access")
        #expect(CalendarAccessDrawLineBox.trimmedLine("\u{00A0}Access\u{00A0}") == "Access")
        #expect(CalendarAccessDrawLineBox.trimmedLine("Access") == "Access")
        #expect(CalendarAccessDrawLineBox.trimmedLine("\n") == "")
        #expect(CalendarAccessDrawLineBox.trimmedLine("\r") == "")
        #expect(CalendarAccessDrawLineBox.trimmedLine("\n\u{200B}\r") == "\u{200B}")
        #expect(CalendarAccessDrawLineBox.trimmedLine("\n\u{200B}\n") == "\u{200B}")
        #expect(CalendarAccessDrawLineBox.trimmedLine("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
    }

    @Test func aZeroWidthSpaceStaysOffTheAccessLine() {
        let line = CalendarAccessDraw.line
        #expect(CalendarAccessDraw.from(line: "\u{200B}" + line) == nil)
        #expect(CalendarAccessDraw.from(line: line + "\u{200B}") == nil)
        #expect(CalendarAccessDraw.from(line: " \u{200B}" + line) == nil)
        #expect(CalendarAccessDraw.from(line: "\u{000B}" + line) == nil)
        #expect(CalendarAccessDraw.from(line: "\u{3000}" + line) == nil)
        #expect(CalendarAccessDraw.from(line: "\u{200B}") == nil)
        #expect(CalendarAccessDraw.from(line: " " + line + " ") != nil)
        #expect(CalendarAccessDraw.from(line: "\t" + line + "\r") != nil)
        #expect(CalendarAccessDraw.from(line: "\u{00A0}" + line + "\u{00A0}") != nil)
        #expect(CalendarAccessDraw.from(line: "\n" + line) != nil)
        #expect(CalendarAccessDraw.from(line: line) != nil)
        let planned = CalendarAccessDraw.from(line: " \t" + line + "\r\n")
        #expect(planned != nil)
        #expect(planned?.boltCaption(at: 0) == "Calendar")
    }
}
