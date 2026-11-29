import Foundation
import Testing
@testable import ZeusCore

struct ApprovalDrawTests {
    @Test func theThreeVerdictsNameTheCard() throws {
        let approved = try #require(ApprovalDraw.plan(result: "Approved"))
        let denied = try #require(ApprovalDraw.plan(result: "Denied"))
        let handed = try #require(ApprovalDraw.plan(result: "Over to the app"))
        func cards(_ plan: ApprovalDraw) -> [String] {
            plan.draw.marks.compactMap { mark in
                if case .card(_, let text) = mark.shape { return text }
                return nil
            }
        }
        #expect(cards(approved) == ["Approval", "Approved"])
        #expect(cards(denied) == ["Approval", "Denied"])
        #expect(cards(handed) == ["Approval", "Over to the app"])
        #expect(approved.boltCaption(at: 0) == "Approval")
        #expect(approved.boltCaption(at: 100) == "Approved")
        #expect(handed.boltCaption(at: 100) == "Over to the app")
        #expect(approved.guideBolt(at: 0) == TalkDraw.Point(x: 320, y: 320))
        #expect(approved.guideBolt(at: ExplainBeatSchedule.gap) == TalkDraw.Point(x: 920, y: 180))
    }

    @Test func otherWordsAreNotAVerdict() {
        #expect(ApprovalDraw.plan(result: "") == nil)
        #expect(ApprovalDraw.plan(result: " ") == nil)
        #expect(ApprovalDraw.plan(result: "Allowed") == nil)
        #expect(ApprovalDraw.plan(result: "Open Safari") == nil)
        #expect(ApprovalDraw.plan(result: "Done") == nil)
    }
}

/// A zero-width space stays on the line trim inside `ApprovalDraw.plan`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Approval line box")
struct ApprovalDrawLineBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(ApprovalDrawLineBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(ApprovalDrawLineBox.blankScalars.count == 5)
        #expect(ApprovalDrawLineBox.blankScalars.contains(" "))
        #expect(ApprovalDrawLineBox.blankScalars.contains("\t"))
        #expect(ApprovalDrawLineBox.blankScalars.contains("\n"))
        #expect(ApprovalDrawLineBox.blankScalars.contains("\r"))
        #expect(ApprovalDrawLineBox.blankScalars.contains("\u{00A0}"))
        #expect(!ApprovalDrawLineBox.blankScalars.contains("\u{200B}"))
        #expect(!ApprovalDrawLineBox.blankScalars.contains("\u{000B}"))
        #expect(!ApprovalDrawLineBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedLine() {
        let line = "Approved"
        #expect(ApprovalDrawLineBox.trimmedLine("\u{200B}") == "\u{200B}")
        #expect(ApprovalDrawLineBox.trimmedLine(" \u{200B} ") == "\u{200B}")
        #expect(ApprovalDrawLineBox.trimmedLine("\t\u{200B}\n") == "\u{200B}")
        #expect(ApprovalDrawLineBox.trimmedLine("\u{200B}" + line) == "\u{200B}" + line)
        #expect(ApprovalDrawLineBox.trimmedLine(line + "\u{200B}") == line + "\u{200B}")
        #expect(ApprovalDrawLineBox.trimmedLine("Appr\u{200B}oved") == "Appr\u{200B}oved")
        #expect(ApprovalDrawLineBox.trimmedLine(" \t\n\r\u{00A0}") == "")
        #expect(ApprovalDrawLineBox.trimmedLine("") == "")
        #expect(ApprovalDrawLineBox.trimmedLine("\u{000B}" + line) == "\u{000B}" + line)
        #expect(ApprovalDrawLineBox.trimmedLine("\u{3000}" + line) == "\u{3000}" + line)
        #expect(ApprovalDrawLineBox.trimmedLine(" \t" + line + "\r\n") == line)
        #expect(ApprovalDrawLineBox.trimmedLine("\u{00A0}" + line + "\u{00A0}") == line)
        #expect(ApprovalDrawLineBox.trimmedLine(line) == line)
        #expect(ApprovalDrawLineBox.trimmedLine("\n") == "")
        #expect(ApprovalDrawLineBox.trimmedLine("\r") == "")
        #expect(ApprovalDrawLineBox.trimmedLine("\n\u{200B}\r") == "\u{200B}")
        #expect(ApprovalDrawLineBox.trimmedLine("\n\u{200B}\n") == "\u{200B}")
        #expect(ApprovalDrawLineBox.trimmedLine("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(ApprovalDrawLineBox.trimmedLine("\u{3000}") == "\u{3000}")
        #expect(ApprovalDrawLineBox.trimmedLine("\u{000B}") == "\u{000B}")
        #expect(ApprovalDrawLineBox.trimmedLine("a\nb") == "a\nb")
    }

    @Test func aZeroWidthSpaceStaysOffTheApprovalLine() {
        let line = "Approved"
        #expect(ApprovalDraw.plan(result: "\u{200B}" + line) == nil)
        #expect(ApprovalDraw.plan(result: line + "\u{200B}") == nil)
        #expect(ApprovalDraw.plan(result: " \u{200B}" + line) == nil)
        #expect(ApprovalDraw.plan(result: "\u{000B}" + line) == nil)
        #expect(ApprovalDraw.plan(result: line + "\u{000B}") == nil)
        #expect(ApprovalDraw.plan(result: "\u{3000}" + line) == nil)
        #expect(ApprovalDraw.plan(result: line + "\u{3000}") == nil)
        #expect(ApprovalDraw.plan(result: "\u{200B}") == nil)
        #expect(ApprovalDraw.plan(result: " " + line + " ") != nil)
        #expect(ApprovalDraw.plan(result: "\t" + line + "\r") != nil)
        #expect(ApprovalDraw.plan(result: "\u{00A0}" + line + "\u{00A0}") != nil)
        #expect(ApprovalDraw.plan(result: "\n" + line) != nil)
        #expect(ApprovalDraw.plan(result: line) != nil)
        let planned = ApprovalDraw.plan(result: " \t" + line + "\r\n")
        #expect(planned != nil)
        #expect(planned?.boltCaption(at: 0) == "Approval")
        #expect(planned?.boltCaption(at: ExplainBeatSchedule.gap) == "Approved")
    }
}
