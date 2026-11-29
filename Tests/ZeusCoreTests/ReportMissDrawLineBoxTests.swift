import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the line trim inside `ReportMissDraw.from`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Report miss line box")
struct ReportMissDrawLineBoxTests {
    private func cards(_ plan: ReportMissDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(ReportMissDrawLineBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(ReportMissDrawLineBox.blankScalars.count == 5)
        #expect(ReportMissDrawLineBox.blankScalars.contains(" "))
        #expect(ReportMissDrawLineBox.blankScalars.contains("\t"))
        #expect(ReportMissDrawLineBox.blankScalars.contains("\n"))
        #expect(ReportMissDrawLineBox.blankScalars.contains("\r"))
        #expect(ReportMissDrawLineBox.blankScalars.contains("\u{00A0}"))
        #expect(!ReportMissDrawLineBox.blankScalars.contains("\u{200B}"))
        #expect(!ReportMissDrawLineBox.blankScalars.contains("\u{000B}"))
        #expect(!ReportMissDrawLineBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedLine() {
        #expect(ReportMissDrawLineBox.trimmedLine("\u{200B}") == "\u{200B}")
        #expect(ReportMissDrawLineBox.trimmedLine(" \u{200B} ") == "\u{200B}")
        #expect(ReportMissDrawLineBox.trimmedLine("\t\u{200B}\n") == "\u{200B}")
        #expect(ReportMissDrawLineBox.trimmedLine("\u{200B}Report") == "\u{200B}Report")
        #expect(ReportMissDrawLineBox.trimmedLine("Report\u{200B}") == "Report\u{200B}")
        #expect(ReportMissDrawLineBox.trimmedLine("R\u{200B}eport") == "R\u{200B}eport")
        #expect(ReportMissDrawLineBox.trimmedLine(" \t\n\r\u{00A0}") == "")
        #expect(ReportMissDrawLineBox.trimmedLine("") == "")
        #expect(ReportMissDrawLineBox.trimmedLine("\u{000B}Report") == "\u{000B}Report")
        #expect(ReportMissDrawLineBox.trimmedLine("\u{3000}Report") == "\u{3000}Report")
        #expect(ReportMissDrawLineBox.trimmedLine(" \tReport\r\n") == "Report")
        #expect(ReportMissDrawLineBox.trimmedLine("\u{00A0}Report\u{00A0}") == "Report")
        #expect(ReportMissDrawLineBox.trimmedLine("Report") == "Report")
        #expect(ReportMissDrawLineBox.trimmedLine("\n") == "")
        #expect(ReportMissDrawLineBox.trimmedLine("\r") == "")
        #expect(ReportMissDrawLineBox.trimmedLine("\n\u{200B}\r") == "\u{200B}")
        #expect(ReportMissDrawLineBox.trimmedLine("\n\u{200B}\n") == "\u{200B}")
        #expect(ReportMissDrawLineBox.trimmedLine("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(ReportMissDrawLineBox.trimmedLine("\u{3000}") == "\u{3000}")
        #expect(ReportMissDrawLineBox.trimmedLine("\u{000B}") == "\u{000B}")
        #expect(ReportMissDrawLineBox.trimmedLine("a\nb") == "a\nb")
    }

    @Test func aKeptScalarChangesWhetherTheMissDraws() {
        let tail = ReportMissDraw.tail
        let line = "Tides." + tail
        #expect(ReportMissDraw.from(line: "\u{200B}" + tail) != nil)
        #expect(ReportMissDraw.from(line: line + "\u{200B}") == nil)
        #expect(ReportMissDraw.from(line: " \u{200B}" + tail) != nil)
        #expect(ReportMissDraw.from(line: "\u{000B}" + tail) != nil)
        #expect(ReportMissDraw.from(line: "\u{3000}" + tail) != nil)
        #expect(ReportMissDraw.from(line: line + "\u{000B}") == nil)
        #expect(ReportMissDraw.from(line: line + "\u{3000}") == nil)
        #expect(ReportMissDraw.from(line: "\u{200B}") == nil)
        #expect(ReportMissDraw.from(line: " " + line + " ") != nil)
        #expect(ReportMissDraw.from(line: "\t" + line + "\r") != nil)
        #expect(ReportMissDraw.from(line: "\u{00A0}" + line + "\u{00A0}") != nil)
        #expect(ReportMissDraw.from(line: "\n" + line) != nil)
        #expect(ReportMissDraw.from(line: line) != nil)
        let planned = ReportMissDraw.from(line: " \t" + line + "\r\n")
        #expect(planned != nil)
        if let planned {
            #expect(cards(planned) == ["Report", "Not saved"])
            #expect(planned.boltCaption(at: 0) == "Report")
            #expect(planned.boltCaption(at: ExplainBeatSchedule.gap) == "Not saved")
            #expect(planned.guideBolt(at: 0) == TalkDraw.Point(x: 320, y: 320))
        }
    }
}
