import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the line trim inside `LeftAloneDraw.from`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Left alone line box")
struct LeftAloneDrawLineBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(LeftAloneDrawLineBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(LeftAloneDrawLineBox.blankScalars.count == 5)
        #expect(LeftAloneDrawLineBox.blankScalars.contains(" "))
        #expect(LeftAloneDrawLineBox.blankScalars.contains("\t"))
        #expect(LeftAloneDrawLineBox.blankScalars.contains("\n"))
        #expect(LeftAloneDrawLineBox.blankScalars.contains("\r"))
        #expect(LeftAloneDrawLineBox.blankScalars.contains("\u{00A0}"))
        #expect(!LeftAloneDrawLineBox.blankScalars.contains("\u{200B}"))
        #expect(!LeftAloneDrawLineBox.blankScalars.contains("\u{000B}"))
        #expect(!LeftAloneDrawLineBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedLine() {
        #expect(LeftAloneDrawLineBox.trimmedLine("\u{200B}") == "\u{200B}")
        #expect(LeftAloneDrawLineBox.trimmedLine(" \u{200B} ") == "\u{200B}")
        #expect(LeftAloneDrawLineBox.trimmedLine("\t\u{200B}\n") == "\u{200B}")
        #expect(LeftAloneDrawLineBox.trimmedLine("\u{200B}Left") == "\u{200B}Left")
        #expect(LeftAloneDrawLineBox.trimmedLine("Left\u{200B}") == "Left\u{200B}")
        #expect(LeftAloneDrawLineBox.trimmedLine("L\u{200B}i") == "L\u{200B}i")
        #expect(LeftAloneDrawLineBox.trimmedLine(" \t\n\r\u{00A0}") == "")
        #expect(LeftAloneDrawLineBox.trimmedLine("") == "")
        #expect(LeftAloneDrawLineBox.trimmedLine("\u{000B}Left") == "\u{000B}Left")
        #expect(LeftAloneDrawLineBox.trimmedLine("\u{3000}Left") == "\u{3000}Left")
        #expect(LeftAloneDrawLineBox.trimmedLine(" \tLeft\r\n") == "Left")
        #expect(LeftAloneDrawLineBox.trimmedLine("\u{00A0}Left\u{00A0}") == "Left")
        #expect(LeftAloneDrawLineBox.trimmedLine("Left") == "Left")
        #expect(LeftAloneDrawLineBox.trimmedLine("\n") == "")
        #expect(LeftAloneDrawLineBox.trimmedLine("\r") == "")
        #expect(LeftAloneDrawLineBox.trimmedLine("\n\u{200B}\r") == "\u{200B}")
        #expect(LeftAloneDrawLineBox.trimmedLine("\n\u{200B}\n") == "\u{200B}")
        #expect(LeftAloneDrawLineBox.trimmedLine("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
    }

    @Test func aZeroWidthSpaceStaysOffTheLeftAloneNotice() {
        let start = "Okay, I won't start it."
        #expect(LeftAloneDraw.from(line: "\u{200B}" + start) == nil)
        #expect(LeftAloneDraw.from(line: start + "\u{200B}") == nil)
        #expect(LeftAloneDraw.from(line: " \u{200B}" + start) == nil)
        #expect(LeftAloneDraw.from(line: "\u{000B}" + start) == nil)
        #expect(LeftAloneDraw.from(line: "\u{3000}" + start) == nil)
        #expect(LeftAloneDraw.from(line: "\u{200B}") == nil)
        #expect(LeftAloneDraw.from(line: "\u{000B}") == nil)
        #expect(LeftAloneDraw.from(line: "\u{3000}") == nil)
        #expect(LeftAloneDraw.from(line: " " + start + " ") != nil)
        #expect(LeftAloneDraw.from(line: "\t" + start + "\r") != nil)
        #expect(LeftAloneDraw.from(line: "\u{00A0}" + start + "\u{00A0}") != nil)
        #expect(LeftAloneDraw.from(line: "\n" + start) != nil)
        #expect(LeftAloneDraw.from(line: start) != nil)
        let planned = LeftAloneDraw.from(line: " \t" + start + "\r\n")
        #expect(planned != nil)
        #expect(planned?.boltCaption(at: 0) == "Left")
        #expect(planned?.what == "Start")
        #expect(planned?.boltCaption(at: ExplainBeatSchedule.gap) == "Start")
    }
}
