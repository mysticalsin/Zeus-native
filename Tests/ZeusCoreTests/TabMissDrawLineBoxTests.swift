import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the line trim inside `TabMissDraw.from`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Tab miss line box")
struct TabMissDrawLineBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(TabMissDrawLineBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(TabMissDrawLineBox.blankScalars.count == 5)
        #expect(TabMissDrawLineBox.blankScalars.contains(" "))
        #expect(TabMissDrawLineBox.blankScalars.contains("\t"))
        #expect(TabMissDrawLineBox.blankScalars.contains("\n"))
        #expect(TabMissDrawLineBox.blankScalars.contains("\r"))
        #expect(TabMissDrawLineBox.blankScalars.contains("\u{00A0}"))
        #expect(!TabMissDrawLineBox.blankScalars.contains("\u{200B}"))
        #expect(!TabMissDrawLineBox.blankScalars.contains("\u{000B}"))
        #expect(!TabMissDrawLineBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedLine() {
        let line = TabMissDraw.line
        #expect(TabMissDrawLineBox.trimmedLine("\u{200B}") == "\u{200B}")
        #expect(TabMissDrawLineBox.trimmedLine(" \u{200B} ") == "\u{200B}")
        #expect(TabMissDrawLineBox.trimmedLine("\t\u{200B}\n") == "\u{200B}")
        #expect(TabMissDrawLineBox.trimmedLine("\u{200B}" + line) == "\u{200B}" + line)
        #expect(TabMissDrawLineBox.trimmedLine(line + "\u{200B}") == line + "\u{200B}")
        #expect(TabMissDrawLineBox.trimmedLine("tab\u{200B}miss") == "tab\u{200B}miss")
        #expect(TabMissDrawLineBox.trimmedLine(" \t\n\r\u{00A0}") == "")
        #expect(TabMissDrawLineBox.trimmedLine("") == "")
        #expect(TabMissDrawLineBox.trimmedLine("\u{000B}" + line) == "\u{000B}" + line)
        #expect(TabMissDrawLineBox.trimmedLine("\u{3000}" + line) == "\u{3000}" + line)
        #expect(TabMissDrawLineBox.trimmedLine(" \t" + line + "\r\n") == line)
        #expect(TabMissDrawLineBox.trimmedLine("\u{00A0}" + line + "\u{00A0}") == line)
        #expect(TabMissDrawLineBox.trimmedLine(line) == line)
        #expect(TabMissDrawLineBox.trimmedLine("\n") == "")
        #expect(TabMissDrawLineBox.trimmedLine("\r") == "")
        #expect(TabMissDrawLineBox.trimmedLine("\n\u{200B}\r") == "\u{200B}")
        #expect(TabMissDrawLineBox.trimmedLine("\n\u{200B}\n") == "\u{200B}")
        #expect(TabMissDrawLineBox.trimmedLine("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(TabMissDrawLineBox.trimmedLine("a\nb") == "a\nb")
    }

    @Test func aZeroWidthSpaceStaysOffTheTabLine() {
        let line = TabMissDraw.line
        #expect(TabMissDraw.from(line: "\u{200B}" + line) == nil)
        #expect(TabMissDraw.from(line: line + "\u{200B}") == nil)
        #expect(TabMissDraw.from(line: " \u{200B}" + line) == nil)
        #expect(TabMissDraw.from(line: "\u{000B}" + line) == nil)
        #expect(TabMissDraw.from(line: "\u{3000}" + line) == nil)
        #expect(TabMissDraw.from(line: "\u{200B}") == nil)
        #expect(TabMissDraw.from(line: "\u{000B}") == nil)
        #expect(TabMissDraw.from(line: "\u{3000}") == nil)
        #expect(TabMissDraw.from(line: " " + line + " ") != nil)
        #expect(TabMissDraw.from(line: "\t" + line + "\r") != nil)
        #expect(TabMissDraw.from(line: "\u{00A0}" + line + "\u{00A0}") != nil)
        #expect(TabMissDraw.from(line: "\n" + line) != nil)
        #expect(TabMissDraw.from(line: line) != nil)
        let planned = TabMissDraw.from(line: " \t" + line + "\r\n")
        #expect(planned != nil)
        #expect(planned?.boltCaption(at: 0) == "Tab")
        func cards(_ plan: TabMissDraw) -> [String] {
            plan.draw.marks.compactMap { mark in
                if case .card(_, let text) = mark.shape { return text }
                return nil
            }
        }
        if let planned {
            #expect(cards(planned) == ["Tab", "Missing"])
        }
    }
}
