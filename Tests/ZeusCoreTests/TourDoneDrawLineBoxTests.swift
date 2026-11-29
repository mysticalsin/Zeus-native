import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the line trim inside `TourDoneDraw.from`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Tour done line box")
struct TourDoneDrawLineBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(TourDoneDrawLineBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(TourDoneDrawLineBox.blankScalars.count == 5)
        #expect(TourDoneDrawLineBox.blankScalars.contains(" "))
        #expect(TourDoneDrawLineBox.blankScalars.contains("\t"))
        #expect(TourDoneDrawLineBox.blankScalars.contains("\n"))
        #expect(TourDoneDrawLineBox.blankScalars.contains("\r"))
        #expect(TourDoneDrawLineBox.blankScalars.contains("\u{00A0}"))
        #expect(!TourDoneDrawLineBox.blankScalars.contains("\u{200B}"))
        #expect(!TourDoneDrawLineBox.blankScalars.contains("\u{000B}"))
        #expect(!TourDoneDrawLineBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedLine() {
        let line = TourDoneDraw.line
        #expect(TourDoneDrawLineBox.trimmedLine("\u{200B}") == "\u{200B}")
        #expect(TourDoneDrawLineBox.trimmedLine(" \u{200B} ") == "\u{200B}")
        #expect(TourDoneDrawLineBox.trimmedLine("\t\u{200B}\n") == "\u{200B}")
        #expect(TourDoneDrawLineBox.trimmedLine("\u{200B}" + line) == "\u{200B}" + line)
        #expect(TourDoneDrawLineBox.trimmedLine(line + "\u{200B}") == line + "\u{200B}")
        #expect(TourDoneDrawLineBox.trimmedLine("That's it,\u{200B} you're done.") == "That's it,\u{200B} you're done.")
        #expect(TourDoneDrawLineBox.trimmedLine(" \t\n\r\u{00A0}") == "")
        #expect(TourDoneDrawLineBox.trimmedLine("") == "")
        #expect(TourDoneDrawLineBox.trimmedLine("\u{000B}" + line) == "\u{000B}" + line)
        #expect(TourDoneDrawLineBox.trimmedLine("\u{3000}" + line) == "\u{3000}" + line)
        #expect(TourDoneDrawLineBox.trimmedLine(" \t" + line + "\r\n") == line)
        #expect(TourDoneDrawLineBox.trimmedLine("\u{00A0}" + line + "\u{00A0}") == line)
        #expect(TourDoneDrawLineBox.trimmedLine(line) == line)
        #expect(TourDoneDrawLineBox.trimmedLine("\n") == "")
        #expect(TourDoneDrawLineBox.trimmedLine("\r") == "")
        #expect(TourDoneDrawLineBox.trimmedLine("\n\u{200B}\r") == "\u{200B}")
        #expect(TourDoneDrawLineBox.trimmedLine("\n\u{200B}\n") == "\u{200B}")
        #expect(TourDoneDrawLineBox.trimmedLine("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(TourDoneDrawLineBox.trimmedLine("\u{3000}") == "\u{3000}")
        #expect(TourDoneDrawLineBox.trimmedLine("\u{000B}") == "\u{000B}")
        #expect(TourDoneDrawLineBox.trimmedLine("a\nb") == "a\nb")
    }

    @Test func aZeroWidthSpaceStaysOffTheFinishedTourLine() {
        let line = TourDoneDraw.line
        #expect(TourDoneDraw.from(line: "\u{200B}" + line) == nil)
        #expect(TourDoneDraw.from(line: line + "\u{200B}") == nil)
        #expect(TourDoneDraw.from(line: " \u{200B}" + line) == nil)
        #expect(TourDoneDraw.from(line: "\u{000B}" + line) == nil)
        #expect(TourDoneDraw.from(line: line + "\u{000B}") == nil)
        #expect(TourDoneDraw.from(line: "\u{3000}" + line) == nil)
        #expect(TourDoneDraw.from(line: line + "\u{3000}") == nil)
        #expect(TourDoneDraw.from(line: "\u{200B}") == nil)
        #expect(TourDoneDraw.from(line: " " + line + " ") != nil)
        #expect(TourDoneDraw.from(line: "\t" + line + "\r") != nil)
        #expect(TourDoneDraw.from(line: "\u{00A0}" + line + "\u{00A0}") != nil)
        #expect(TourDoneDraw.from(line: "\n" + line) != nil)
        #expect(TourDoneDraw.from(line: line) != nil)
        let planned = TourDoneDraw.from(line: " \t" + line + "\r\n")
        #expect(planned != nil)
        #expect(planned?.boltCaption(at: 0) == "Tour")
        #expect(planned?.boltCaption(at: ExplainBeatSchedule.gap) == "Done")
    }
}
