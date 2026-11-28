import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the text trim inside `ExplanationSceneReducer.text`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
/// A vertical tab or a carriage return is still refused: the text check also rejects a scalar below 32 other than newline and tab.
@Suite("Explanation scene text box")
struct ExplanationSceneTextBoxTests {
    /// `true` when a label passes `ExplanationSceneReducer.text`.
    private func accepted(_ text: String) -> Bool {
        (try? ExplanationSceneReducer.validate(.label(id: "label", text: text))) != nil
    }

    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(ExplanationSceneTextBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(ExplanationSceneTextBox.blankScalars.count == 5)
        #expect(ExplanationSceneTextBox.blankScalars.contains(" "))
        #expect(ExplanationSceneTextBox.blankScalars.contains("\t"))
        #expect(ExplanationSceneTextBox.blankScalars.contains("\n"))
        #expect(ExplanationSceneTextBox.blankScalars.contains("\r"))
        #expect(ExplanationSceneTextBox.blankScalars.contains("\u{00A0}"))
        #expect(!ExplanationSceneTextBox.blankScalars.contains("\u{200B}"))
        #expect(!ExplanationSceneTextBox.blankScalars.contains("\u{000B}"))
        #expect(!ExplanationSceneTextBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedText() {
        #expect(ExplanationSceneTextBox.trimmedText("\u{200B}") == "\u{200B}")
        #expect(ExplanationSceneTextBox.trimmedText(" \u{200B} ") == "\u{200B}")
        #expect(ExplanationSceneTextBox.trimmedText("\t\u{200B}\n") == "\u{200B}")
        #expect(ExplanationSceneTextBox.trimmedText("\u{200B}hello") == "\u{200B}hello")
        #expect(ExplanationSceneTextBox.trimmedText("hello\u{200B}") == "hello\u{200B}")
        #expect(ExplanationSceneTextBox.trimmedText("k\u{200B}ey") == "k\u{200B}ey")
        #expect(ExplanationSceneTextBox.trimmedText(" \t\n\r\u{00A0}") == "")
        #expect(ExplanationSceneTextBox.trimmedText("") == "")
        #expect(ExplanationSceneTextBox.trimmedText("\u{000B}hello") == "\u{000B}hello")
        #expect(ExplanationSceneTextBox.trimmedText("\u{3000}hello") == "\u{3000}hello")
        #expect(ExplanationSceneTextBox.trimmedText(" \thello\r\n") == "hello")
        #expect(ExplanationSceneTextBox.trimmedText("\u{00A0}hello\u{00A0}") == "hello")
        #expect(ExplanationSceneTextBox.trimmedText("hello") == "hello")
        #expect(ExplanationSceneTextBox.trimmedText("\n") == "")
        #expect(ExplanationSceneTextBox.trimmedText("\r") == "")
        #expect(ExplanationSceneTextBox.trimmedText("\n\u{200B}\r") == "\u{200B}")
        #expect(ExplanationSceneTextBox.trimmedText("\n\u{200B}\n") == "\u{200B}")
        #expect(ExplanationSceneTextBox.trimmedText("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
    }

    @Test func aZeroWidthSpaceIsStillText() {
        #expect(accepted("\u{200B}"))
        #expect(accepted(" \u{200B} "))
        #expect(accepted("\n\u{200B}\n"))
        #expect(accepted("\u{00A0}\u{200B}\u{00A0}"))
        #expect(accepted("\u{3000}"))
        #expect(accepted("\t\u{200B}\n"))
        #expect(!accepted("\u{000B}"))
        #expect(!accepted("\n\u{200B}\r"))
        #expect(accepted("\u{200B}hello"))
        #expect(accepted("hello\u{200B}"))
        #expect(accepted("k\u{200B}ey"))
        #expect(accepted("\u{3000}hello"))
        #expect(!accepted("\u{000B}hello"))
        #expect(!accepted(" \thello\r\n"))
        #expect(accepted("\u{00A0}hello\u{00A0}"))
        #expect(accepted("hello"))
        #expect(!accepted("\n"))
        #expect(!accepted("\r"))
        #expect(!accepted("\u{00A0}"))
        #expect(!accepted(" \t\n\r\u{00A0}"))
        #expect(!accepted(""))
        #expect(!accepted("   "))
        #expect(!accepted("\t"))
        #expect(accepted("\thello\t"))
    }
}
