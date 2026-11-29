import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the line trim inside `EarlyStopDraw.from`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Early stop line box")
struct EarlyStopDrawLineBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(EarlyStopDrawLineBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(EarlyStopDrawLineBox.blankScalars.count == 5)
        #expect(EarlyStopDrawLineBox.blankScalars.contains(" "))
        #expect(EarlyStopDrawLineBox.blankScalars.contains("\t"))
        #expect(EarlyStopDrawLineBox.blankScalars.contains("\n"))
        #expect(EarlyStopDrawLineBox.blankScalars.contains("\r"))
        #expect(EarlyStopDrawLineBox.blankScalars.contains("\u{00A0}"))
        #expect(!EarlyStopDrawLineBox.blankScalars.contains("\u{200B}"))
        #expect(!EarlyStopDrawLineBox.blankScalars.contains("\u{000B}"))
        #expect(!EarlyStopDrawLineBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedLine() {
        #expect(EarlyStopDrawLineBox.trimmedLine("\u{200B}") == "\u{200B}")
        #expect(EarlyStopDrawLineBox.trimmedLine(" \u{200B} ") == "\u{200B}")
        #expect(EarlyStopDrawLineBox.trimmedLine("\t\u{200B}\n") == "\u{200B}")
        #expect(EarlyStopDrawLineBox.trimmedLine("\u{200B}Stop") == "\u{200B}Stop")
        #expect(EarlyStopDrawLineBox.trimmedLine("Stop\u{200B}") == "Stop\u{200B}")
        #expect(EarlyStopDrawLineBox.trimmedLine("H\u{200B}i") == "H\u{200B}i")
        #expect(EarlyStopDrawLineBox.trimmedLine(" \t\n\r\u{00A0}") == "")
        #expect(EarlyStopDrawLineBox.trimmedLine("") == "")
        #expect(EarlyStopDrawLineBox.trimmedLine("\u{000B}Stop") == "\u{000B}Stop")
        #expect(EarlyStopDrawLineBox.trimmedLine("\u{3000}Stop") == "\u{3000}Stop")
        #expect(EarlyStopDrawLineBox.trimmedLine(" \tStop\r\n") == "Stop")
        #expect(EarlyStopDrawLineBox.trimmedLine("\u{00A0}Stop\u{00A0}") == "Stop")
        #expect(EarlyStopDrawLineBox.trimmedLine("Stop") == "Stop")
        #expect(EarlyStopDrawLineBox.trimmedLine("\n") == "")
        #expect(EarlyStopDrawLineBox.trimmedLine("\r") == "")
        #expect(EarlyStopDrawLineBox.trimmedLine("\n\u{200B}\r") == "\u{200B}")
        #expect(EarlyStopDrawLineBox.trimmedLine("\n\u{200B}\n") == "\u{200B}")
        #expect(EarlyStopDrawLineBox.trimmedLine("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
    }

    @Test func aZeroWidthSpaceStaysOffTheEarlyStopLine() {
        let line = EarlyStopDraw.line
        #expect(EarlyStopDraw.from(line: "\u{200B}" + line) == nil)
        #expect(EarlyStopDraw.from(line: line + "\u{200B}") == nil)
        #expect(EarlyStopDraw.from(line: " \u{200B}" + line) == nil)
        #expect(EarlyStopDraw.from(line: "\u{000B}" + line) == nil)
        #expect(EarlyStopDraw.from(line: "\u{3000}" + line) == nil)
        #expect(EarlyStopDraw.from(line: "\u{200B}") == nil)
        #expect(EarlyStopDraw.from(line: " " + line + " ") != nil)
        #expect(EarlyStopDraw.from(line: "\t" + line + "\r") != nil)
        #expect(EarlyStopDraw.from(line: "\u{00A0}" + line + "\u{00A0}") != nil)
        #expect(EarlyStopDraw.from(line: "\n" + line) != nil)
        #expect(EarlyStopDraw.from(line: line) != nil)
        let planned = EarlyStopDraw.from(line: " \t" + line + "\r\n")
        #expect(planned != nil)
        #expect(planned?.boltCaption(at: 0) == "Stop")
    }
}
