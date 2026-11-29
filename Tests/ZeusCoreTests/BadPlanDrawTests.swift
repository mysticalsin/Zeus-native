import Testing
@testable import ZeusCore

struct BadPlanDrawTests {
    @Test func aPlanThatWillNotReadShowsNo() throws {
        let plan = try #require(BadPlanDraw.from(line: BadPlanDraw.line))
        func cards(_ plan: BadPlanDraw) -> [String] {
            plan.draw.marks.compactMap { mark in
                if case .card(_, let text) = mark.shape { return text }
                return nil
            }
        }
        #expect(cards(plan) == ["Plan", "No"])
        #expect(plan.boltCaption(at: 0) == "Plan")
        #expect(plan.boltCaption(at: 100) == "No")
        #expect(plan.guideBolt(at: 0) == TalkDraw.Point(x: 320, y: 320))
        #expect(plan.guideBolt(at: ExplainBeatSchedule.gap) == TalkDraw.Point(x: 920, y: 180))
    }

    @Test func aDeclinedDriveAndOtherStopsAreNotThisCard() {
        #expect(BadPlanDraw.from(line: "") == nil)
        #expect(BadPlanDraw.from(line: "Okay, I won't touch anything.") == nil)
        #expect(BadPlanDraw.from(line: "I wasn't sure enough to click submit, so I stopped. Tell me how to go on.") == nil)
        #expect(BadPlanDraw.from(line: "I was going round in circles (clicking next), so I stopped.") == nil)
        #expect(BadPlanDraw.from(line: "I need Accessibility access to drive your Mac.") == nil)
    }
}

/// A zero-width space stays on the line trim inside `BadPlanDraw.from`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Bad plan line box")
struct BadPlanDrawLineBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(BadPlanDrawLineBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(BadPlanDrawLineBox.blankScalars.count == 5)
        #expect(BadPlanDrawLineBox.blankScalars.contains(" "))
        #expect(BadPlanDrawLineBox.blankScalars.contains("\t"))
        #expect(BadPlanDrawLineBox.blankScalars.contains("\n"))
        #expect(BadPlanDrawLineBox.blankScalars.contains("\r"))
        #expect(BadPlanDrawLineBox.blankScalars.contains("\u{00A0}"))
        #expect(!BadPlanDrawLineBox.blankScalars.contains("\u{200B}"))
        #expect(!BadPlanDrawLineBox.blankScalars.contains("\u{000B}"))
        #expect(!BadPlanDrawLineBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedLine() {
        let line = BadPlanDraw.line
        #expect(BadPlanDrawLineBox.trimmedLine("\u{200B}") == "\u{200B}")
        #expect(BadPlanDrawLineBox.trimmedLine(" \u{200B} ") == "\u{200B}")
        #expect(BadPlanDrawLineBox.trimmedLine("\t\u{200B}\n") == "\u{200B}")
        #expect(BadPlanDrawLineBox.trimmedLine("\u{200B}" + line) == "\u{200B}" + line)
        #expect(BadPlanDrawLineBox.trimmedLine(line + "\u{200B}") == line + "\u{200B}")
        #expect(BadPlanDrawLineBox.trimmedLine("pl\u{200B}an") == "pl\u{200B}an")
        #expect(BadPlanDrawLineBox.trimmedLine(" \t\n\r\u{00A0}") == "")
        #expect(BadPlanDrawLineBox.trimmedLine("") == "")
        #expect(BadPlanDrawLineBox.trimmedLine("\u{000B}" + line) == "\u{000B}" + line)
        #expect(BadPlanDrawLineBox.trimmedLine("\u{3000}" + line) == "\u{3000}" + line)
        #expect(BadPlanDrawLineBox.trimmedLine(" \t" + line + "\r\n") == line)
        #expect(BadPlanDrawLineBox.trimmedLine("\u{00A0}" + line + "\u{00A0}") == line)
        #expect(BadPlanDrawLineBox.trimmedLine(line) == line)
        #expect(BadPlanDrawLineBox.trimmedLine("\n") == "")
        #expect(BadPlanDrawLineBox.trimmedLine("\r") == "")
        #expect(BadPlanDrawLineBox.trimmedLine("\n\u{200B}\r") == "\u{200B}")
        #expect(BadPlanDrawLineBox.trimmedLine("\n\u{200B}\n") == "\u{200B}")
        #expect(BadPlanDrawLineBox.trimmedLine("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(BadPlanDrawLineBox.trimmedLine("\u{3000}") == "\u{3000}")
        #expect(BadPlanDrawLineBox.trimmedLine("\u{000B}") == "\u{000B}")
        #expect(BadPlanDrawLineBox.trimmedLine("a\nb") == "a\nb")
    }

    @Test func aZeroWidthSpaceStaysOffTheBadPlanLine() {
        let line = BadPlanDraw.line
        #expect(BadPlanDraw.from(line: "\u{200B}" + line) == nil)
        #expect(BadPlanDraw.from(line: line + "\u{200B}") == nil)
        #expect(BadPlanDraw.from(line: " \u{200B}" + line) == nil)
        #expect(BadPlanDraw.from(line: "\u{000B}" + line) == nil)
        #expect(BadPlanDraw.from(line: line + "\u{000B}") == nil)
        #expect(BadPlanDraw.from(line: "\u{3000}" + line) == nil)
        #expect(BadPlanDraw.from(line: line + "\u{3000}") == nil)
        #expect(BadPlanDraw.from(line: "\u{200B}") == nil)
        #expect(BadPlanDraw.from(line: " " + line + " ") != nil)
        #expect(BadPlanDraw.from(line: "\t" + line + "\r") != nil)
        #expect(BadPlanDraw.from(line: "\u{00A0}" + line + "\u{00A0}") != nil)
        #expect(BadPlanDraw.from(line: "\n" + line) != nil)
        #expect(BadPlanDraw.from(line: line) != nil)
        let planned = BadPlanDraw.from(line: " \t" + line + "\r\n")
        #expect(planned != nil)
        #expect(planned?.boltCaption(at: 0) == "Plan")
        #expect(planned?.boltCaption(at: ExplainBeatSchedule.gap) == "No")
    }
}
