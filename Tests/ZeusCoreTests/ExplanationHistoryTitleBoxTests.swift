import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the title trim inside `ExplanationHistory.validateStructure`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Explanation history title box")
struct ExplanationHistoryTitleBoxTests {
    private let date = Date(timeIntervalSince1970: 1_800_000_000)

    /// The stored title is the original text. `nil` means `init` refused it.
    private func opened(_ title: String) -> String? {
        guard let history = try? ExplanationHistory(
            scene: .init(sessionID: UUID(), sceneID: UUID(), revision: 0),
            title: title,
            at: date
        ) else { return nil }
        return history.title
    }

    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(ExplanationHistoryTitleBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(ExplanationHistoryTitleBox.blankScalars.count == 5)
        #expect(ExplanationHistoryTitleBox.blankScalars.contains(" "))
        #expect(ExplanationHistoryTitleBox.blankScalars.contains("\t"))
        #expect(ExplanationHistoryTitleBox.blankScalars.contains("\n"))
        #expect(ExplanationHistoryTitleBox.blankScalars.contains("\r"))
        #expect(ExplanationHistoryTitleBox.blankScalars.contains("\u{00A0}"))
        #expect(!ExplanationHistoryTitleBox.blankScalars.contains("\u{200B}"))
        #expect(!ExplanationHistoryTitleBox.blankScalars.contains("\u{000B}"))
        #expect(!ExplanationHistoryTitleBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedTitle() {
        #expect(ExplanationHistoryTitleBox.trimmedTitle("\u{200B}") == "\u{200B}")
        #expect(ExplanationHistoryTitleBox.trimmedTitle(" \u{200B} ") == "\u{200B}")
        #expect(ExplanationHistoryTitleBox.trimmedTitle("\t\u{200B}\n") == "\u{200B}")
        #expect(ExplanationHistoryTitleBox.trimmedTitle("\u{200B}Lesson") == "\u{200B}Lesson")
        #expect(ExplanationHistoryTitleBox.trimmedTitle("Lesson\u{200B}") == "Lesson\u{200B}")
        #expect(ExplanationHistoryTitleBox.trimmedTitle("Le\u{200B}sson") == "Le\u{200B}sson")
        #expect(ExplanationHistoryTitleBox.trimmedTitle(" \t\n\r\u{00A0}") == "")
        #expect(ExplanationHistoryTitleBox.trimmedTitle("") == "")
        #expect(ExplanationHistoryTitleBox.trimmedTitle("\u{000B}Lesson") == "\u{000B}Lesson")
        #expect(ExplanationHistoryTitleBox.trimmedTitle("\u{3000}Lesson") == "\u{3000}Lesson")
        #expect(ExplanationHistoryTitleBox.trimmedTitle(" \tLesson\r\n") == "Lesson")
        #expect(ExplanationHistoryTitleBox.trimmedTitle("\u{00A0}Lesson\u{00A0}") == "Lesson")
        #expect(ExplanationHistoryTitleBox.trimmedTitle("Lesson") == "Lesson")
        #expect(ExplanationHistoryTitleBox.trimmedTitle("\n") == "")
        #expect(ExplanationHistoryTitleBox.trimmedTitle("\r") == "")
        #expect(ExplanationHistoryTitleBox.trimmedTitle("\n\u{200B}\r") == "\u{200B}")
        #expect(ExplanationHistoryTitleBox.trimmedTitle("\n\u{200B}\n") == "\u{200B}")
        #expect(ExplanationHistoryTitleBox.trimmedTitle("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(ExplanationHistoryTitleBox.trimmedTitle("\u{3000}") == "\u{3000}")
        #expect(ExplanationHistoryTitleBox.trimmedTitle("\u{000B}") == "\u{000B}")
    }

    @Test func aZeroWidthSpaceIsStillATitle() {
        #expect(opened("\u{200B}") == "\u{200B}")
        #expect(opened(" \u{200B} ") == " \u{200B} ")
        #expect(opened("\t\u{200B}\n") == "\t\u{200B}\n")
        #expect(opened("\u{3000}") == "\u{3000}")
        #expect(opened("\u{000B}") == "\u{000B}")
        #expect(opened("\n\u{200B}\r") == "\n\u{200B}\r")
        #expect(opened("\u{200B}Lesson") == "\u{200B}Lesson")
        #expect(opened("Lesson\u{200B}") == "Lesson\u{200B}")
        #expect(opened("Le\u{200B}sson") == "Le\u{200B}sson")
        #expect(opened("\u{3000}Lesson") == "\u{3000}Lesson")
        #expect(opened("\u{000B}Lesson") == "\u{000B}Lesson")
        #expect(opened(" \tLesson\r\n") == " \tLesson\r\n")
        #expect(opened("\u{00A0}Lesson\u{00A0}") == "\u{00A0}Lesson\u{00A0}")
        #expect(opened("Lesson") == "Lesson")
        #expect(opened("\n") == nil)
        #expect(opened("\r") == nil)
        #expect(opened("\u{00A0}") == nil)
        #expect(opened(" \t\n\r\u{00A0}") == nil)
        #expect(opened("") == nil)
        #expect(opened("   ") == nil)
    }
}
