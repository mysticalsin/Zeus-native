import Foundation
import Testing
@testable import ZeusCore

struct AskLeftDrawTests {
    @Test func aStartZeusCouldNotAskAboutShowsLeft() throws {
        let plan = try #require(AskLeftDraw.from(line: "I can't ask you about that yet, so I left."))
        func cards(_ plan: AskLeftDraw) -> [String] {
            plan.draw.marks.compactMap { mark in
                if case .card(_, let text) = mark.shape { return text }
                return nil
            }
        }
        #expect(cards(plan) == ["Ask", "Left"])
        #expect(plan.boltCaption(at: 0) == "Ask")
        #expect(plan.boltCaption(at: 100) == "Left")
        #expect(plan.guideBolt(at: 0) == TalkDraw.Point(x: 320, y: 320))
        #expect(plan.guideBolt(at: ExplainBeatSchedule.gap) == TalkDraw.Point(x: 920, y: 180))
    }

    @Test func aDeclinedStartAndASilentMenuAreNotThisAsk() {
        #expect(AskLeftDraw.from(line: "") == nil)
        #expect(AskLeftDraw.from(line: "I can't ask you about that yet, so I left it.") == nil)
        #expect(AskLeftDraw.from(line: "I can't ask you about that command yet, so I.") == nil)
        #expect(AskLeftDraw.from(line: "Okay, I won't start it.") == nil)
        #expect(AskLeftDraw.from(line: "Okay, I won't run it.") == nil)
        #expect(AskLeftDraw.from(line: "Beamer's menu didn't respond to \u{201C}Pause\u{201D}.") == nil)
        #expect(AskLeftDraw.from(line: "Spotify is showing tides, but I couldn't press play.") == nil)
    }
}

/// A zero-width space stays on the line trim inside `AskLeftDraw.from`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Ask left line box")
struct AskLeftDrawLineBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(AskLeftDrawLineBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(AskLeftDrawLineBox.blankScalars.count == 5)
        #expect(AskLeftDrawLineBox.blankScalars.contains(" "))
        #expect(AskLeftDrawLineBox.blankScalars.contains("\t"))
        #expect(AskLeftDrawLineBox.blankScalars.contains("\n"))
        #expect(AskLeftDrawLineBox.blankScalars.contains("\r"))
        #expect(AskLeftDrawLineBox.blankScalars.contains("\u{00A0}"))
        #expect(!AskLeftDrawLineBox.blankScalars.contains("\u{200B}"))
        #expect(!AskLeftDrawLineBox.blankScalars.contains("\u{000B}"))
        #expect(!AskLeftDrawLineBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedLine() {
        let line = "I can't ask you about that yet, so I left."
        #expect(AskLeftDrawLineBox.trimmedLine("\u{200B}") == "\u{200B}")
        #expect(AskLeftDrawLineBox.trimmedLine(" \u{200B} ") == "\u{200B}")
        #expect(AskLeftDrawLineBox.trimmedLine("\t\u{200B}\n") == "\u{200B}")
        #expect(AskLeftDrawLineBox.trimmedLine("\u{200B}" + line) == "\u{200B}" + line)
        #expect(AskLeftDrawLineBox.trimmedLine(line + "\u{200B}") == line + "\u{200B}")
        #expect(AskLeftDrawLineBox.trimmedLine("le\u{200B}ft") == "le\u{200B}ft")
        #expect(AskLeftDrawLineBox.trimmedLine(" \t\n\r\u{00A0}") == "")
        #expect(AskLeftDrawLineBox.trimmedLine("") == "")
        #expect(AskLeftDrawLineBox.trimmedLine("\u{000B}" + line) == "\u{000B}" + line)
        #expect(AskLeftDrawLineBox.trimmedLine("\u{3000}" + line) == "\u{3000}" + line)
        #expect(AskLeftDrawLineBox.trimmedLine(" \t" + line + "\r\n") == line)
        #expect(AskLeftDrawLineBox.trimmedLine("\u{00A0}" + line + "\u{00A0}") == line)
        #expect(AskLeftDrawLineBox.trimmedLine(line) == line)
        #expect(AskLeftDrawLineBox.trimmedLine("\n") == "")
        #expect(AskLeftDrawLineBox.trimmedLine("\r") == "")
        #expect(AskLeftDrawLineBox.trimmedLine("\n\u{200B}\r") == "\u{200B}")
        #expect(AskLeftDrawLineBox.trimmedLine("\n\u{200B}\n") == "\u{200B}")
        #expect(AskLeftDrawLineBox.trimmedLine("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(AskLeftDrawLineBox.trimmedLine("\u{3000}") == "\u{3000}")
        #expect(AskLeftDrawLineBox.trimmedLine("\u{000B}") == "\u{000B}")
        #expect(AskLeftDrawLineBox.trimmedLine("a\nb") == "a\nb")
    }

    @Test func aZeroWidthSpaceStaysOffTheAskLeftLine() {
        let line = "I can't ask you about that yet, so I left."
        #expect(AskLeftDraw.from(line: "\u{200B}" + line) == nil)
        #expect(AskLeftDraw.from(line: line + "\u{200B}") == nil)
        #expect(AskLeftDraw.from(line: " \u{200B}" + line) == nil)
        #expect(AskLeftDraw.from(line: "\u{000B}" + line) == nil)
        #expect(AskLeftDraw.from(line: line + "\u{000B}") == nil)
        #expect(AskLeftDraw.from(line: "\u{3000}" + line) == nil)
        #expect(AskLeftDraw.from(line: line + "\u{3000}") == nil)
        #expect(AskLeftDraw.from(line: "\u{200B}") == nil)
        #expect(AskLeftDraw.from(line: " " + line + " ") != nil)
        #expect(AskLeftDraw.from(line: "\t" + line + "\r") != nil)
        #expect(AskLeftDraw.from(line: "\u{00A0}" + line + "\u{00A0}") != nil)
        #expect(AskLeftDraw.from(line: "\n" + line) != nil)
        #expect(AskLeftDraw.from(line: line) != nil)
        let planned = AskLeftDraw.from(line: " \t" + line + "\r\n")
        #expect(planned != nil)
        #expect(planned?.boltCaption(at: 0) == "Ask")
        #expect(planned?.boltCaption(at: ExplainBeatSchedule.gap) == "Left")
    }
}
