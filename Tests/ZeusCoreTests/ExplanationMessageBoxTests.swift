import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the message trim inside `ExplanationHistory.appendMessage`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Explanation message box")
struct ExplanationMessageBoxTests {
    private let date = Date(timeIntervalSince1970: 1_800_000_000)

    private func fresh() throws -> ExplanationHistory {
        try .init(scene: .init(sessionID: UUID(), sceneID: UUID(), revision: 0), title: "A useful explanation", at: date)
    }

    /// The stored message is the original text. `nil` means `appendMessage` refused it.
    private func stored(_ text: String) -> String? {
        guard var history = try? fresh() else { return nil }
        do {
            try history.appendMessage(role: .user, text: text, at: date)
        } catch {
            return nil
        }
        return history.messages.last?.text
    }

    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(ExplanationMessageBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(ExplanationMessageBox.blankScalars.count == 5)
        #expect(ExplanationMessageBox.blankScalars.contains(" "))
        #expect(ExplanationMessageBox.blankScalars.contains("\t"))
        #expect(ExplanationMessageBox.blankScalars.contains("\n"))
        #expect(ExplanationMessageBox.blankScalars.contains("\r"))
        #expect(ExplanationMessageBox.blankScalars.contains("\u{00A0}"))
        #expect(!ExplanationMessageBox.blankScalars.contains("\u{200B}"))
        #expect(!ExplanationMessageBox.blankScalars.contains("\u{000B}"))
        #expect(!ExplanationMessageBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedText() {
        #expect(ExplanationMessageBox.trimmedText("\u{200B}") == "\u{200B}")
        #expect(ExplanationMessageBox.trimmedText(" \u{200B} ") == "\u{200B}")
        #expect(ExplanationMessageBox.trimmedText("\t\u{200B}\n") == "\u{200B}")
        #expect(ExplanationMessageBox.trimmedText("\u{200B}hello") == "\u{200B}hello")
        #expect(ExplanationMessageBox.trimmedText("hello\u{200B}") == "hello\u{200B}")
        #expect(ExplanationMessageBox.trimmedText("k\u{200B}ey") == "k\u{200B}ey")
        #expect(ExplanationMessageBox.trimmedText(" \t\n\r\u{00A0}") == "")
        #expect(ExplanationMessageBox.trimmedText("") == "")
        #expect(ExplanationMessageBox.trimmedText("\u{000B}hello") == "\u{000B}hello")
        #expect(ExplanationMessageBox.trimmedText("\u{3000}hello") == "\u{3000}hello")
        #expect(ExplanationMessageBox.trimmedText(" \thello\r\n") == "hello")
        #expect(ExplanationMessageBox.trimmedText("\u{00A0}hello\u{00A0}") == "hello")
        #expect(ExplanationMessageBox.trimmedText("hello") == "hello")
        #expect(ExplanationMessageBox.trimmedText("\n") == "")
        #expect(ExplanationMessageBox.trimmedText("\r") == "")
        #expect(ExplanationMessageBox.trimmedText("\n\u{200B}\r") == "\u{200B}")
    }

    @Test func aZeroWidthSpaceIsStillAMessage() {
        #expect(stored("\u{200B}") == "\u{200B}")
        #expect(stored(" \u{200B} ") == " \u{200B} ")
        #expect(stored("\t\u{200B}\n") == "\t\u{200B}\n")
        #expect(stored("\u{3000}") == "\u{3000}")
        #expect(stored("\u{000B}") == "\u{000B}")
        #expect(stored("\n\u{200B}\r") == "\n\u{200B}\r")
        #expect(stored("\u{200B}hello") == "\u{200B}hello")
        #expect(stored("hello\u{200B}") == "hello\u{200B}")
        #expect(stored("k\u{200B}ey") == "k\u{200B}ey")
        #expect(stored("\u{3000}hello") == "\u{3000}hello")
        #expect(stored("\u{000B}hello") == "\u{000B}hello")
        #expect(stored(" \thello\r\n") == " \thello\r\n")
        #expect(stored("\u{00A0}hello\u{00A0}") == "\u{00A0}hello\u{00A0}")
        #expect(stored("hello") == "hello")
        #expect(stored("\n") == nil)
        #expect(stored("\r") == nil)
        #expect(stored("\u{00A0}") == nil)
        #expect(stored(" \t\n\r\u{00A0}") == nil)
        #expect(stored("") == nil)
        #expect(stored("   ") == nil)
    }
}
