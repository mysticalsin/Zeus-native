import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the line trim inside `PageListDraw.from`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Page list line box")
struct PageListDrawLineBoxTests {
    private func cards(_ plan: PageListDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(PageListDrawLineBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(PageListDrawLineBox.blankScalars.count == 5)
        #expect(PageListDrawLineBox.blankScalars.contains(" "))
        #expect(PageListDrawLineBox.blankScalars.contains("\t"))
        #expect(PageListDrawLineBox.blankScalars.contains("\n"))
        #expect(PageListDrawLineBox.blankScalars.contains("\r"))
        #expect(PageListDrawLineBox.blankScalars.contains("\u{00A0}"))
        #expect(!PageListDrawLineBox.blankScalars.contains("\u{200B}"))
        #expect(!PageListDrawLineBox.blankScalars.contains("\u{000B}"))
        #expect(!PageListDrawLineBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedLine() {
        #expect(PageListDrawLineBox.trimmedLine("\u{200B}") == "\u{200B}")
        #expect(PageListDrawLineBox.trimmedLine(" \u{200B} ") == "\u{200B}")
        #expect(PageListDrawLineBox.trimmedLine("\t\u{200B}\n") == "\u{200B}")
        #expect(PageListDrawLineBox.trimmedLine("\u{200B}Page") == "\u{200B}Page")
        #expect(PageListDrawLineBox.trimmedLine("Page\u{200B}") == "Page\u{200B}")
        #expect(PageListDrawLineBox.trimmedLine("P\u{200B}age") == "P\u{200B}age")
        #expect(PageListDrawLineBox.trimmedLine(" \t\n\r\u{00A0}") == "")
        #expect(PageListDrawLineBox.trimmedLine("") == "")
        #expect(PageListDrawLineBox.trimmedLine("\u{000B}Page") == "\u{000B}Page")
        #expect(PageListDrawLineBox.trimmedLine("\u{3000}Page") == "\u{3000}Page")
        #expect(PageListDrawLineBox.trimmedLine(" \tPage\r\n") == "Page")
        #expect(PageListDrawLineBox.trimmedLine("\u{00A0}Page\u{00A0}") == "Page")
        #expect(PageListDrawLineBox.trimmedLine("Page") == "Page")
        #expect(PageListDrawLineBox.trimmedLine("\n") == "")
        #expect(PageListDrawLineBox.trimmedLine("\r") == "")
        #expect(PageListDrawLineBox.trimmedLine("\n\u{200B}\r") == "\u{200B}")
        #expect(PageListDrawLineBox.trimmedLine("\n\u{200B}\n") == "\u{200B}")
        #expect(PageListDrawLineBox.trimmedLine("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(PageListDrawLineBox.trimmedLine("\u{3000}") == "\u{3000}")
        #expect(PageListDrawLineBox.trimmedLine("\u{000B}") == "\u{000B}")
        #expect(PageListDrawLineBox.trimmedLine("a\nb") == "a\nb")
    }

    @Test func aZeroWidthSpaceStaysOffThePageListLine() {
        let line = PageListDraw.line
        #expect(PageListDraw.from(line: "\u{200B}" + line) == nil)
        #expect(PageListDraw.from(line: line + "\u{200B}") == nil)
        #expect(PageListDraw.from(line: " \u{200B}" + line) == nil)
        #expect(PageListDraw.from(line: "\u{000B}" + line) == nil)
        #expect(PageListDraw.from(line: "\u{3000}" + line) == nil)
        #expect(PageListDraw.from(line: "\u{200B}") == nil)
        #expect(PageListDraw.from(line: " " + line + " ") != nil)
        #expect(PageListDraw.from(line: "\t" + line + "\r") != nil)
        #expect(PageListDraw.from(line: "\u{00A0}" + line + "\u{00A0}") != nil)
        #expect(PageListDraw.from(line: "\n" + line) != nil)
        #expect(PageListDraw.from(line: line) != nil)
        let planned = PageListDraw.from(line: " \t" + line + "\r\n")
        #expect(planned != nil)
        if let planned {
            #expect(cards(planned) == ["Pages", "Unread"])
            #expect(planned.boltCaption(at: 0) == "Pages")
            #expect(planned.boltCaption(at: ExplainBeatSchedule.gap) == "Unread")
            #expect(planned.guideBolt(at: 0) == TalkDraw.Point(x: 320, y: 320))
        }
    }
}
