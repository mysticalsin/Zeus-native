import Foundation
import Testing
@testable import ZeusCore

struct AgentOffDrawTests {
    @Test func aBrowserAgentTurnedOffShowsOff() throws {
        let plan = try #require(AgentOffDraw.from(line: "the browser agent is off. Turn it on in Settings."))
        func cards(_ plan: AgentOffDraw) -> [String] {
            plan.draw.marks.compactMap { mark in
                if case .card(_, let text) = mark.shape { return text }
                return nil
            }
        }
        #expect(cards(plan) == ["Agent", "Off"])
        #expect(plan.boltCaption(at: 0) == "Agent")
        #expect(plan.boltCaption(at: 100) == "Off")
        #expect(plan.guideBolt(at: 0) == TalkDraw.Point(x: 320, y: 320))
        #expect(plan.guideBolt(at: ExplainBeatSchedule.gap) == TalkDraw.Point(x: 920, y: 180))
    }

    @Test func notReadyAndNoAIAreNotThisCard() {
        #expect(AgentOffDraw.from(line: "") == nil)
        #expect(AgentOffDraw.from(line: "the browser agent is off. Turn it on in Settings, Features.") == nil)
        #expect(AgentOffDraw.from(line: "Zeus isn't ready yet.") == nil)
        #expect(AgentOffDraw.from(line: "no AI is connected. Connect one in Settings, Integrations.") == nil)
        #expect(AgentOffDraw.from(line: "Okay, I left it open.") == nil)
    }
}

/// A zero-width space stays on the line trim inside `AgentOffDraw.from`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Agent off line box")
struct AgentOffDrawLineBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(AgentOffDrawLineBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(AgentOffDrawLineBox.blankScalars.count == 5)
        #expect(AgentOffDrawLineBox.blankScalars.contains(" "))
        #expect(AgentOffDrawLineBox.blankScalars.contains("\t"))
        #expect(AgentOffDrawLineBox.blankScalars.contains("\n"))
        #expect(AgentOffDrawLineBox.blankScalars.contains("\r"))
        #expect(AgentOffDrawLineBox.blankScalars.contains("\u{00A0}"))
        #expect(!AgentOffDrawLineBox.blankScalars.contains("\u{200B}"))
        #expect(!AgentOffDrawLineBox.blankScalars.contains("\u{000B}"))
        #expect(!AgentOffDrawLineBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedLine() {
        let line = AgentOffDraw.line
        #expect(AgentOffDrawLineBox.trimmedLine("\u{200B}") == "\u{200B}")
        #expect(AgentOffDrawLineBox.trimmedLine(" \u{200B} ") == "\u{200B}")
        #expect(AgentOffDrawLineBox.trimmedLine("\t\u{200B}\n") == "\u{200B}")
        #expect(AgentOffDrawLineBox.trimmedLine("\u{200B}" + line) == "\u{200B}" + line)
        #expect(AgentOffDrawLineBox.trimmedLine(line + "\u{200B}") == line + "\u{200B}")
        #expect(AgentOffDrawLineBox.trimmedLine("the browser agent is off.\u{200B} Turn it on in Settings.") == "the browser agent is off.\u{200B} Turn it on in Settings.")
        #expect(AgentOffDrawLineBox.trimmedLine(" \t\n\r\u{00A0}") == "")
        #expect(AgentOffDrawLineBox.trimmedLine("") == "")
        #expect(AgentOffDrawLineBox.trimmedLine("\u{000B}" + line) == "\u{000B}" + line)
        #expect(AgentOffDrawLineBox.trimmedLine("\u{3000}" + line) == "\u{3000}" + line)
        #expect(AgentOffDrawLineBox.trimmedLine(" \t" + line + "\r\n") == line)
        #expect(AgentOffDrawLineBox.trimmedLine("\u{00A0}" + line + "\u{00A0}") == line)
        #expect(AgentOffDrawLineBox.trimmedLine(line) == line)
        #expect(AgentOffDrawLineBox.trimmedLine("\n") == "")
        #expect(AgentOffDrawLineBox.trimmedLine("\r") == "")
        #expect(AgentOffDrawLineBox.trimmedLine("\n\u{200B}\r") == "\u{200B}")
        #expect(AgentOffDrawLineBox.trimmedLine("\n\u{200B}\n") == "\u{200B}")
        #expect(AgentOffDrawLineBox.trimmedLine("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(AgentOffDrawLineBox.trimmedLine("\u{3000}") == "\u{3000}")
        #expect(AgentOffDrawLineBox.trimmedLine("\u{000B}") == "\u{000B}")
        #expect(AgentOffDrawLineBox.trimmedLine("a\nb") == "a\nb")
    }

    @Test func aZeroWidthSpaceStaysOffTheAgentOffLine() {
        let line = AgentOffDraw.line
        #expect(AgentOffDraw.from(line: "\u{200B}" + line) == nil)
        #expect(AgentOffDraw.from(line: line + "\u{200B}") == nil)
        #expect(AgentOffDraw.from(line: " \u{200B}" + line) == nil)
        #expect(AgentOffDraw.from(line: "\u{000B}" + line) == nil)
        #expect(AgentOffDraw.from(line: line + "\u{000B}") == nil)
        #expect(AgentOffDraw.from(line: "\u{3000}" + line) == nil)
        #expect(AgentOffDraw.from(line: line + "\u{3000}") == nil)
        #expect(AgentOffDraw.from(line: "\u{200B}") == nil)
        #expect(AgentOffDraw.from(line: " " + line + " ") != nil)
        #expect(AgentOffDraw.from(line: "\t" + line + "\r") != nil)
        #expect(AgentOffDraw.from(line: "\u{00A0}" + line + "\u{00A0}") != nil)
        #expect(AgentOffDraw.from(line: "\n" + line) != nil)
        #expect(AgentOffDraw.from(line: line) != nil)
        let planned = AgentOffDraw.from(line: " \t" + line + "\r\n")
        #expect(planned != nil)
        #expect(planned?.boltCaption(at: 0) == "Agent")
        #expect(planned?.boltCaption(at: ExplainBeatSchedule.gap) == "Off")
    }
}
