import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the line trim inside `TourStopDraw.from`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Tour stop line box")
struct TourStopDrawLineBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(TourStopDrawLineBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(TourStopDrawLineBox.blankScalars.count == 5)
        #expect(TourStopDrawLineBox.blankScalars.contains(" "))
        #expect(TourStopDrawLineBox.blankScalars.contains("\t"))
        #expect(TourStopDrawLineBox.blankScalars.contains("\n"))
        #expect(TourStopDrawLineBox.blankScalars.contains("\r"))
        #expect(TourStopDrawLineBox.blankScalars.contains("\u{00A0}"))
        #expect(!TourStopDrawLineBox.blankScalars.contains("\u{200B}"))
        #expect(!TourStopDrawLineBox.blankScalars.contains("\u{000B}"))
        #expect(!TourStopDrawLineBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedLine() {
        let line = TourStopDraw.line
        #expect(TourStopDrawLineBox.trimmedLine("\u{200B}") == "\u{200B}")
        #expect(TourStopDrawLineBox.trimmedLine(" \u{200B} ") == "\u{200B}")
        #expect(TourStopDrawLineBox.trimmedLine("\t\u{200B}\n") == "\u{200B}")
        #expect(TourStopDrawLineBox.trimmedLine("\u{200B}" + line) == "\u{200B}" + line)
        #expect(TourStopDrawLineBox.trimmedLine(line + "\u{200B}") == line + "\u{200B}")
        #expect(TourStopDrawLineBox.trimmedLine("Okay, tour\u{200B} stopped.") == "Okay, tour\u{200B} stopped.")
        #expect(TourStopDrawLineBox.trimmedLine(" \t\n\r\u{00A0}") == "")
        #expect(TourStopDrawLineBox.trimmedLine("") == "")
        #expect(TourStopDrawLineBox.trimmedLine("\u{000B}" + line) == "\u{000B}" + line)
        #expect(TourStopDrawLineBox.trimmedLine("\u{3000}" + line) == "\u{3000}" + line)
        #expect(TourStopDrawLineBox.trimmedLine(" \t" + line + "\r\n") == line)
        #expect(TourStopDrawLineBox.trimmedLine("\u{00A0}" + line + "\u{00A0}") == line)
        #expect(TourStopDrawLineBox.trimmedLine(line) == line)
        #expect(TourStopDrawLineBox.trimmedLine("\n") == "")
        #expect(TourStopDrawLineBox.trimmedLine("\r") == "")
        #expect(TourStopDrawLineBox.trimmedLine("\n\u{200B}\r") == "\u{200B}")
        #expect(TourStopDrawLineBox.trimmedLine("\n\u{200B}\n") == "\u{200B}")
        #expect(TourStopDrawLineBox.trimmedLine("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(TourStopDrawLineBox.trimmedLine("\u{3000}") == "\u{3000}")
        #expect(TourStopDrawLineBox.trimmedLine("\u{000B}") == "\u{000B}")
        #expect(TourStopDrawLineBox.trimmedLine("a\nb") == "a\nb")
    }

    @Test func aZeroWidthSpaceStaysOffTheStoppedTourLine() {
        let line = TourStopDraw.line
        #expect(TourStopDraw.from(line: "\u{200B}" + line) == nil)
        #expect(TourStopDraw.from(line: line + "\u{200B}") == nil)
        #expect(TourStopDraw.from(line: " \u{200B}" + line) == nil)
        #expect(TourStopDraw.from(line: "\u{000B}" + line) == nil)
        #expect(TourStopDraw.from(line: line + "\u{000B}") == nil)
        #expect(TourStopDraw.from(line: "\u{3000}" + line) == nil)
        #expect(TourStopDraw.from(line: line + "\u{3000}") == nil)
        #expect(TourStopDraw.from(line: "\u{200B}") == nil)
        #expect(TourStopDraw.from(line: " " + line + " ") != nil)
        #expect(TourStopDraw.from(line: "\t" + line + "\r") != nil)
        #expect(TourStopDraw.from(line: "\u{00A0}" + line + "\u{00A0}") != nil)
        #expect(TourStopDraw.from(line: "\n" + line) != nil)
        #expect(TourStopDraw.from(line: line) != nil)
        let planned = TourStopDraw.from(line: " \t" + line + "\r\n")
        #expect(planned != nil)
        #expect(planned?.boltCaption(at: 0) == "Tour")
        #expect(planned?.boltCaption(at: ExplainBeatSchedule.gap) == "Stopped")
    }
}
