import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the line trim inside `ResearchAskDraw.from`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Research ask line box")
struct ResearchAskDrawLineBoxTests {
    private func cards(_ plan: ResearchAskDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(ResearchAskDrawLineBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(ResearchAskDrawLineBox.blankScalars.count == 5)
        #expect(ResearchAskDrawLineBox.blankScalars.contains(" "))
        #expect(ResearchAskDrawLineBox.blankScalars.contains("\t"))
        #expect(ResearchAskDrawLineBox.blankScalars.contains("\n"))
        #expect(ResearchAskDrawLineBox.blankScalars.contains("\r"))
        #expect(ResearchAskDrawLineBox.blankScalars.contains("\u{00A0}"))
        #expect(!ResearchAskDrawLineBox.blankScalars.contains("\u{200B}"))
        #expect(!ResearchAskDrawLineBox.blankScalars.contains("\u{000B}"))
        #expect(!ResearchAskDrawLineBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedLine() {
        #expect(ResearchAskDrawLineBox.trimmedLine("\u{200B}") == "\u{200B}")
        #expect(ResearchAskDrawLineBox.trimmedLine(" \u{200B} ") == "\u{200B}")
        #expect(ResearchAskDrawLineBox.trimmedLine("\t\u{200B}\n") == "\u{200B}")
        #expect(ResearchAskDrawLineBox.trimmedLine("\u{200B}Ask") == "\u{200B}Ask")
        #expect(ResearchAskDrawLineBox.trimmedLine("Ask\u{200B}") == "Ask\u{200B}")
        #expect(ResearchAskDrawLineBox.trimmedLine("A\u{200B}sk") == "A\u{200B}sk")
        #expect(ResearchAskDrawLineBox.trimmedLine(" \t\n\r\u{00A0}") == "")
        #expect(ResearchAskDrawLineBox.trimmedLine("") == "")
        #expect(ResearchAskDrawLineBox.trimmedLine("\u{000B}Ask") == "\u{000B}Ask")
        #expect(ResearchAskDrawLineBox.trimmedLine("\u{3000}Ask") == "\u{3000}Ask")
        #expect(ResearchAskDrawLineBox.trimmedLine(" \tAsk\r\n") == "Ask")
        #expect(ResearchAskDrawLineBox.trimmedLine("\u{00A0}Ask\u{00A0}") == "Ask")
        #expect(ResearchAskDrawLineBox.trimmedLine("Ask") == "Ask")
        #expect(ResearchAskDrawLineBox.trimmedLine("\n") == "")
        #expect(ResearchAskDrawLineBox.trimmedLine("\r") == "")
        #expect(ResearchAskDrawLineBox.trimmedLine("\n\u{200B}\r") == "\u{200B}")
        #expect(ResearchAskDrawLineBox.trimmedLine("\n\u{200B}\n") == "\u{200B}")
        #expect(ResearchAskDrawLineBox.trimmedLine("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(ResearchAskDrawLineBox.trimmedLine("\u{3000}") == "\u{3000}")
        #expect(ResearchAskDrawLineBox.trimmedLine("\u{000B}") == "\u{000B}")
        #expect(ResearchAskDrawLineBox.trimmedLine("a\nb") == "a\nb")
    }

    @Test func aKeptScalarStaysOffTheAskLine() {
        let line = ResearchAskDraw.line
        #expect(ResearchAskDraw.from(line: "\u{200B}" + line) == nil)
        #expect(ResearchAskDraw.from(line: line + "\u{200B}") == nil)
        #expect(ResearchAskDraw.from(line: " \u{200B}" + line) == nil)
        #expect(ResearchAskDraw.from(line: "\u{000B}" + line) == nil)
        #expect(ResearchAskDraw.from(line: "\u{3000}" + line) == nil)
        #expect(ResearchAskDraw.from(line: line + "\u{000B}") == nil)
        #expect(ResearchAskDraw.from(line: line + "\u{3000}") == nil)
        #expect(ResearchAskDraw.from(line: "\u{200B}") == nil)
        #expect(ResearchAskDraw.from(line: " " + line + " ") != nil)
        #expect(ResearchAskDraw.from(line: "\t" + line + "\r") != nil)
        #expect(ResearchAskDraw.from(line: "\u{00A0}" + line + "\u{00A0}") != nil)
        #expect(ResearchAskDraw.from(line: "\n" + line) != nil)
        #expect(ResearchAskDraw.from(line: line) != nil)
        let planned = ResearchAskDraw.from(line: " \t" + line + "\r\n")
        #expect(planned != nil)
        if let planned {
            #expect(cards(planned) == ["Research", "Ask"])
            #expect(planned.boltCaption(at: 0) == "Research")
            #expect(planned.boltCaption(at: ExplainBeatSchedule.gap) == "Ask")
            #expect(planned.guideBolt(at: 0) == TalkDraw.Point(x: 320, y: 320))
        }
    }
}
