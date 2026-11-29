import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the line trim inside `PageStaleDraw.from`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Page stale line box")
struct PageStaleDrawLineBoxTests {
    private func cards(_ plan: PageStaleDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(PageStaleDrawLineBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(PageStaleDrawLineBox.blankScalars.count == 5)
        #expect(PageStaleDrawLineBox.blankScalars.contains(" "))
        #expect(PageStaleDrawLineBox.blankScalars.contains("\t"))
        #expect(PageStaleDrawLineBox.blankScalars.contains("\n"))
        #expect(PageStaleDrawLineBox.blankScalars.contains("\r"))
        #expect(PageStaleDrawLineBox.blankScalars.contains("\u{00A0}"))
        #expect(!PageStaleDrawLineBox.blankScalars.contains("\u{200B}"))
        #expect(!PageStaleDrawLineBox.blankScalars.contains("\u{000B}"))
        #expect(!PageStaleDrawLineBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedLine() {
        #expect(PageStaleDrawLineBox.trimmedLine("\u{200B}") == "\u{200B}")
        #expect(PageStaleDrawLineBox.trimmedLine(" \u{200B} ") == "\u{200B}")
        #expect(PageStaleDrawLineBox.trimmedLine("\t\u{200B}\n") == "\u{200B}")
        #expect(PageStaleDrawLineBox.trimmedLine("\u{200B}Page") == "\u{200B}Page")
        #expect(PageStaleDrawLineBox.trimmedLine("Page\u{200B}") == "Page\u{200B}")
        #expect(PageStaleDrawLineBox.trimmedLine("P\u{200B}age") == "P\u{200B}age")
        #expect(PageStaleDrawLineBox.trimmedLine(" \t\n\r\u{00A0}") == "")
        #expect(PageStaleDrawLineBox.trimmedLine("") == "")
        #expect(PageStaleDrawLineBox.trimmedLine("\u{000B}Page") == "\u{000B}Page")
        #expect(PageStaleDrawLineBox.trimmedLine("\u{3000}Page") == "\u{3000}Page")
        #expect(PageStaleDrawLineBox.trimmedLine(" \tPage\r\n") == "Page")
        #expect(PageStaleDrawLineBox.trimmedLine("\u{00A0}Page\u{00A0}") == "Page")
        #expect(PageStaleDrawLineBox.trimmedLine("Page") == "Page")
        #expect(PageStaleDrawLineBox.trimmedLine("\n") == "")
        #expect(PageStaleDrawLineBox.trimmedLine("\r") == "")
        #expect(PageStaleDrawLineBox.trimmedLine("\n\u{200B}\r") == "\u{200B}")
        #expect(PageStaleDrawLineBox.trimmedLine("\n\u{200B}\n") == "\u{200B}")
        #expect(PageStaleDrawLineBox.trimmedLine("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(PageStaleDrawLineBox.trimmedLine("\u{3000}") == "\u{3000}")
        #expect(PageStaleDrawLineBox.trimmedLine("\u{000B}") == "\u{000B}")
        #expect(PageStaleDrawLineBox.trimmedLine("a\nb") == "a\nb")
    }

    @Test func aZeroWidthSpaceStaysOffThePageStaleLine() {
        let line = PageStaleDraw.line
        #expect(PageStaleDraw.from(line: "\u{200B}" + line) == nil)
        #expect(PageStaleDraw.from(line: line + "\u{200B}") == nil)
        #expect(PageStaleDraw.from(line: " \u{200B}" + line) == nil)
        #expect(PageStaleDraw.from(line: "\u{000B}" + line) == nil)
        #expect(PageStaleDraw.from(line: "\u{3000}" + line) == nil)
        #expect(PageStaleDraw.from(line: "\u{200B}") == nil)
        #expect(PageStaleDraw.from(line: " " + line + " ") != nil)
        #expect(PageStaleDraw.from(line: "\t" + line + "\r") != nil)
        #expect(PageStaleDraw.from(line: "\u{00A0}" + line + "\u{00A0}") != nil)
        #expect(PageStaleDraw.from(line: "\n" + line) != nil)
        #expect(PageStaleDraw.from(line: line) != nil)
        let planned = PageStaleDraw.from(line: " \t" + line + "\r\n")
        #expect(planned != nil)
        if let planned {
            #expect(cards(planned) == ["Page", "Changed"])
            #expect(planned.boltCaption(at: 0) == "Page")
            #expect(planned.boltCaption(at: ExplainBeatSchedule.gap) == "Changed")
            #expect(planned.guideBolt(at: 0) == TalkDraw.Point(x: 320, y: 320))
        }
    }
}
