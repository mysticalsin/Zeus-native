import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the line trim inside `ScreenSightDraw.from`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Screen sight line box")
struct ScreenSightDrawLineBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(ScreenSightDrawLineBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(ScreenSightDrawLineBox.blankScalars.count == 5)
        #expect(ScreenSightDrawLineBox.blankScalars.contains(" "))
        #expect(ScreenSightDrawLineBox.blankScalars.contains("\t"))
        #expect(ScreenSightDrawLineBox.blankScalars.contains("\n"))
        #expect(ScreenSightDrawLineBox.blankScalars.contains("\r"))
        #expect(ScreenSightDrawLineBox.blankScalars.contains("\u{00A0}"))
        #expect(!ScreenSightDrawLineBox.blankScalars.contains("\u{200B}"))
        #expect(!ScreenSightDrawLineBox.blankScalars.contains("\u{000B}"))
        #expect(!ScreenSightDrawLineBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedLine() {
        #expect(ScreenSightDrawLineBox.trimmedLine("\u{200B}") == "\u{200B}")
        #expect(ScreenSightDrawLineBox.trimmedLine(" \u{200B} ") == "\u{200B}")
        #expect(ScreenSightDrawLineBox.trimmedLine("\t\u{200B}\n") == "\u{200B}")
        #expect(ScreenSightDrawLineBox.trimmedLine("\u{200B}Screen") == "\u{200B}Screen")
        #expect(ScreenSightDrawLineBox.trimmedLine("Screen\u{200B}") == "Screen\u{200B}")
        #expect(ScreenSightDrawLineBox.trimmedLine("S\u{200B}ee") == "S\u{200B}ee")
        #expect(ScreenSightDrawLineBox.trimmedLine(" \t\n\r\u{00A0}") == "")
        #expect(ScreenSightDrawLineBox.trimmedLine("") == "")
        #expect(ScreenSightDrawLineBox.trimmedLine("\u{000B}Screen") == "\u{000B}Screen")
        #expect(ScreenSightDrawLineBox.trimmedLine("\u{3000}Screen") == "\u{3000}Screen")
        #expect(ScreenSightDrawLineBox.trimmedLine(" \tScreen\r\n") == "Screen")
        #expect(ScreenSightDrawLineBox.trimmedLine("\u{00A0}Screen\u{00A0}") == "Screen")
        #expect(ScreenSightDrawLineBox.trimmedLine("Screen") == "Screen")
        #expect(ScreenSightDrawLineBox.trimmedLine("\n") == "")
        #expect(ScreenSightDrawLineBox.trimmedLine("\r") == "")
        #expect(ScreenSightDrawLineBox.trimmedLine("\n\u{200B}\r") == "\u{200B}")
        #expect(ScreenSightDrawLineBox.trimmedLine("\n\u{200B}\n") == "\u{200B}")
        #expect(ScreenSightDrawLineBox.trimmedLine("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(ScreenSightDrawLineBox.trimmedLine("a\nb") == "a\nb")
    }

    @Test func aZeroWidthSpaceStaysOffTheSightLine() {
        let notice = ScreenSightDraw.lead + " Turn on Screen Recording for Zeus."
        #expect(ScreenSightDraw.from(message: "\u{200B}" + notice) == nil)
        #expect(ScreenSightDraw.from(message: notice + "\u{200B}") != nil)
        #expect(ScreenSightDraw.from(message: " \u{200B}" + notice) == nil)
        #expect(ScreenSightDraw.from(message: "\u{000B}" + notice) == nil)
        #expect(ScreenSightDraw.from(message: "\u{3000}" + notice) == nil)
        #expect(ScreenSightDraw.from(message: "\u{200B}") == nil)
        #expect(ScreenSightDraw.from(message: "\u{000B}") == nil)
        #expect(ScreenSightDraw.from(message: "\u{3000}") == nil)
        #expect(ScreenSightDraw.from(message: " " + notice + " ") != nil)
        #expect(ScreenSightDraw.from(message: "\t" + notice + "\r") != nil)
        #expect(ScreenSightDraw.from(message: "\u{00A0}" + notice + "\u{00A0}") != nil)
        #expect(ScreenSightDraw.from(message: "\n" + notice) != nil)
        #expect(ScreenSightDraw.from(message: notice) != nil)
        #expect(ScreenSightDraw.from(message: ScreenSightDraw.lead + "\u{200B}") != nil)
        let planned = ScreenSightDraw.from(message: " \t" + notice + "\r\n")
        #expect(planned != nil)
        #expect(planned?.boltCaption(at: 0) == "Screen")
        let leadingBlank = ScreenSightDraw.from(message: "\u{200B}" + ScreenSightDraw.lead)
        #expect(leadingBlank == nil)
    }
}
