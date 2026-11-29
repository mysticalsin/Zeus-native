import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the step-kind trim inside `BrowserAgentStepBeat`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Browser agent step kind box")
struct BrowserAgentStepKindBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(BrowserAgentStepKindBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(BrowserAgentStepKindBox.blankScalars.count == 5)
        #expect(BrowserAgentStepKindBox.blankScalars.contains(" "))
        #expect(BrowserAgentStepKindBox.blankScalars.contains("\t"))
        #expect(BrowserAgentStepKindBox.blankScalars.contains("\n"))
        #expect(BrowserAgentStepKindBox.blankScalars.contains("\r"))
        #expect(BrowserAgentStepKindBox.blankScalars.contains("\u{00A0}"))
        #expect(!BrowserAgentStepKindBox.blankScalars.contains("\u{200B}"))
        #expect(!BrowserAgentStepKindBox.blankScalars.contains("\u{000B}"))
        #expect(!BrowserAgentStepKindBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedAction() {
        #expect(BrowserAgentStepKindBox.trimmedAction("\u{200B}") == "\u{200B}")
        #expect(BrowserAgentStepKindBox.trimmedAction(" \u{200B} ") == "\u{200B}")
        #expect(BrowserAgentStepKindBox.trimmedAction("\t\u{200B}\n") == "\u{200B}")
        #expect(BrowserAgentStepKindBox.trimmedAction("\u{200B}Looking at the page") == "\u{200B}Looking at the page")
        #expect(BrowserAgentStepKindBox.trimmedAction("Looking at the page\u{200B}") == "Looking at the page\u{200B}")
        #expect(BrowserAgentStepKindBox.trimmedAction("Look\u{200B}ing") == "Look\u{200B}ing")
        #expect(BrowserAgentStepKindBox.trimmedAction(" \t\n\r\u{00A0}") == "")
        #expect(BrowserAgentStepKindBox.trimmedAction("") == "")
        #expect(BrowserAgentStepKindBox.trimmedAction("\u{000B}Click") == "\u{000B}Click")
        #expect(BrowserAgentStepKindBox.trimmedAction("\u{3000}Click") == "\u{3000}Click")
        #expect(BrowserAgentStepKindBox.trimmedAction(" \tClick\r\n") == "Click")
        #expect(BrowserAgentStepKindBox.trimmedAction("\u{00A0}Click\u{00A0}") == "Click")
        #expect(BrowserAgentStepKindBox.trimmedAction("Click") == "Click")
        #expect(BrowserAgentStepKindBox.trimmedAction("\n") == "")
        #expect(BrowserAgentStepKindBox.trimmedAction("\r") == "")
        #expect(BrowserAgentStepKindBox.trimmedAction("\n\u{200B}\r") == "\u{200B}")
        #expect(BrowserAgentStepKindBox.trimmedAction("\n\u{200B}\n") == "\u{200B}")
        #expect(BrowserAgentStepKindBox.trimmedAction("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
    }

    @Test func aZeroWidthSpaceStaysOnTheStepKind() {
        #expect(BrowserAgentStepBeat.kind(of: "\u{200B}") == .step)
        #expect(BrowserAgentStepBeat.kind(of: " \u{200B} ") == .step)
        #expect(BrowserAgentStepBeat.kind(of: "\t\u{200B}\n") == .step)
        #expect(BrowserAgentStepBeat.kind(of: "\u{200B}Looking at the page") == .step)
        #expect(BrowserAgentStepBeat.kind(of: "Looking at the page\u{200B}") == .step)
        #expect(BrowserAgentStepBeat.kind(of: "\u{000B}Looking at the page") == .step)
        #expect(BrowserAgentStepBeat.kind(of: "\u{3000}Looking at the page") == .step)
        #expect(BrowserAgentStepBeat.kind(of: "\u{200B}Waiting for your OK") == .step)
        #expect(BrowserAgentStepBeat.kind(of: "\n\u{200B}\r") == .step)
        #expect(BrowserAgentStepBeat.kind(of: "Looking at the page") == .look)
        #expect(BrowserAgentStepBeat.kind(of: " \tLooking at the page\r\n") == .look)
        #expect(BrowserAgentStepBeat.kind(of: "\u{00A0}Looking at the page\u{00A0}") == .look)
        #expect(BrowserAgentStepBeat.kind(of: "Waiting for your OK: Clicking Buy") == .waiting)
        #expect(BrowserAgentStepBeat.kind(of: " \tWaiting for your OK\r\n") == .waiting)
        #expect(BrowserAgentStepBeat.kind(of: "Click") == .step)
        #expect(BrowserAgentStepBeat.kind(of: "   ") == .look)
        #expect(BrowserAgentStepBeat.kind(of: "\n") == .look)
        #expect(BrowserAgentStepBeat.kind(of: "\r") == .look)
        #expect(BrowserAgentStepBeat.kind(of: "\u{00A0}") == .look)
        #expect(BrowserAgentStepBeat.kind(of: " \t\n\r\u{00A0}") == .look)
        #expect(BrowserAgentStepBeat.kind(of: "") == .look)
        #expect(BrowserAgentStepBeat.kind(of: "\t") == .look)
        #expect(BrowserAgentStepKindBox.blankScalars.isEmpty == false)
    }
}
