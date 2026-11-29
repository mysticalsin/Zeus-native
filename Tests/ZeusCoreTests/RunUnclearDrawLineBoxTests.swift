import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the line trim inside `RunUnclearDraw.from`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Unclear run line box")
struct RunUnclearDrawLineBoxTests {
    private func cards(_ plan: RunUnclearDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(RunUnclearDrawLineBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(RunUnclearDrawLineBox.blankScalars.count == 5)
        #expect(RunUnclearDrawLineBox.blankScalars.contains(" "))
        #expect(RunUnclearDrawLineBox.blankScalars.contains("\t"))
        #expect(RunUnclearDrawLineBox.blankScalars.contains("\n"))
        #expect(RunUnclearDrawLineBox.blankScalars.contains("\r"))
        #expect(RunUnclearDrawLineBox.blankScalars.contains("\u{00A0}"))
        #expect(!RunUnclearDrawLineBox.blankScalars.contains("\u{200B}"))
        #expect(!RunUnclearDrawLineBox.blankScalars.contains("\u{000B}"))
        #expect(!RunUnclearDrawLineBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedLine() {
        #expect(RunUnclearDrawLineBox.trimmedLine("\u{200B}") == "\u{200B}")
        #expect(RunUnclearDrawLineBox.trimmedLine(" \u{200B} ") == "\u{200B}")
        #expect(RunUnclearDrawLineBox.trimmedLine("\t\u{200B}\n") == "\u{200B}")
        #expect(RunUnclearDrawLineBox.trimmedLine("\u{200B}Unclear") == "\u{200B}Unclear")
        #expect(RunUnclearDrawLineBox.trimmedLine("Unclear\u{200B}") == "Unclear\u{200B}")
        #expect(RunUnclearDrawLineBox.trimmedLine("Un\u{200B}clear") == "Un\u{200B}clear")
        #expect(RunUnclearDrawLineBox.trimmedLine(" \t\n\r\u{00A0}") == "")
        #expect(RunUnclearDrawLineBox.trimmedLine("") == "")
        #expect(RunUnclearDrawLineBox.trimmedLine("\u{000B}Unclear") == "\u{000B}Unclear")
        #expect(RunUnclearDrawLineBox.trimmedLine("\u{3000}Unclear") == "\u{3000}Unclear")
        #expect(RunUnclearDrawLineBox.trimmedLine(" \tUnclear\r\n") == "Unclear")
        #expect(RunUnclearDrawLineBox.trimmedLine("\u{00A0}Unclear\u{00A0}") == "Unclear")
        #expect(RunUnclearDrawLineBox.trimmedLine("Unclear") == "Unclear")
        #expect(RunUnclearDrawLineBox.trimmedLine("\n") == "")
        #expect(RunUnclearDrawLineBox.trimmedLine("\r") == "")
        #expect(RunUnclearDrawLineBox.trimmedLine("\n\u{200B}\r") == "\u{200B}")
        #expect(RunUnclearDrawLineBox.trimmedLine("\n\u{200B}\n") == "\u{200B}")
        #expect(RunUnclearDrawLineBox.trimmedLine("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(RunUnclearDrawLineBox.trimmedLine("\u{3000}") == "\u{3000}")
        #expect(RunUnclearDrawLineBox.trimmedLine("\u{000B}") == "\u{000B}")
        #expect(RunUnclearDrawLineBox.trimmedLine("a\nb") == "a\nb")
    }

    @Test func aKeptScalarStaysOffTheUnclearLine() {
        let line = RunUnclearDraw.line
        #expect(RunUnclearDraw.from(line: "\u{200B}" + line) == nil)
        #expect(RunUnclearDraw.from(line: line + "\u{200B}") == nil)
        #expect(RunUnclearDraw.from(line: " \u{200B}" + line) == nil)
        #expect(RunUnclearDraw.from(line: "\u{000B}" + line) == nil)
        #expect(RunUnclearDraw.from(line: "\u{3000}" + line) == nil)
        #expect(RunUnclearDraw.from(line: line + "\u{000B}") == nil)
        #expect(RunUnclearDraw.from(line: line + "\u{3000}") == nil)
        #expect(RunUnclearDraw.from(line: "\u{200B}") == nil)
        #expect(RunUnclearDraw.from(line: " " + line + " ") != nil)
        #expect(RunUnclearDraw.from(line: "\t" + line + "\r") != nil)
        #expect(RunUnclearDraw.from(line: "\u{00A0}" + line + "\u{00A0}") != nil)
        #expect(RunUnclearDraw.from(line: "\n" + line) != nil)
        #expect(RunUnclearDraw.from(line: line) != nil)
        let planned = RunUnclearDraw.from(line: " \t" + line + "\r\n")
        #expect(planned != nil)
        if let planned {
            #expect(cards(planned) == ["Command", "Unclear"])
            #expect(planned.boltCaption(at: 0) == "Command")
            #expect(planned.boltCaption(at: ExplainBeatSchedule.gap) == "Unclear")
            #expect(planned.guideBolt(at: 0) == TalkDraw.Point(x: 320, y: 320))
        }
    }
}
