import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the line trim inside `PageUntouchedDraw.from`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Page untouched line box")
struct PageUntouchedDrawLineBoxTests {
    private func cards(_ plan: PageUntouchedDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(PageUntouchedDrawLineBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(PageUntouchedDrawLineBox.blankScalars.count == 5)
        #expect(PageUntouchedDrawLineBox.blankScalars.contains(" "))
        #expect(PageUntouchedDrawLineBox.blankScalars.contains("\t"))
        #expect(PageUntouchedDrawLineBox.blankScalars.contains("\n"))
        #expect(PageUntouchedDrawLineBox.blankScalars.contains("\r"))
        #expect(PageUntouchedDrawLineBox.blankScalars.contains("\u{00A0}"))
        #expect(!PageUntouchedDrawLineBox.blankScalars.contains("\u{200B}"))
        #expect(!PageUntouchedDrawLineBox.blankScalars.contains("\u{000B}"))
        #expect(!PageUntouchedDrawLineBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedLine() {
        #expect(PageUntouchedDrawLineBox.trimmedLine("\u{200B}") == "\u{200B}")
        #expect(PageUntouchedDrawLineBox.trimmedLine(" \u{200B} ") == "\u{200B}")
        #expect(PageUntouchedDrawLineBox.trimmedLine("\t\u{200B}\n") == "\u{200B}")
        #expect(PageUntouchedDrawLineBox.trimmedLine("\u{200B}Page") == "\u{200B}Page")
        #expect(PageUntouchedDrawLineBox.trimmedLine("Page\u{200B}") == "Page\u{200B}")
        #expect(PageUntouchedDrawLineBox.trimmedLine("P\u{200B}age") == "P\u{200B}age")
        #expect(PageUntouchedDrawLineBox.trimmedLine(" \t\n\r\u{00A0}") == "")
        #expect(PageUntouchedDrawLineBox.trimmedLine("") == "")
        #expect(PageUntouchedDrawLineBox.trimmedLine("\u{000B}Page") == "\u{000B}Page")
        #expect(PageUntouchedDrawLineBox.trimmedLine("\u{3000}Page") == "\u{3000}Page")
        #expect(PageUntouchedDrawLineBox.trimmedLine(" \tPage\r\n") == "Page")
        #expect(PageUntouchedDrawLineBox.trimmedLine("\u{00A0}Page\u{00A0}") == "Page")
        #expect(PageUntouchedDrawLineBox.trimmedLine("Page") == "Page")
        #expect(PageUntouchedDrawLineBox.trimmedLine("\n") == "")
        #expect(PageUntouchedDrawLineBox.trimmedLine("\r") == "")
        #expect(PageUntouchedDrawLineBox.trimmedLine("\n\u{200B}\r") == "\u{200B}")
        #expect(PageUntouchedDrawLineBox.trimmedLine("\n\u{200B}\n") == "\u{200B}")
        #expect(PageUntouchedDrawLineBox.trimmedLine("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(PageUntouchedDrawLineBox.trimmedLine("\u{3000}") == "\u{3000}")
        #expect(PageUntouchedDrawLineBox.trimmedLine("\u{000B}") == "\u{000B}")
        #expect(PageUntouchedDrawLineBox.trimmedLine("a\nb") == "a\nb")
    }

    @Test func aZeroWidthSpaceStaysOffThePageUntouchedLine() {
        let line = PageUntouchedDraw.unknown
        #expect(PageUntouchedDraw.from(line: "\u{200B}" + line) == nil)
        #expect(PageUntouchedDraw.from(line: line + "\u{200B}") == nil)
        #expect(PageUntouchedDraw.from(line: " \u{200B}" + line) == nil)
        #expect(PageUntouchedDraw.from(line: "\u{000B}" + line) == nil)
        #expect(PageUntouchedDraw.from(line: "\u{3000}" + line) == nil)
        #expect(PageUntouchedDraw.from(line: "\u{200B}") == nil)
        #expect(PageUntouchedDraw.from(line: " " + line + " ") != nil)
        #expect(PageUntouchedDraw.from(line: "\t" + line + "\r") != nil)
        #expect(PageUntouchedDraw.from(line: "\u{00A0}" + line + "\u{00A0}") != nil)
        #expect(PageUntouchedDraw.from(line: "\n" + line) != nil)
        #expect(PageUntouchedDraw.from(line: line) != nil)
        let planned = PageUntouchedDraw.from(line: " \t" + line + "\r\n")
        #expect(planned != nil)
        if let planned {
            #expect(cards(planned) == ["Chrome", "Untouched"])
            #expect(planned.boltCaption(at: 0) == "Chrome")
            #expect(planned.boltCaption(at: ExplainBeatSchedule.gap) == "Untouched")
            #expect(planned.guideBolt(at: 0) == TalkDraw.Point(x: 320, y: 320))
        }
    }
}
