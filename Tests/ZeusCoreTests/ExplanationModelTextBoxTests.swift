import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the text trim inside `ExplanationModelValidator.text`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
/// A tab, a vertical tab, or a carriage return is still refused: the text check also rejects a scalar below 32 other than newline.
@Suite("Explanation model text box")
struct ExplanationModelTextBoxTests {
    /// `true` when a settings caption passes `ExplanationModelValidator.text`.
    private func accepted(_ caption: String) -> Bool {
        (try? ExplanationModelValidator.validate(.settings(.init(caption: caption)))) != nil
    }

    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(ExplanationModelTextBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(ExplanationModelTextBox.blankScalars.count == 5)
        #expect(ExplanationModelTextBox.blankScalars.contains(" "))
        #expect(ExplanationModelTextBox.blankScalars.contains("\t"))
        #expect(ExplanationModelTextBox.blankScalars.contains("\n"))
        #expect(ExplanationModelTextBox.blankScalars.contains("\r"))
        #expect(ExplanationModelTextBox.blankScalars.contains("\u{00A0}"))
        #expect(!ExplanationModelTextBox.blankScalars.contains("\u{200B}"))
        #expect(!ExplanationModelTextBox.blankScalars.contains("\u{000B}"))
        #expect(!ExplanationModelTextBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedText() {
        #expect(ExplanationModelTextBox.trimmedText("\u{200B}") == "\u{200B}")
        #expect(ExplanationModelTextBox.trimmedText(" \u{200B} ") == "\u{200B}")
        #expect(ExplanationModelTextBox.trimmedText("\t\u{200B}\n") == "\u{200B}")
        #expect(ExplanationModelTextBox.trimmedText("\u{200B}hello") == "\u{200B}hello")
        #expect(ExplanationModelTextBox.trimmedText("hello\u{200B}") == "hello\u{200B}")
        #expect(ExplanationModelTextBox.trimmedText("k\u{200B}ey") == "k\u{200B}ey")
        #expect(ExplanationModelTextBox.trimmedText(" \t\n\r\u{00A0}") == "")
        #expect(ExplanationModelTextBox.trimmedText("") == "")
        #expect(ExplanationModelTextBox.trimmedText("\u{000B}hello") == "\u{000B}hello")
        #expect(ExplanationModelTextBox.trimmedText("\u{3000}hello") == "\u{3000}hello")
        #expect(ExplanationModelTextBox.trimmedText(" \thello\r\n") == "hello")
        #expect(ExplanationModelTextBox.trimmedText("\u{00A0}hello\u{00A0}") == "hello")
        #expect(ExplanationModelTextBox.trimmedText("hello") == "hello")
        #expect(ExplanationModelTextBox.trimmedText("\n") == "")
        #expect(ExplanationModelTextBox.trimmedText("\r") == "")
        #expect(ExplanationModelTextBox.trimmedText("\n\u{200B}\r") == "\u{200B}")
        #expect(ExplanationModelTextBox.trimmedText("\n\u{200B}\n") == "\u{200B}")
        #expect(ExplanationModelTextBox.trimmedText("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
    }

    @Test func aZeroWidthSpaceIsStillText() {
        #expect(accepted("\u{200B}"))
        #expect(accepted(" \u{200B} "))
        #expect(accepted("\n\u{200B}\n"))
        #expect(accepted("\u{00A0}\u{200B}\u{00A0}"))
        #expect(accepted("\u{3000}"))
        #expect(!accepted("\t\u{200B}\n"))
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
    }
}
