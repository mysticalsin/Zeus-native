import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the line trim inside `CalendarFailDraw.from`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Calendar fail line box")
struct CalendarFailDrawLineBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(CalendarFailDrawLineBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(CalendarFailDrawLineBox.blankScalars.count == 5)
        #expect(CalendarFailDrawLineBox.blankScalars.contains(" "))
        #expect(CalendarFailDrawLineBox.blankScalars.contains("\t"))
        #expect(CalendarFailDrawLineBox.blankScalars.contains("\n"))
        #expect(CalendarFailDrawLineBox.blankScalars.contains("\r"))
        #expect(CalendarFailDrawLineBox.blankScalars.contains("\u{00A0}"))
        #expect(!CalendarFailDrawLineBox.blankScalars.contains("\u{200B}"))
        #expect(!CalendarFailDrawLineBox.blankScalars.contains("\u{000B}"))
        #expect(!CalendarFailDrawLineBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedLine() {
        #expect(CalendarFailDrawLineBox.trimmedLine("\u{200B}") == "\u{200B}")
        #expect(CalendarFailDrawLineBox.trimmedLine(" \u{200B} ") == "\u{200B}")
        #expect(CalendarFailDrawLineBox.trimmedLine("\t\u{200B}\n") == "\u{200B}")
        #expect(CalendarFailDrawLineBox.trimmedLine("\u{200B}Fail") == "\u{200B}Fail")
        #expect(CalendarFailDrawLineBox.trimmedLine("Fail\u{200B}") == "Fail\u{200B}")
        #expect(CalendarFailDrawLineBox.trimmedLine("H\u{200B}i") == "H\u{200B}i")
        #expect(CalendarFailDrawLineBox.trimmedLine(" \t\n\r\u{00A0}") == "")
        #expect(CalendarFailDrawLineBox.trimmedLine("") == "")
        #expect(CalendarFailDrawLineBox.trimmedLine("\u{000B}Fail") == "\u{000B}Fail")
        #expect(CalendarFailDrawLineBox.trimmedLine("\u{3000}Fail") == "\u{3000}Fail")
        #expect(CalendarFailDrawLineBox.trimmedLine(" \tFail\r\n") == "Fail")
        #expect(CalendarFailDrawLineBox.trimmedLine("\u{00A0}Fail\u{00A0}") == "Fail")
        #expect(CalendarFailDrawLineBox.trimmedLine("Fail") == "Fail")
        #expect(CalendarFailDrawLineBox.trimmedLine("\n") == "")
        #expect(CalendarFailDrawLineBox.trimmedLine("\r") == "")
        #expect(CalendarFailDrawLineBox.trimmedLine("\n\u{200B}\r") == "\u{200B}")
        #expect(CalendarFailDrawLineBox.trimmedLine("\n\u{200B}\n") == "\u{200B}")
        #expect(CalendarFailDrawLineBox.trimmedLine("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
    }

    @Test func aZeroWidthSpaceStaysOffTheFailLine() {
        let line = CalendarFailDraw.unavailable
        #expect(CalendarFailDraw.from(line: "\u{200B}" + line) == nil)
        #expect(CalendarFailDraw.from(line: line + "\u{200B}") == nil)
        #expect(CalendarFailDraw.from(line: " \u{200B}" + line) == nil)
        #expect(CalendarFailDraw.from(line: "\u{000B}" + line) == nil)
        #expect(CalendarFailDraw.from(line: "\u{3000}" + line) == nil)
        #expect(CalendarFailDraw.from(line: "\u{200B}") == nil)
        #expect(CalendarFailDraw.from(line: " " + line + " ") != nil)
        #expect(CalendarFailDraw.from(line: "\t" + line + "\r") != nil)
        #expect(CalendarFailDraw.from(line: "\u{00A0}" + line + "\u{00A0}") != nil)
        #expect(CalendarFailDraw.from(line: "\n" + line) != nil)
        #expect(CalendarFailDraw.from(line: line) != nil)
        let planned = CalendarFailDraw.from(line: " \t" + line + "\r\n")
        #expect(planned != nil)
        #expect(planned?.boltCaption(at: 0) == "Calendar")
    }
}
