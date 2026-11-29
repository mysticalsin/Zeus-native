import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the line trim inside `PageTargetDraw.from`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Page target line box")
struct PageTargetDrawLineBoxTests {
    private func cards(_ plan: PageTargetDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(PageTargetDrawLineBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(PageTargetDrawLineBox.blankScalars.count == 5)
        #expect(PageTargetDrawLineBox.blankScalars.contains(" "))
        #expect(PageTargetDrawLineBox.blankScalars.contains("\t"))
        #expect(PageTargetDrawLineBox.blankScalars.contains("\n"))
        #expect(PageTargetDrawLineBox.blankScalars.contains("\r"))
        #expect(PageTargetDrawLineBox.blankScalars.contains("\u{00A0}"))
        #expect(!PageTargetDrawLineBox.blankScalars.contains("\u{200B}"))
        #expect(!PageTargetDrawLineBox.blankScalars.contains("\u{000B}"))
        #expect(!PageTargetDrawLineBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedLine() {
        #expect(PageTargetDrawLineBox.trimmedLine("\u{200B}") == "\u{200B}")
        #expect(PageTargetDrawLineBox.trimmedLine(" \u{200B} ") == "\u{200B}")
        #expect(PageTargetDrawLineBox.trimmedLine("\t\u{200B}\n") == "\u{200B}")
        #expect(PageTargetDrawLineBox.trimmedLine("\u{200B}Page") == "\u{200B}Page")
        #expect(PageTargetDrawLineBox.trimmedLine("Page\u{200B}") == "Page\u{200B}")
        #expect(PageTargetDrawLineBox.trimmedLine("P\u{200B}age") == "P\u{200B}age")
        #expect(PageTargetDrawLineBox.trimmedLine(" \t\n\r\u{00A0}") == "")
        #expect(PageTargetDrawLineBox.trimmedLine("") == "")
        #expect(PageTargetDrawLineBox.trimmedLine("\u{000B}Page") == "\u{000B}Page")
        #expect(PageTargetDrawLineBox.trimmedLine("\u{3000}Page") == "\u{3000}Page")
        #expect(PageTargetDrawLineBox.trimmedLine(" \tPage\r\n") == "Page")
        #expect(PageTargetDrawLineBox.trimmedLine("\u{00A0}Page\u{00A0}") == "Page")
        #expect(PageTargetDrawLineBox.trimmedLine("Page") == "Page")
        #expect(PageTargetDrawLineBox.trimmedLine("\n") == "")
        #expect(PageTargetDrawLineBox.trimmedLine("\r") == "")
        #expect(PageTargetDrawLineBox.trimmedLine("\n\u{200B}\r") == "\u{200B}")
        #expect(PageTargetDrawLineBox.trimmedLine("\n\u{200B}\n") == "\u{200B}")
        #expect(PageTargetDrawLineBox.trimmedLine("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(PageTargetDrawLineBox.trimmedLine("\u{3000}") == "\u{3000}")
        #expect(PageTargetDrawLineBox.trimmedLine("\u{000B}") == "\u{000B}")
        #expect(PageTargetDrawLineBox.trimmedLine("a\nb") == "a\nb")
    }

    @Test func aZeroWidthSpaceStaysOffThePageTargetLine() {
        let line = PageTargetDraw.line
        #expect(PageTargetDraw.from(line: "\u{200B}" + line) == nil)
        #expect(PageTargetDraw.from(line: line + "\u{200B}") == nil)
        #expect(PageTargetDraw.from(line: " \u{200B}" + line) == nil)
        #expect(PageTargetDraw.from(line: "\u{000B}" + line) == nil)
        #expect(PageTargetDraw.from(line: "\u{3000}" + line) == nil)
        #expect(PageTargetDraw.from(line: "\u{200B}") == nil)
        #expect(PageTargetDraw.from(line: " " + line + " ") != nil)
        #expect(PageTargetDraw.from(line: "\t" + line + "\r") != nil)
        #expect(PageTargetDraw.from(line: "\u{00A0}" + line + "\u{00A0}") != nil)
        #expect(PageTargetDraw.from(line: "\n" + line) != nil)
        #expect(PageTargetDraw.from(line: line) != nil)
        let planned = PageTargetDraw.from(line: " \t" + line + "\r\n")
        #expect(planned != nil)
        if let planned {
            #expect(cards(planned) == ["Page", "Target"])
            #expect(planned.boltCaption(at: 0) == "Page")
            #expect(planned.boltCaption(at: ExplainBeatSchedule.gap) == "Target")
            #expect(planned.guideBolt(at: 0) == TalkDraw.Point(x: 320, y: 320))
        }
    }
}
