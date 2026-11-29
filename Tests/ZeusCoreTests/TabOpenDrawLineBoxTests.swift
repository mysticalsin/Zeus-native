import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the line trim inside `TabOpenDraw.from`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Tab open line box")
struct TabOpenDrawLineBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(TabOpenDrawLineBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(TabOpenDrawLineBox.blankScalars.count == 5)
        #expect(TabOpenDrawLineBox.blankScalars.contains(" "))
        #expect(TabOpenDrawLineBox.blankScalars.contains("\t"))
        #expect(TabOpenDrawLineBox.blankScalars.contains("\n"))
        #expect(TabOpenDrawLineBox.blankScalars.contains("\r"))
        #expect(TabOpenDrawLineBox.blankScalars.contains("\u{00A0}"))
        #expect(!TabOpenDrawLineBox.blankScalars.contains("\u{200B}"))
        #expect(!TabOpenDrawLineBox.blankScalars.contains("\u{000B}"))
        #expect(!TabOpenDrawLineBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedLine() {
        let line = TabOpenDraw.line
        #expect(TabOpenDrawLineBox.trimmedLine("\u{200B}") == "\u{200B}")
        #expect(TabOpenDrawLineBox.trimmedLine(" \u{200B} ") == "\u{200B}")
        #expect(TabOpenDrawLineBox.trimmedLine("\t\u{200B}\n") == "\u{200B}")
        #expect(TabOpenDrawLineBox.trimmedLine("\u{200B}" + line) == "\u{200B}" + line)
        #expect(TabOpenDrawLineBox.trimmedLine(line + "\u{200B}") == line + "\u{200B}")
        #expect(TabOpenDrawLineBox.trimmedLine("tab\u{200B}open") == "tab\u{200B}open")
        #expect(TabOpenDrawLineBox.trimmedLine(" \t\n\r\u{00A0}") == "")
        #expect(TabOpenDrawLineBox.trimmedLine("") == "")
        #expect(TabOpenDrawLineBox.trimmedLine("\u{000B}" + line) == "\u{000B}" + line)
        #expect(TabOpenDrawLineBox.trimmedLine("\u{3000}" + line) == "\u{3000}" + line)
        #expect(TabOpenDrawLineBox.trimmedLine(" \t" + line + "\r\n") == line)
        #expect(TabOpenDrawLineBox.trimmedLine("\u{00A0}" + line + "\u{00A0}") == line)
        #expect(TabOpenDrawLineBox.trimmedLine(line) == line)
        #expect(TabOpenDrawLineBox.trimmedLine("\n") == "")
        #expect(TabOpenDrawLineBox.trimmedLine("\r") == "")
        #expect(TabOpenDrawLineBox.trimmedLine("\n\u{200B}\r") == "\u{200B}")
        #expect(TabOpenDrawLineBox.trimmedLine("\n\u{200B}\n") == "\u{200B}")
        #expect(TabOpenDrawLineBox.trimmedLine("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(TabOpenDrawLineBox.trimmedLine("a\nb") == "a\nb")
    }

    @Test func aZeroWidthSpaceStaysOffTheTabLine() {
        let line = TabOpenDraw.line
        #expect(TabOpenDraw.from(line: "\u{200B}" + line) == nil)
        #expect(TabOpenDraw.from(line: line + "\u{200B}") == nil)
        #expect(TabOpenDraw.from(line: " \u{200B}" + line) == nil)
        #expect(TabOpenDraw.from(line: "\u{000B}" + line) == nil)
        #expect(TabOpenDraw.from(line: "\u{3000}" + line) == nil)
        #expect(TabOpenDraw.from(line: "\u{200B}") == nil)
        #expect(TabOpenDraw.from(line: "\u{000B}") == nil)
        #expect(TabOpenDraw.from(line: "\u{3000}") == nil)
        #expect(TabOpenDraw.from(line: " " + line + " ") != nil)
        #expect(TabOpenDraw.from(line: "\t" + line + "\r") != nil)
        #expect(TabOpenDraw.from(line: "\u{00A0}" + line + "\u{00A0}") != nil)
        #expect(TabOpenDraw.from(line: "\n" + line) != nil)
        #expect(TabOpenDraw.from(line: line) != nil)
        let planned = TabOpenDraw.from(line: " \t" + line + "\r\n")
        #expect(planned != nil)
        #expect(planned?.boltCaption(at: 0) == "Tab")
        func cards(_ plan: TabOpenDraw) -> [String] {
            plan.draw.marks.compactMap { mark in
                if case .card(_, let text) = mark.shape { return text }
                return nil
            }
        }
        if let planned {
            #expect(cards(planned) == ["Tab", "Open"])
        }
    }
}
