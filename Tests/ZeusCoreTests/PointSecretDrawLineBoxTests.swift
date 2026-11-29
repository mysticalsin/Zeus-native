import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the line trim inside `PointSecretDraw.from`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Point secret line box")
struct PointSecretDrawLineBoxTests {
    private func cards(_ plan: PointSecretDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(PointSecretDrawLineBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(PointSecretDrawLineBox.blankScalars.count == 5)
        #expect(PointSecretDrawLineBox.blankScalars.contains(" "))
        #expect(PointSecretDrawLineBox.blankScalars.contains("\t"))
        #expect(PointSecretDrawLineBox.blankScalars.contains("\n"))
        #expect(PointSecretDrawLineBox.blankScalars.contains("\r"))
        #expect(PointSecretDrawLineBox.blankScalars.contains("\u{00A0}"))
        #expect(!PointSecretDrawLineBox.blankScalars.contains("\u{200B}"))
        #expect(!PointSecretDrawLineBox.blankScalars.contains("\u{000B}"))
        #expect(!PointSecretDrawLineBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedLine() {
        #expect(PointSecretDrawLineBox.trimmedLine("\u{200B}") == "\u{200B}")
        #expect(PointSecretDrawLineBox.trimmedLine(" \u{200B} ") == "\u{200B}")
        #expect(PointSecretDrawLineBox.trimmedLine("\t\u{200B}\n") == "\u{200B}")
        #expect(PointSecretDrawLineBox.trimmedLine("\u{200B}Secret") == "\u{200B}Secret")
        #expect(PointSecretDrawLineBox.trimmedLine("Secret\u{200B}") == "Secret\u{200B}")
        #expect(PointSecretDrawLineBox.trimmedLine("S\u{200B}ecret") == "S\u{200B}ecret")
        #expect(PointSecretDrawLineBox.trimmedLine(" \t\n\r\u{00A0}") == "")
        #expect(PointSecretDrawLineBox.trimmedLine("") == "")
        #expect(PointSecretDrawLineBox.trimmedLine("\u{000B}Secret") == "\u{000B}Secret")
        #expect(PointSecretDrawLineBox.trimmedLine("\u{3000}Secret") == "\u{3000}Secret")
        #expect(PointSecretDrawLineBox.trimmedLine(" \tSecret\r\n") == "Secret")
        #expect(PointSecretDrawLineBox.trimmedLine("\u{00A0}Secret\u{00A0}") == "Secret")
        #expect(PointSecretDrawLineBox.trimmedLine("Secret") == "Secret")
        #expect(PointSecretDrawLineBox.trimmedLine("\n") == "")
        #expect(PointSecretDrawLineBox.trimmedLine("\r") == "")
        #expect(PointSecretDrawLineBox.trimmedLine("\n\u{200B}\r") == "\u{200B}")
        #expect(PointSecretDrawLineBox.trimmedLine("\n\u{200B}\n") == "\u{200B}")
        #expect(PointSecretDrawLineBox.trimmedLine("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(PointSecretDrawLineBox.trimmedLine("\u{3000}") == "\u{3000}")
        #expect(PointSecretDrawLineBox.trimmedLine("\u{000B}") == "\u{000B}")
        #expect(PointSecretDrawLineBox.trimmedLine("a\nb") == "a\nb")
    }

    @Test func aZeroWidthSpaceStaysOffThePointSecretLine() {
        let line = PointSecretDraw.line
        #expect(PointSecretDraw.from(line: "\u{200B}" + line) == nil)
        #expect(PointSecretDraw.from(line: line + "\u{200B}") == nil)
        #expect(PointSecretDraw.from(line: " \u{200B}" + line) == nil)
        #expect(PointSecretDraw.from(line: "\u{000B}" + line) == nil)
        #expect(PointSecretDraw.from(line: "\u{3000}" + line) == nil)
        #expect(PointSecretDraw.from(line: "\u{200B}") == nil)
        #expect(PointSecretDraw.from(line: " " + line + " ") != nil)
        #expect(PointSecretDraw.from(line: "\t" + line + "\r") != nil)
        #expect(PointSecretDraw.from(line: "\u{00A0}" + line + "\u{00A0}") != nil)
        #expect(PointSecretDraw.from(line: "\n" + line) != nil)
        #expect(PointSecretDraw.from(line: line) != nil)
        let planned = PointSecretDraw.from(line: " \t" + line + "\r\n")
        #expect(planned != nil)
        if let planned {
            #expect(cards(planned) == ["Point", "Secret"])
            #expect(planned.boltCaption(at: 0) == "Point")
            #expect(planned.boltCaption(at: ExplainBeatSchedule.gap) == "Secret")
            #expect(planned.guideBolt(at: 0) == TalkDraw.Point(x: 320, y: 320))
        }
    }
}
