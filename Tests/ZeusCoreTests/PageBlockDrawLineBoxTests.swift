import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the line trim inside `PageBlockDraw.from`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Page block line box")
struct PageBlockDrawLineBoxTests {
    private func cards(_ plan: PageBlockDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(PageBlockDrawLineBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(PageBlockDrawLineBox.blankScalars.count == 5)
        #expect(PageBlockDrawLineBox.blankScalars.contains(" "))
        #expect(PageBlockDrawLineBox.blankScalars.contains("\t"))
        #expect(PageBlockDrawLineBox.blankScalars.contains("\n"))
        #expect(PageBlockDrawLineBox.blankScalars.contains("\r"))
        #expect(PageBlockDrawLineBox.blankScalars.contains("\u{00A0}"))
        #expect(!PageBlockDrawLineBox.blankScalars.contains("\u{200B}"))
        #expect(!PageBlockDrawLineBox.blankScalars.contains("\u{000B}"))
        #expect(!PageBlockDrawLineBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedLine() {
        #expect(PageBlockDrawLineBox.trimmedLine("\u{200B}") == "\u{200B}")
        #expect(PageBlockDrawLineBox.trimmedLine(" \u{200B} ") == "\u{200B}")
        #expect(PageBlockDrawLineBox.trimmedLine("\t\u{200B}\n") == "\u{200B}")
        #expect(PageBlockDrawLineBox.trimmedLine("\u{200B}Page") == "\u{200B}Page")
        #expect(PageBlockDrawLineBox.trimmedLine("Page\u{200B}") == "Page\u{200B}")
        #expect(PageBlockDrawLineBox.trimmedLine("P\u{200B}age") == "P\u{200B}age")
        #expect(PageBlockDrawLineBox.trimmedLine(" \t\n\r\u{00A0}") == "")
        #expect(PageBlockDrawLineBox.trimmedLine("") == "")
        #expect(PageBlockDrawLineBox.trimmedLine("\u{000B}Page") == "\u{000B}Page")
        #expect(PageBlockDrawLineBox.trimmedLine("\u{3000}Page") == "\u{3000}Page")
        #expect(PageBlockDrawLineBox.trimmedLine(" \tPage\r\n") == "Page")
        #expect(PageBlockDrawLineBox.trimmedLine("\u{00A0}Page\u{00A0}") == "Page")
        #expect(PageBlockDrawLineBox.trimmedLine("Page") == "Page")
        #expect(PageBlockDrawLineBox.trimmedLine("\n") == "")
        #expect(PageBlockDrawLineBox.trimmedLine("\r") == "")
        #expect(PageBlockDrawLineBox.trimmedLine("\n\u{200B}\r") == "\u{200B}")
        #expect(PageBlockDrawLineBox.trimmedLine("\n\u{200B}\n") == "\u{200B}")
        #expect(PageBlockDrawLineBox.trimmedLine("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(PageBlockDrawLineBox.trimmedLine("\u{3000}") == "\u{3000}")
        #expect(PageBlockDrawLineBox.trimmedLine("\u{000B}") == "\u{000B}")
        #expect(PageBlockDrawLineBox.trimmedLine("a\nb") == "a\nb")
    }

    @Test func aZeroWidthSpaceStaysOffThePageBlockLine() {
        let line = PageBlockDraw.line
        #expect(PageBlockDraw.from(line: "\u{200B}" + line) == nil)
        #expect(PageBlockDraw.from(line: line + "\u{200B}") == nil)
        #expect(PageBlockDraw.from(line: " \u{200B}" + line) == nil)
        #expect(PageBlockDraw.from(line: "\u{000B}" + line) == nil)
        #expect(PageBlockDraw.from(line: "\u{3000}" + line) == nil)
        #expect(PageBlockDraw.from(line: "\u{200B}") == nil)
        #expect(PageBlockDraw.from(line: " " + line + " ") != nil)
        #expect(PageBlockDraw.from(line: "\t" + line + "\r") != nil)
        #expect(PageBlockDraw.from(line: "\u{00A0}" + line + "\u{00A0}") != nil)
        #expect(PageBlockDraw.from(line: "\n" + line) != nil)
        #expect(PageBlockDraw.from(line: line) != nil)
        let planned = PageBlockDraw.from(line: " \t" + line + "\r\n")
        #expect(planned != nil)
        if let planned {
            #expect(cards(planned) == ["Page", "Can't"])
            #expect(planned.boltCaption(at: 0) == "Page")
            #expect(planned.boltCaption(at: ExplainBeatSchedule.gap) == "Can't")
            #expect(planned.guideBolt(at: 0) == TalkDraw.Point(x: 320, y: 320))
        }
    }
}
