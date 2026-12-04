import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the sentence trim inside `BrowserAgentStepBeat`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Browser agent step sentence box")
struct BrowserAgentStepSentenceBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(BrowserAgentStepSentenceBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(BrowserAgentStepSentenceBox.blankScalars.count == 5)
        #expect(BrowserAgentStepSentenceBox.blankScalars.contains(" "))
        #expect(BrowserAgentStepSentenceBox.blankScalars.contains("\t"))
        #expect(BrowserAgentStepSentenceBox.blankScalars.contains("\n"))
        #expect(BrowserAgentStepSentenceBox.blankScalars.contains("\r"))
        #expect(BrowserAgentStepSentenceBox.blankScalars.contains("\u{00A0}"))
        #expect(!BrowserAgentStepSentenceBox.blankScalars.contains("\u{200B}"))
        #expect(!BrowserAgentStepSentenceBox.blankScalars.contains("\u{000B}"))
        #expect(!BrowserAgentStepSentenceBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedSentence() {
        #expect(BrowserAgentStepSentenceBox.trimmedSentence("\u{200B}") == "\u{200B}")
        #expect(BrowserAgentStepSentenceBox.trimmedSentence(" \u{200B} ") == "\u{200B}")
        #expect(BrowserAgentStepSentenceBox.trimmedSentence("\t\u{200B}\n") == "\u{200B}")
        #expect(BrowserAgentStepSentenceBox.trimmedSentence("\u{200B}Click") == "\u{200B}Click")
        #expect(BrowserAgentStepSentenceBox.trimmedSentence("Click\u{200B}") == "Click\u{200B}")
        #expect(BrowserAgentStepSentenceBox.trimmedSentence("Cli\u{200B}ck") == "Cli\u{200B}ck")
        #expect(BrowserAgentStepSentenceBox.trimmedSentence(" \t\n\r\u{00A0}") == "")
        #expect(BrowserAgentStepSentenceBox.trimmedSentence("") == "")
        #expect(BrowserAgentStepSentenceBox.trimmedSentence("\u{000B}Click") == "\u{000B}Click")
        #expect(BrowserAgentStepSentenceBox.trimmedSentence("\u{3000}Click") == "\u{3000}Click")
        #expect(BrowserAgentStepSentenceBox.trimmedSentence(" \tClick\r\n") == "Click")
        #expect(BrowserAgentStepSentenceBox.trimmedSentence("\u{00A0}Click\u{00A0}") == "Click")
        #expect(BrowserAgentStepSentenceBox.trimmedSentence("Click") == "Click")
        #expect(BrowserAgentStepSentenceBox.trimmedSentence("\n") == "")
        #expect(BrowserAgentStepSentenceBox.trimmedSentence("\r") == "")
        #expect(BrowserAgentStepSentenceBox.trimmedSentence("\n\u{200B}\r") == "\u{200B}")
        #expect(BrowserAgentStepSentenceBox.trimmedSentence("\n\u{200B}\n") == "\u{200B}")
        #expect(BrowserAgentStepSentenceBox.trimmedSentence("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
    }

    @Test func aZeroWidthSpaceStaysOnTheSpokenSentence() {
        let leading = BrowserAgentStepBeat.make(step: 2, maxSteps: 8, action: "\u{200B}Click")
        #expect(leading.spoken == "Step 2 of 8. \u{200B}Click.")
        #expect(leading.bolt == "\u{200B}Click")
        let trailing = BrowserAgentStepBeat.make(step: 1, maxSteps: 4, action: "Click\u{200B}")
        #expect(trailing.spoken == "Step 1 of 4. Click\u{200B}.")
        #expect(trailing.bolt == "Click\u{200B}")
        let wrapped = BrowserAgentStepBeat.make(step: 1, maxSteps: 1, action: " \u{200B}Click ")
        #expect(wrapped.spoken == "Step 1 of 1. \u{200B}Click.")
        #expect(wrapped.bolt == "\u{200B}Click")
        let vertical = BrowserAgentStepBeat.make(step: 1, maxSteps: 4, action: "\u{000B}Click")
        #expect(vertical.spoken == "Step 1 of 4. \u{000B}Click.")
        #expect(vertical.bolt == "Click")
        let ideographic = BrowserAgentStepBeat.make(step: 1, maxSteps: 4, action: "\u{3000}Click")
        #expect(ideographic.spoken == "Step 1 of 4. \u{3000}Click.")
        #expect(ideographic.bolt == "Click")
        let between = BrowserAgentStepBeat.make(step: 3, maxSteps: 8, action: "Click\u{200B}.")
        #expect(between.spoken == "Step 3 of 8. Click\u{200B}.")
        #expect(between.bolt == "Click\u{200B}.")
        let afterPeriod = BrowserAgentStepBeat.make(step: 1, maxSteps: 4, action: "Click.\u{200B}")
        #expect(afterPeriod.spoken == "Step 1 of 4. Click.\u{200B}.")
        #expect(afterPeriod.bolt == "Click.\u{200B}")
        let asked = BrowserAgentStepBeat.make(step: 1, maxSteps: 4, action: " \tClick?\r\n")
        #expect(asked.spoken == "Step 1 of 4. Click?")
        #expect(asked.bolt == "Click?")
        let shouted = BrowserAgentStepBeat.make(step: 1, maxSteps: 4, action: "\u{00A0}Click!\u{00A0}")
        #expect(shouted.spoken == "Step 1 of 4. Click!")
        #expect(shouted.bolt == "Click!")
        let plain = BrowserAgentStepBeat.make(step: 2, maxSteps: 8, action: "Clicking “Search”")
        #expect(plain.spoken == "Step 2 of 8. Clicking “Search”.")
        #expect(plain.bolt == "Clicking “Search”")
        let only = BrowserAgentStepBeat.make(step: 1, maxSteps: 4, action: "\u{200B}")
        #expect(only.spoken == "Step 1 of 4. \u{200B}.")
        #expect(only.bolt == "\u{200B}")
        let blanks = BrowserAgentStepBeat.make(step: 1, maxSteps: 8, action: " \t\n\r\u{00A0}")
        #expect(blanks.spoken == nil)
        #expect(blanks.bolt == "Here")
        let look = BrowserAgentStepBeat.make(step: 3, maxSteps: 8, action: "\u{200B}Looking at the page")
        #expect(look.spoken == "Step 3 of 8. \u{200B}Looking at the page.")
        #expect(look.bolt == "\u{200B}Looking at the page")
        #expect(BrowserAgentStepSentenceBox.blankScalars.isEmpty == false)
    }
}
