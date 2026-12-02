import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the assembled spark line inside `BrowserAgentStepBeat.boltLine`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
/// `split(whereSeparator: \.isWhitespace)` removes U+000B and U+3000 before this trim.
/// The fallback trim inside `boltLine` still uses `CharacterSet.whitespacesAndNewlines`.
/// `kind`, the look trim, and `sentence` still use `CharacterSet.whitespacesAndNewlines`.
@Suite("Browser agent step bolt line box")
struct BrowserAgentStepBoltLineBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(BrowserAgentStepBoltLineBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(BrowserAgentStepBoltLineBox.blankScalars.count == 5)
        #expect(BrowserAgentStepBoltLineBox.blankScalars.contains(" "))
        #expect(BrowserAgentStepBoltLineBox.blankScalars.contains("\t"))
        #expect(BrowserAgentStepBoltLineBox.blankScalars.contains("\n"))
        #expect(BrowserAgentStepBoltLineBox.blankScalars.contains("\r"))
        #expect(BrowserAgentStepBoltLineBox.blankScalars.contains("\u{00A0}"))
        #expect(!BrowserAgentStepBoltLineBox.blankScalars.contains("\u{200B}"))
        #expect(!BrowserAgentStepBoltLineBox.blankScalars.contains("\u{000B}"))
        #expect(!BrowserAgentStepBoltLineBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedLine() {
        #expect(BrowserAgentStepBoltLineBox.trimmedLine("\u{200B}") == "\u{200B}")
        #expect(BrowserAgentStepBoltLineBox.trimmedLine(" \u{200B} ") == "\u{200B}")
        #expect(BrowserAgentStepBoltLineBox.trimmedLine("\t\u{200B}\n") == "\u{200B}")
        #expect(BrowserAgentStepBoltLineBox.trimmedLine("\u{200B}Click") == "\u{200B}Click")
        #expect(BrowserAgentStepBoltLineBox.trimmedLine("Click\u{200B}") == "Click\u{200B}")
        #expect(BrowserAgentStepBoltLineBox.trimmedLine("Cli\u{200B}ck") == "Cli\u{200B}ck")
        #expect(BrowserAgentStepBoltLineBox.trimmedLine(" \t\n\r\u{00A0}") == "")
        #expect(BrowserAgentStepBoltLineBox.trimmedLine("") == "")
        #expect(BrowserAgentStepBoltLineBox.trimmedLine("\u{000B}Click") == "\u{000B}Click")
        #expect(BrowserAgentStepBoltLineBox.trimmedLine("\u{3000}Click") == "\u{3000}Click")
        #expect(BrowserAgentStepBoltLineBox.trimmedLine(" \tClick\r\n") == "Click")
        #expect(BrowserAgentStepBoltLineBox.trimmedLine("\u{00A0}Click\u{00A0}") == "Click")
        #expect(BrowserAgentStepBoltLineBox.trimmedLine("Click") == "Click")
        #expect(BrowserAgentStepBoltLineBox.trimmedLine("\n") == "")
        #expect(BrowserAgentStepBoltLineBox.trimmedLine("\r") == "")
        #expect(BrowserAgentStepBoltLineBox.trimmedLine("\n\u{200B}\r") == "\u{200B}")
        #expect(BrowserAgentStepBoltLineBox.trimmedLine("\n\u{200B}\n") == "\u{200B}")
        #expect(BrowserAgentStepBoltLineBox.trimmedLine("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
    }

    @Test func aZeroWidthSpaceStaysOnTheAssembledSparkLine() {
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
        let fitting = "\u{200B}" + String(repeating: "C", count: 39)
        let fitted = BrowserAgentStepBeat.make(step: 1, maxSteps: 4, action: fitting)
        #expect(fitted.spoken == "Step 1 of 4. \u{200B}CCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCC.")
        #expect(fitted.bolt == fitting)
        let over = "\u{200B}" + String(repeating: "A", count: 41)
        let overflow = BrowserAgentStepBeat.make(step: 1, maxSteps: 4, action: over)
        #expect(overflow.spoken == "Step 1 of 4. \u{200B}AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA.")
        #expect(overflow.bolt == "\u{200B}AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA")
        #expect(overflow.bolt.contains("\u{200B}"))
        #expect(BrowserAgentStepBoltLineBox.blankScalars.isEmpty == false)
    }
}
