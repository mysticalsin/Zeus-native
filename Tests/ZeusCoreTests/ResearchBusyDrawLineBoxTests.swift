import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the line trim inside `ResearchBusyDraw.from`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Research busy line box")
struct ResearchBusyDrawLineBoxTests {
    private func cards(_ plan: ResearchBusyDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(ResearchBusyDrawLineBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(ResearchBusyDrawLineBox.blankScalars.count == 5)
        #expect(ResearchBusyDrawLineBox.blankScalars.contains(" "))
        #expect(ResearchBusyDrawLineBox.blankScalars.contains("\t"))
        #expect(ResearchBusyDrawLineBox.blankScalars.contains("\n"))
        #expect(ResearchBusyDrawLineBox.blankScalars.contains("\r"))
        #expect(ResearchBusyDrawLineBox.blankScalars.contains("\u{00A0}"))
        #expect(!ResearchBusyDrawLineBox.blankScalars.contains("\u{200B}"))
        #expect(!ResearchBusyDrawLineBox.blankScalars.contains("\u{000B}"))
        #expect(!ResearchBusyDrawLineBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedLine() {
        #expect(ResearchBusyDrawLineBox.trimmedLine("\u{200B}") == "\u{200B}")
        #expect(ResearchBusyDrawLineBox.trimmedLine(" \u{200B} ") == "\u{200B}")
        #expect(ResearchBusyDrawLineBox.trimmedLine("\t\u{200B}\n") == "\u{200B}")
        #expect(ResearchBusyDrawLineBox.trimmedLine("\u{200B}Stop") == "\u{200B}Stop")
        #expect(ResearchBusyDrawLineBox.trimmedLine("Stop\u{200B}") == "Stop\u{200B}")
        #expect(ResearchBusyDrawLineBox.trimmedLine("St\u{200B}op") == "St\u{200B}op")
        #expect(ResearchBusyDrawLineBox.trimmedLine(" \t\n\r\u{00A0}") == "")
        #expect(ResearchBusyDrawLineBox.trimmedLine("") == "")
        #expect(ResearchBusyDrawLineBox.trimmedLine("\u{000B}Stop") == "\u{000B}Stop")
        #expect(ResearchBusyDrawLineBox.trimmedLine("\u{3000}Stop") == "\u{3000}Stop")
        #expect(ResearchBusyDrawLineBox.trimmedLine(" \tStop\r\n") == "Stop")
        #expect(ResearchBusyDrawLineBox.trimmedLine("\u{00A0}Stop\u{00A0}") == "Stop")
        #expect(ResearchBusyDrawLineBox.trimmedLine("Stop") == "Stop")
        #expect(ResearchBusyDrawLineBox.trimmedLine("\n") == "")
        #expect(ResearchBusyDrawLineBox.trimmedLine("\r") == "")
        #expect(ResearchBusyDrawLineBox.trimmedLine("\n\u{200B}\r") == "\u{200B}")
        #expect(ResearchBusyDrawLineBox.trimmedLine("\n\u{200B}\n") == "\u{200B}")
        #expect(ResearchBusyDrawLineBox.trimmedLine("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(ResearchBusyDrawLineBox.trimmedLine("\u{3000}") == "\u{3000}")
        #expect(ResearchBusyDrawLineBox.trimmedLine("\u{000B}") == "\u{000B}")
        #expect(ResearchBusyDrawLineBox.trimmedLine("a\nb") == "a\nb")
    }

    @Test func aKeptScalarStaysOffTheBusyLine() {
        let line = ResearchBusyDraw.line
        #expect(ResearchBusyDraw.from(line: "\u{200B}" + line) == nil)
        #expect(ResearchBusyDraw.from(line: line + "\u{200B}") == nil)
        #expect(ResearchBusyDraw.from(line: " \u{200B}" + line) == nil)
        #expect(ResearchBusyDraw.from(line: "\u{000B}" + line) == nil)
        #expect(ResearchBusyDraw.from(line: "\u{3000}" + line) == nil)
        #expect(ResearchBusyDraw.from(line: line + "\u{000B}") == nil)
        #expect(ResearchBusyDraw.from(line: line + "\u{3000}") == nil)
        #expect(ResearchBusyDraw.from(line: "\u{200B}") == nil)
        #expect(ResearchBusyDraw.from(line: " " + line + " ") != nil)
        #expect(ResearchBusyDraw.from(line: "\t" + line + "\r") != nil)
        #expect(ResearchBusyDraw.from(line: "\u{00A0}" + line + "\u{00A0}") != nil)
        #expect(ResearchBusyDraw.from(line: "\n" + line) != nil)
        #expect(ResearchBusyDraw.from(line: line) != nil)
        let planned = ResearchBusyDraw.from(line: " \t" + line + "\r\n")
        #expect(planned != nil)
        if let planned {
            #expect(cards(planned) == ["Research", "Stop"])
            #expect(planned.boltCaption(at: 0) == "Research")
            #expect(planned.boltCaption(at: ExplainBeatSchedule.gap) == "Stop")
            #expect(planned.guideBolt(at: 0) == TalkDraw.Point(x: 320, y: 320))
        }
    }
}
