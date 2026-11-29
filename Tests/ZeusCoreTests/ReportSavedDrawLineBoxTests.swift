import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the line trim inside `ReportSavedDraw.from`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Report saved line box")
struct ReportSavedDrawLineBoxTests {
    private func cards(_ plan: ReportSavedDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(ReportSavedDrawLineBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(ReportSavedDrawLineBox.blankScalars.count == 5)
        #expect(ReportSavedDrawLineBox.blankScalars.contains(" "))
        #expect(ReportSavedDrawLineBox.blankScalars.contains("\t"))
        #expect(ReportSavedDrawLineBox.blankScalars.contains("\n"))
        #expect(ReportSavedDrawLineBox.blankScalars.contains("\r"))
        #expect(ReportSavedDrawLineBox.blankScalars.contains("\u{00A0}"))
        #expect(!ReportSavedDrawLineBox.blankScalars.contains("\u{200B}"))
        #expect(!ReportSavedDrawLineBox.blankScalars.contains("\u{000B}"))
        #expect(!ReportSavedDrawLineBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedLine() {
        #expect(ReportSavedDrawLineBox.trimmedLine("\u{200B}") == "\u{200B}")
        #expect(ReportSavedDrawLineBox.trimmedLine(" \u{200B} ") == "\u{200B}")
        #expect(ReportSavedDrawLineBox.trimmedLine("\t\u{200B}\n") == "\u{200B}")
        #expect(ReportSavedDrawLineBox.trimmedLine("\u{200B}Saved") == "\u{200B}Saved")
        #expect(ReportSavedDrawLineBox.trimmedLine("Saved\u{200B}") == "Saved\u{200B}")
        #expect(ReportSavedDrawLineBox.trimmedLine("S\u{200B}aved") == "S\u{200B}aved")
        #expect(ReportSavedDrawLineBox.trimmedLine(" \t\n\r\u{00A0}") == "")
        #expect(ReportSavedDrawLineBox.trimmedLine("") == "")
        #expect(ReportSavedDrawLineBox.trimmedLine("\u{000B}Saved") == "\u{000B}Saved")
        #expect(ReportSavedDrawLineBox.trimmedLine("\u{3000}Saved") == "\u{3000}Saved")
        #expect(ReportSavedDrawLineBox.trimmedLine(" \tSaved\r\n") == "Saved")
        #expect(ReportSavedDrawLineBox.trimmedLine("\u{00A0}Saved\u{00A0}") == "Saved")
        #expect(ReportSavedDrawLineBox.trimmedLine("Saved") == "Saved")
        #expect(ReportSavedDrawLineBox.trimmedLine("\n") == "")
        #expect(ReportSavedDrawLineBox.trimmedLine("\r") == "")
        #expect(ReportSavedDrawLineBox.trimmedLine("\n\u{200B}\r") == "\u{200B}")
        #expect(ReportSavedDrawLineBox.trimmedLine("\n\u{200B}\n") == "\u{200B}")
        #expect(ReportSavedDrawLineBox.trimmedLine("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(ReportSavedDrawLineBox.trimmedLine("\u{3000}") == "\u{3000}")
        #expect(ReportSavedDrawLineBox.trimmedLine("\u{000B}") == "\u{000B}")
        #expect(ReportSavedDrawLineBox.trimmedLine("a\nb") == "a\nb")
    }

    @Test func aKeptScalarStaysOffTheSavedLine() {
        let line = ReportSavedDraw.line
        #expect(ReportSavedDraw.from(line: "\u{200B}" + line) == nil)
        #expect(ReportSavedDraw.from(line: line + "\u{200B}") == nil)
        #expect(ReportSavedDraw.from(line: " \u{200B}" + line) == nil)
        #expect(ReportSavedDraw.from(line: "\u{000B}" + line) == nil)
        #expect(ReportSavedDraw.from(line: "\u{3000}" + line) == nil)
        #expect(ReportSavedDraw.from(line: line + "\u{000B}") == nil)
        #expect(ReportSavedDraw.from(line: line + "\u{3000}") == nil)
        #expect(ReportSavedDraw.from(line: "\u{200B}") == nil)
        #expect(ReportSavedDraw.from(line: " " + line + " ") != nil)
        #expect(ReportSavedDraw.from(line: "\t" + line + "\r") != nil)
        #expect(ReportSavedDraw.from(line: "\u{00A0}" + line + "\u{00A0}") != nil)
        #expect(ReportSavedDraw.from(line: "\n" + line) != nil)
        #expect(ReportSavedDraw.from(line: line) != nil)
        let planned = ReportSavedDraw.from(line: " \t" + line + "\r\n")
        #expect(planned != nil)
        if let planned {
            #expect(cards(planned) == ["Report", "Saved"])
            #expect(planned.boltCaption(at: 0) == "Report")
            #expect(planned.boltCaption(at: ExplainBeatSchedule.gap) == "Saved")
            #expect(planned.guideBolt(at: 0) == TalkDraw.Point(x: 320, y: 320))
        }
    }
}
