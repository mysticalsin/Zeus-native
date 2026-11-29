import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the line trim inside `TabHistoryDraw.from`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Tab history line box")
struct TabHistoryDrawLineBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(TabHistoryDrawLineBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(TabHistoryDrawLineBox.blankScalars.count == 5)
        #expect(TabHistoryDrawLineBox.blankScalars.contains(" "))
        #expect(TabHistoryDrawLineBox.blankScalars.contains("\t"))
        #expect(TabHistoryDrawLineBox.blankScalars.contains("\n"))
        #expect(TabHistoryDrawLineBox.blankScalars.contains("\r"))
        #expect(TabHistoryDrawLineBox.blankScalars.contains("\u{00A0}"))
        #expect(!TabHistoryDrawLineBox.blankScalars.contains("\u{200B}"))
        #expect(!TabHistoryDrawLineBox.blankScalars.contains("\u{000B}"))
        #expect(!TabHistoryDrawLineBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedLine() {
        let line = "There's no earlier page in this tab."
        #expect(TabHistoryDrawLineBox.trimmedLine("\u{200B}") == "\u{200B}")
        #expect(TabHistoryDrawLineBox.trimmedLine(" \u{200B} ") == "\u{200B}")
        #expect(TabHistoryDrawLineBox.trimmedLine("\t\u{200B}\n") == "\u{200B}")
        #expect(TabHistoryDrawLineBox.trimmedLine("\u{200B}" + line) == "\u{200B}" + line)
        #expect(TabHistoryDrawLineBox.trimmedLine(line + "\u{200B}") == line + "\u{200B}")
        #expect(TabHistoryDrawLineBox.trimmedLine("earlier\u{200B}page") == "earlier\u{200B}page")
        #expect(TabHistoryDrawLineBox.trimmedLine(" \t\n\r\u{00A0}") == "")
        #expect(TabHistoryDrawLineBox.trimmedLine("") == "")
        #expect(TabHistoryDrawLineBox.trimmedLine("\u{000B}" + line) == "\u{000B}" + line)
        #expect(TabHistoryDrawLineBox.trimmedLine("\u{3000}" + line) == "\u{3000}" + line)
        #expect(TabHistoryDrawLineBox.trimmedLine(" \t" + line + "\r\n") == line)
        #expect(TabHistoryDrawLineBox.trimmedLine("\u{00A0}" + line + "\u{00A0}") == line)
        #expect(TabHistoryDrawLineBox.trimmedLine(line) == line)
        #expect(TabHistoryDrawLineBox.trimmedLine("\n") == "")
        #expect(TabHistoryDrawLineBox.trimmedLine("\r") == "")
        #expect(TabHistoryDrawLineBox.trimmedLine("\n\u{200B}\r") == "\u{200B}")
        #expect(TabHistoryDrawLineBox.trimmedLine("\n\u{200B}\n") == "\u{200B}")
        #expect(TabHistoryDrawLineBox.trimmedLine("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(TabHistoryDrawLineBox.trimmedLine("a\nb") == "a\nb")
    }

    @Test func aZeroWidthSpaceStaysOffTheHistoryLine() {
        let earlier = TabHistoryDraw.earlier
        let later = TabHistoryDraw.later
        #expect(TabHistoryDraw.from(line: "\u{200B}" + earlier) == nil)
        #expect(TabHistoryDraw.from(line: earlier + "\u{200B}") == nil)
        #expect(TabHistoryDraw.from(line: " \u{200B}" + earlier) == nil)
        #expect(TabHistoryDraw.from(line: "\u{000B}" + earlier) == nil)
        #expect(TabHistoryDraw.from(line: "\u{3000}" + earlier) == nil)
        #expect(TabHistoryDraw.from(line: "\u{200B}") == nil)
        #expect(TabHistoryDraw.from(line: "\u{000B}") == nil)
        #expect(TabHistoryDraw.from(line: "\u{3000}") == nil)
        #expect(TabHistoryDraw.from(line: " " + earlier + " ") != nil)
        #expect(TabHistoryDraw.from(line: "\t" + earlier + "\r") != nil)
        #expect(TabHistoryDraw.from(line: "\u{00A0}" + earlier + "\u{00A0}") != nil)
        #expect(TabHistoryDraw.from(line: "\n" + earlier) != nil)
        #expect(TabHistoryDraw.from(line: earlier) != nil)
        #expect(TabHistoryDraw.from(line: "\u{200B}" + later) == nil)
        #expect(TabHistoryDraw.from(line: later + "\u{200B}") == nil)
        #expect(TabHistoryDraw.from(line: " " + later + " ") != nil)
        let planned = TabHistoryDraw.from(line: " \t" + earlier + "\r\n")
        #expect(planned != nil)
        #expect(planned?.boltCaption(at: 0) == "Back")
        let forward = TabHistoryDraw.from(line: " \t" + later + "\r\n")
        #expect(forward != nil)
        #expect(forward?.boltCaption(at: 0) == "Forward")
    }
}
