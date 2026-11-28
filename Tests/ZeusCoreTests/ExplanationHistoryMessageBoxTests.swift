import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the message trim inside `ExplanationHistory.validateStructure`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Explanation history message box")
struct ExplanationHistoryMessageBoxTests {
    private let date = Date(timeIntervalSince1970: 1_800_000_000)

    /// The stored message is the original text. `nil` means `decoded` refused it.
    private func reloaded(_ text: String) -> String? {
        guard let history = try? ExplanationHistory(
            scene: .init(sessionID: UUID(), sceneID: UUID(), revision: 0),
            title: "Lesson",
            at: date
        ) else { return nil }
        var stored = history
        guard (try? stored.appendMessage(role: .user, text: "ZWMSG", at: date)) != nil,
              let data = try? stored.encoded(),
              var json = String(data: data, encoding: .utf8),
              let encoded = jsonScalar(text) else { return nil }
        json = json.replacingOccurrences(of: "\"ZWMSG\"", with: encoded)
        guard let rewritten = json.data(using: .utf8),
              let opened = try? ExplanationHistory.decoded(rewritten) else { return nil }
        return opened.messages.first?.text
    }

    private func jsonScalar(_ text: String) -> String? {
        guard let data = try? JSONSerialization.data(withJSONObject: [text]),
              let wrapped = String(data: data, encoding: .utf8),
              wrapped.hasPrefix("["), wrapped.hasSuffix("]") else { return nil }
        return String(wrapped.dropFirst().dropLast())
    }

    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(ExplanationHistoryMessageBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(ExplanationHistoryMessageBox.blankScalars.count == 5)
        #expect(ExplanationHistoryMessageBox.blankScalars.contains(" "))
        #expect(ExplanationHistoryMessageBox.blankScalars.contains("\t"))
        #expect(ExplanationHistoryMessageBox.blankScalars.contains("\n"))
        #expect(ExplanationHistoryMessageBox.blankScalars.contains("\r"))
        #expect(ExplanationHistoryMessageBox.blankScalars.contains("\u{00A0}"))
        #expect(!ExplanationHistoryMessageBox.blankScalars.contains("\u{200B}"))
        #expect(!ExplanationHistoryMessageBox.blankScalars.contains("\u{000B}"))
        #expect(!ExplanationHistoryMessageBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedMessage() {
        #expect(ExplanationHistoryMessageBox.trimmedMessage("\u{200B}") == "\u{200B}")
        #expect(ExplanationHistoryMessageBox.trimmedMessage(" \u{200B} ") == "\u{200B}")
        #expect(ExplanationHistoryMessageBox.trimmedMessage("\t\u{200B}\n") == "\u{200B}")
        #expect(ExplanationHistoryMessageBox.trimmedMessage("\u{200B}Lesson") == "\u{200B}Lesson")
        #expect(ExplanationHistoryMessageBox.trimmedMessage("Lesson\u{200B}") == "Lesson\u{200B}")
        #expect(ExplanationHistoryMessageBox.trimmedMessage("Le\u{200B}sson") == "Le\u{200B}sson")
        #expect(ExplanationHistoryMessageBox.trimmedMessage(" \t\n\r\u{00A0}") == "")
        #expect(ExplanationHistoryMessageBox.trimmedMessage("") == "")
        #expect(ExplanationHistoryMessageBox.trimmedMessage("\u{000B}Lesson") == "\u{000B}Lesson")
        #expect(ExplanationHistoryMessageBox.trimmedMessage("\u{3000}Lesson") == "\u{3000}Lesson")
        #expect(ExplanationHistoryMessageBox.trimmedMessage(" \tLesson\r\n") == "Lesson")
        #expect(ExplanationHistoryMessageBox.trimmedMessage("\u{00A0}Lesson\u{00A0}") == "Lesson")
        #expect(ExplanationHistoryMessageBox.trimmedMessage("Lesson") == "Lesson")
        #expect(ExplanationHistoryMessageBox.trimmedMessage("\n") == "")
        #expect(ExplanationHistoryMessageBox.trimmedMessage("\r") == "")
        #expect(ExplanationHistoryMessageBox.trimmedMessage("\n\u{200B}\r") == "\u{200B}")
        #expect(ExplanationHistoryMessageBox.trimmedMessage("\n\u{200B}\n") == "\u{200B}")
        #expect(ExplanationHistoryMessageBox.trimmedMessage("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(ExplanationHistoryMessageBox.trimmedMessage("\u{3000}") == "\u{3000}")
        #expect(ExplanationHistoryMessageBox.trimmedMessage("\u{000B}") == "\u{000B}")
    }

    @Test func aZeroWidthSpaceIsStillAMessage() {
        #expect(reloaded("\u{200B}") == "\u{200B}")
        #expect(reloaded(" \u{200B} ") == " \u{200B} ")
        #expect(reloaded("\t\u{200B}\n") == "\t\u{200B}\n")
        #expect(reloaded("\u{3000}") == "\u{3000}")
        #expect(reloaded("\u{000B}") == "\u{000B}")
        #expect(reloaded("\n\u{200B}\r") == "\n\u{200B}\r")
        #expect(reloaded("\u{200B}Lesson") == "\u{200B}Lesson")
        #expect(reloaded("Lesson\u{200B}") == "Lesson\u{200B}")
        #expect(reloaded("Le\u{200B}sson") == "Le\u{200B}sson")
        #expect(reloaded("\u{3000}Lesson") == "\u{3000}Lesson")
        #expect(reloaded("\u{000B}Lesson") == "\u{000B}Lesson")
        #expect(reloaded(" \tLesson\r\n") == " \tLesson\r\n")
        #expect(reloaded("\u{00A0}Lesson\u{00A0}") == "\u{00A0}Lesson\u{00A0}")
        #expect(reloaded("Lesson") == "Lesson")
        #expect(reloaded("ZWMSG") == "ZWMSG")
        #expect(reloaded("\n") == nil)
        #expect(reloaded("\r") == nil)
        #expect(reloaded("\u{00A0}") == nil)
        #expect(reloaded(" \t\n\r\u{00A0}") == nil)
        #expect(reloaded("") == nil)
        #expect(reloaded("   ") == nil)
        #expect(throws: ExplanationHistory.HistoryError.limitExceeded) {
            var opened = try ExplanationHistory(
                scene: .init(sessionID: UUID(), sceneID: UUID(), revision: 0),
                title: "Lesson",
                at: date
            )
            try opened.appendMessage(role: .user, text: "\u{200B}", at: date)
        }
        #expect(throws: ExplanationHistory.HistoryError.invalidHistory) {
            try ExplanationHistory(
                scene: .init(sessionID: UUID(), sceneID: UUID(), revision: 0),
                title: "\u{200B}",
                at: date
            )
        }
    }
}
