import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the line trim inside `TourFailDraw.from`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Tour fail line box")
struct TourFailDrawLineBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(TourFailDrawLineBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(TourFailDrawLineBox.blankScalars.count == 5)
        #expect(TourFailDrawLineBox.blankScalars.contains(" "))
        #expect(TourFailDrawLineBox.blankScalars.contains("\t"))
        #expect(TourFailDrawLineBox.blankScalars.contains("\n"))
        #expect(TourFailDrawLineBox.blankScalars.contains("\r"))
        #expect(TourFailDrawLineBox.blankScalars.contains("\u{00A0}"))
        #expect(!TourFailDrawLineBox.blankScalars.contains("\u{200B}"))
        #expect(!TourFailDrawLineBox.blankScalars.contains("\u{000B}"))
        #expect(!TourFailDrawLineBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedLine() {
        let line = TourFailDraw.line
        #expect(TourFailDrawLineBox.trimmedLine("\u{200B}") == "\u{200B}")
        #expect(TourFailDrawLineBox.trimmedLine(" \u{200B} ") == "\u{200B}")
        #expect(TourFailDrawLineBox.trimmedLine("\t\u{200B}\n") == "\u{200B}")
        #expect(TourFailDrawLineBox.trimmedLine("\u{200B}" + line) == "\u{200B}" + line)
        #expect(TourFailDrawLineBox.trimmedLine(line + "\u{200B}") == line + "\u{200B}")
        #expect(TourFailDrawLineBox.trimmedLine("I couldn't put that\u{200B} tour together.") == "I couldn't put that\u{200B} tour together.")
        #expect(TourFailDrawLineBox.trimmedLine(" \t\n\r\u{00A0}") == "")
        #expect(TourFailDrawLineBox.trimmedLine("") == "")
        #expect(TourFailDrawLineBox.trimmedLine("\u{000B}" + line) == "\u{000B}" + line)
        #expect(TourFailDrawLineBox.trimmedLine("\u{3000}" + line) == "\u{3000}" + line)
        #expect(TourFailDrawLineBox.trimmedLine(" \t" + line + "\r\n") == line)
        #expect(TourFailDrawLineBox.trimmedLine("\u{00A0}" + line + "\u{00A0}") == line)
        #expect(TourFailDrawLineBox.trimmedLine(line) == line)
        #expect(TourFailDrawLineBox.trimmedLine("\n") == "")
        #expect(TourFailDrawLineBox.trimmedLine("\r") == "")
        #expect(TourFailDrawLineBox.trimmedLine("\n\u{200B}\r") == "\u{200B}")
        #expect(TourFailDrawLineBox.trimmedLine("\n\u{200B}\n") == "\u{200B}")
        #expect(TourFailDrawLineBox.trimmedLine("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(TourFailDrawLineBox.trimmedLine("\u{3000}") == "\u{3000}")
        #expect(TourFailDrawLineBox.trimmedLine("\u{000B}") == "\u{000B}")
        #expect(TourFailDrawLineBox.trimmedLine("a\nb") == "a\nb")
    }

    @Test func aZeroWidthSpaceStaysOffTheFailedTourLine() {
        let line = TourFailDraw.line
        #expect(TourFailDraw.from(line: "\u{200B}" + line) == nil)
        #expect(TourFailDraw.from(line: line + "\u{200B}") == nil)
        #expect(TourFailDraw.from(line: " \u{200B}" + line) == nil)
        #expect(TourFailDraw.from(line: "\u{000B}" + line) == nil)
        #expect(TourFailDraw.from(line: line + "\u{000B}") == nil)
        #expect(TourFailDraw.from(line: "\u{3000}" + line) == nil)
        #expect(TourFailDraw.from(line: line + "\u{3000}") == nil)
        #expect(TourFailDraw.from(line: "\u{200B}") == nil)
        #expect(TourFailDraw.from(line: " " + line + " ") != nil)
        #expect(TourFailDraw.from(line: "\t" + line + "\r") != nil)
        #expect(TourFailDraw.from(line: "\u{00A0}" + line + "\u{00A0}") != nil)
        #expect(TourFailDraw.from(line: "\n" + line) != nil)
        #expect(TourFailDraw.from(line: line) != nil)
        let planned = TourFailDraw.from(line: " \t" + line + "\r\n")
        #expect(planned != nil)
        #expect(planned?.boltCaption(at: 0) == "Tour")
        #expect(planned?.boltCaption(at: ExplainBeatSchedule.gap) == "Can't")
    }
}
