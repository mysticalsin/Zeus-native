import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the line trim inside `HearDraw.from`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Hear draw line box")
struct HearDrawLineBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(HearDrawLineBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(HearDrawLineBox.blankScalars.count == 5)
        #expect(HearDrawLineBox.blankScalars.contains(" "))
        #expect(HearDrawLineBox.blankScalars.contains("\t"))
        #expect(HearDrawLineBox.blankScalars.contains("\n"))
        #expect(HearDrawLineBox.blankScalars.contains("\r"))
        #expect(HearDrawLineBox.blankScalars.contains("\u{00A0}"))
        #expect(!HearDrawLineBox.blankScalars.contains("\u{200B}"))
        #expect(!HearDrawLineBox.blankScalars.contains("\u{000B}"))
        #expect(!HearDrawLineBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedLine() {
        #expect(HearDrawLineBox.trimmedLine("\u{200B}") == "\u{200B}")
        #expect(HearDrawLineBox.trimmedLine(" \u{200B} ") == "\u{200B}")
        #expect(HearDrawLineBox.trimmedLine("\t\u{200B}\n") == "\u{200B}")
        #expect(HearDrawLineBox.trimmedLine("\u{200B}Hear") == "\u{200B}Hear")
        #expect(HearDrawLineBox.trimmedLine("Hear\u{200B}") == "Hear\u{200B}")
        #expect(HearDrawLineBox.trimmedLine("H\u{200B}i") == "H\u{200B}i")
        #expect(HearDrawLineBox.trimmedLine(" \t\n\r\u{00A0}") == "")
        #expect(HearDrawLineBox.trimmedLine("") == "")
        #expect(HearDrawLineBox.trimmedLine("\u{000B}Hear") == "\u{000B}Hear")
        #expect(HearDrawLineBox.trimmedLine("\u{3000}Hear") == "\u{3000}Hear")
        #expect(HearDrawLineBox.trimmedLine(" \tHear\r\n") == "Hear")
        #expect(HearDrawLineBox.trimmedLine("\u{00A0}Hear\u{00A0}") == "Hear")
        #expect(HearDrawLineBox.trimmedLine("Hear") == "Hear")
        #expect(HearDrawLineBox.trimmedLine("\n") == "")
        #expect(HearDrawLineBox.trimmedLine("\r") == "")
        #expect(HearDrawLineBox.trimmedLine("\n\u{200B}\r") == "\u{200B}")
        #expect(HearDrawLineBox.trimmedLine("\n\u{200B}\n") == "\u{200B}")
        #expect(HearDrawLineBox.trimmedLine("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
    }

    @Test func aZeroWidthSpaceStaysOffTheHearingNotice() {
        let notice = "I can't hear you yet. Check that Zeus has microphone and speech recognition access."
        #expect(HearDraw.from(message: "\u{200B}" + notice) == nil)
        #expect(HearDraw.from(message: notice + "\u{200B}") != nil)
        #expect(HearDraw.from(message: " \u{200B}" + notice) == nil)
        #expect(HearDraw.from(message: "\u{000B}" + notice) == nil)
        #expect(HearDraw.from(message: "\u{3000}" + notice) == nil)
        #expect(HearDraw.from(message: "\u{200B}") == nil)
        #expect(HearDraw.from(message: "\u{000B}") == nil)
        #expect(HearDraw.from(message: "\u{3000}") == nil)
        #expect(HearDraw.from(message: " " + notice + " ") != nil)
        #expect(HearDraw.from(message: "\t" + notice + "\r") != nil)
        #expect(HearDraw.from(message: "\u{00A0}" + notice + "\u{00A0}") != nil)
        #expect(HearDraw.from(message: "\n" + notice) != nil)
        #expect(HearDraw.from(message: notice) != nil)
        #expect(HearDraw.from(message: HearDraw.lead + "\u{200B}") != nil)
        let planned = HearDraw.from(message: " \t" + notice + "\r\n")
        #expect(planned != nil)
        #expect(planned?.boltCaption(at: 0) == "Hear")
        let leadingBlank = HearDraw.from(message: "\u{200B}" + HearDraw.lead)
        #expect(leadingBlank == nil)
    }
}
