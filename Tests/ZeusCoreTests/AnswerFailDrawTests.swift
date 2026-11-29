import Foundation
import Testing
@testable import ZeusCore

struct AnswerFailDrawTests {
    @Test func eachSpokenFailureNamesItsReason() throws {
        let quota = try #require(AnswerFailDraw.from(message: "Every AI is out of quota; instant commands still work."))
        let signedOut = try #require(AnswerFailDraw.from(message: "That AI isn't signed in; check Settings."))
        let late = try #require(AnswerFailDraw.from(message: "No AI answered in time; try again."))
        let offline = try #require(AnswerFailDraw.from(message: "I couldn't reach Claude; check your connection."))
        let failed = try #require(AnswerFailDraw.from(message: "The AI failed; try again."))
        func cards(_ plan: AnswerFailDraw) -> [String] {
            plan.draw.marks.compactMap { mark in
                if case .card(_, let text) = mark.shape { return text }
                return nil
            }
        }
        #expect(cards(quota) == ["AI", "Quota"])
        #expect(cards(signedOut) == ["AI", "Sign in"])
        #expect(cards(late) == ["AI", "No answer"])
        #expect(cards(offline) == ["AI", "Offline"])
        #expect(cards(failed) == ["AI", "Failed"])
        #expect(quota.boltCaption(at: 0) == "AI")
        #expect(quota.boltCaption(at: 100) == "Quota")
        #expect(quota.guideBolt(at: 0) == TalkDraw.Point(x: 320, y: 320))
        #expect(quota.guideBolt(at: ExplainBeatSchedule.gap) == TalkDraw.Point(x: 920, y: 180))
    }

    @Test func otherSentencesAreNotAnAnswerFailure() {
        #expect(AnswerFailDraw.from(message: "") == nil)
        #expect(AnswerFailDraw.from(message: "I can't see your screen yet.") == nil)
        #expect(AnswerFailDraw.from(message: "I can't hear you yet.") == nil)
        #expect(AnswerFailDraw.from(message: "The AI failed") == nil)
    }
}

/// A zero-width space stays on the line trim inside `AnswerFailDraw.from`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Answer fail line box")
struct AnswerFailDrawLineBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(AnswerFailDrawLineBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(AnswerFailDrawLineBox.blankScalars.count == 5)
        #expect(AnswerFailDrawLineBox.blankScalars.contains(" "))
        #expect(AnswerFailDrawLineBox.blankScalars.contains("\t"))
        #expect(AnswerFailDrawLineBox.blankScalars.contains("\n"))
        #expect(AnswerFailDrawLineBox.blankScalars.contains("\r"))
        #expect(AnswerFailDrawLineBox.blankScalars.contains("\u{00A0}"))
        #expect(!AnswerFailDrawLineBox.blankScalars.contains("\u{200B}"))
        #expect(!AnswerFailDrawLineBox.blankScalars.contains("\u{000B}"))
        #expect(!AnswerFailDrawLineBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedLine() {
        let line = "Every AI is out of quota; instant commands still work."
        #expect(AnswerFailDrawLineBox.trimmedLine("\u{200B}") == "\u{200B}")
        #expect(AnswerFailDrawLineBox.trimmedLine(" \u{200B} ") == "\u{200B}")
        #expect(AnswerFailDrawLineBox.trimmedLine("\t\u{200B}\n") == "\u{200B}")
        #expect(AnswerFailDrawLineBox.trimmedLine("\u{200B}" + line) == "\u{200B}" + line)
        #expect(AnswerFailDrawLineBox.trimmedLine(line + "\u{200B}") == line + "\u{200B}")
        #expect(AnswerFailDrawLineBox.trimmedLine("Every AI is out of quota;\u{200B} instant commands still work.") == "Every AI is out of quota;\u{200B} instant commands still work.")
        #expect(AnswerFailDrawLineBox.trimmedLine(" \t\n\r\u{00A0}") == "")
        #expect(AnswerFailDrawLineBox.trimmedLine("") == "")
        #expect(AnswerFailDrawLineBox.trimmedLine("\u{000B}" + line) == "\u{000B}" + line)
        #expect(AnswerFailDrawLineBox.trimmedLine("\u{3000}" + line) == "\u{3000}" + line)
        #expect(AnswerFailDrawLineBox.trimmedLine(" \t" + line + "\r\n") == line)
        #expect(AnswerFailDrawLineBox.trimmedLine("\u{00A0}" + line + "\u{00A0}") == line)
        #expect(AnswerFailDrawLineBox.trimmedLine(line) == line)
        #expect(AnswerFailDrawLineBox.trimmedLine("\n") == "")
        #expect(AnswerFailDrawLineBox.trimmedLine("\r") == "")
        #expect(AnswerFailDrawLineBox.trimmedLine("\n\u{200B}\r") == "\u{200B}")
        #expect(AnswerFailDrawLineBox.trimmedLine("\n\u{200B}\n") == "\u{200B}")
        #expect(AnswerFailDrawLineBox.trimmedLine("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(AnswerFailDrawLineBox.trimmedLine("\u{3000}") == "\u{3000}")
        #expect(AnswerFailDrawLineBox.trimmedLine("\u{000B}") == "\u{000B}")
        #expect(AnswerFailDrawLineBox.trimmedLine("a\nb") == "a\nb")
    }

    @Test func aZeroWidthSpaceStaysOffTheAnswerFailLine() {
        let line = "Every AI is out of quota; instant commands still work."
        #expect(AnswerFailDraw.from(message: "\u{200B}" + line) == nil)
        #expect(AnswerFailDraw.from(message: line + "\u{200B}") == nil)
        #expect(AnswerFailDraw.from(message: " \u{200B}" + line) == nil)
        #expect(AnswerFailDraw.from(message: "\u{000B}" + line) == nil)
        #expect(AnswerFailDraw.from(message: line + "\u{000B}") == nil)
        #expect(AnswerFailDraw.from(message: "\u{3000}" + line) == nil)
        #expect(AnswerFailDraw.from(message: line + "\u{3000}") == nil)
        #expect(AnswerFailDraw.from(message: "\u{200B}") == nil)
        #expect(AnswerFailDraw.from(message: " " + line + " ") != nil)
        #expect(AnswerFailDraw.from(message: "\t" + line + "\r") != nil)
        #expect(AnswerFailDraw.from(message: "\u{00A0}" + line + "\u{00A0}") != nil)
        #expect(AnswerFailDraw.from(message: "\n" + line) != nil)
        #expect(AnswerFailDraw.from(message: line) != nil)
        let planned = AnswerFailDraw.from(message: " \t" + line + "\r\n")
        #expect(planned != nil)
        #expect(planned?.boltCaption(at: 0) == "AI")
        #expect(planned?.boltCaption(at: ExplainBeatSchedule.gap) == "Quota")
    }
}
