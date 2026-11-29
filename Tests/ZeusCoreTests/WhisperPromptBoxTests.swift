import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the term trim inside `DictationVocabularyPrompt.whisperPrompt`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Whisper prompt box")
struct WhisperPromptBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(WhisperPromptBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(WhisperPromptBox.blankScalars.count == 5)
        #expect(WhisperPromptBox.blankScalars.contains(" "))
        #expect(WhisperPromptBox.blankScalars.contains("\t"))
        #expect(WhisperPromptBox.blankScalars.contains("\n"))
        #expect(WhisperPromptBox.blankScalars.contains("\r"))
        #expect(WhisperPromptBox.blankScalars.contains("\u{00A0}"))
        #expect(!WhisperPromptBox.blankScalars.contains("\u{200B}"))
        #expect(!WhisperPromptBox.blankScalars.contains("\u{000B}"))
        #expect(!WhisperPromptBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedTerm() {
        #expect(WhisperPromptBox.trimmedTerm("\u{200B}") == "\u{200B}")
        #expect(WhisperPromptBox.trimmedTerm(" \u{200B} ") == "\u{200B}")
        #expect(WhisperPromptBox.trimmedTerm("\t\u{200B}\n") == "\u{200B}")
        #expect(WhisperPromptBox.trimmedTerm("\u{200B}Zeus") == "\u{200B}Zeus")
        #expect(WhisperPromptBox.trimmedTerm("Zeus\u{200B}") == "Zeus\u{200B}")
        #expect(WhisperPromptBox.trimmedTerm("Ze\u{200B}us") == "Ze\u{200B}us")
        #expect(WhisperPromptBox.trimmedTerm(" \t\n\r\u{00A0}") == "")
        #expect(WhisperPromptBox.trimmedTerm("") == "")
        #expect(WhisperPromptBox.trimmedTerm("\u{000B}Zeus") == "\u{000B}Zeus")
        #expect(WhisperPromptBox.trimmedTerm("\u{3000}Zeus") == "\u{3000}Zeus")
        #expect(WhisperPromptBox.trimmedTerm(" \tZeus\r\n") == "Zeus")
        #expect(WhisperPromptBox.trimmedTerm("\u{00A0}Zeus\u{00A0}") == "Zeus")
        #expect(WhisperPromptBox.trimmedTerm("Zeus") == "Zeus")
        #expect(WhisperPromptBox.trimmedTerm("\n") == "")
        #expect(WhisperPromptBox.trimmedTerm("\r") == "")
        #expect(WhisperPromptBox.trimmedTerm("\n\u{200B}\r") == "\u{200B}")
        #expect(WhisperPromptBox.trimmedTerm("\n\u{200B}\n") == "\u{200B}")
        #expect(WhisperPromptBox.trimmedTerm("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(WhisperPromptBox.trimmedTerm("\u{3000}") == "\u{3000}")
        #expect(WhisperPromptBox.trimmedTerm("\u{000B}") == "\u{000B}")
    }

    @Test func aZeroWidthSpaceStaysInAWhisperPrompt() {
        #expect(DictationVocabularyPrompt.whisperPrompt(terms: ["\u{200B}"]) == "Names: \u{200B}.")
        #expect(DictationVocabularyPrompt.whisperPrompt(terms: [" \u{200B} "]) == "Names: \u{200B}.")
        #expect(DictationVocabularyPrompt.whisperPrompt(terms: ["\t\u{200B}\n"]) == "Names: \u{200B}.")
        #expect(DictationVocabularyPrompt.whisperPrompt(terms: ["\u{200B}Zeus"]) == "Names: \u{200B}Zeus.")
        #expect(DictationVocabularyPrompt.whisperPrompt(terms: ["Zeus\u{200B}"]) == "Names: Zeus\u{200B}.")
        #expect(DictationVocabularyPrompt.whisperPrompt(terms: ["Ze\u{200B}us"]) == "Names: Ze\u{200B}us.")
        #expect(DictationVocabularyPrompt.whisperPrompt(terms: ["Zeus", " \u{200B} "]) == "Names: Zeus, \u{200B}.")
        #expect(DictationVocabularyPrompt.whisperPrompt(terms: [" \tZeus\r\n"]) == "Names: Zeus.")
        #expect(DictationVocabularyPrompt.whisperPrompt(terms: ["\u{00A0}Zeus\u{00A0}"]) == "Names: Zeus.")
        #expect(DictationVocabularyPrompt.whisperPrompt(terms: ["\u{000B}Zeus"]) == "Names: \u{000B}Zeus.")
        #expect(DictationVocabularyPrompt.whisperPrompt(terms: ["\u{3000}Zeus"]) == "Names: \u{3000}Zeus.")
        #expect(DictationVocabularyPrompt.whisperPrompt(terms: [" \t\n\r\u{00A0}"]) == "")
        #expect(DictationVocabularyPrompt.whisperPrompt(terms: [""]) == "")
        #expect(DictationVocabularyPrompt.whisperPrompt(terms: []) == "")
        #expect(DictationVocabularyPrompt.whisperPrompt(terms: ["\n"]) == "")
        #expect(DictationVocabularyPrompt.whisperPrompt(terms: ["\r"]) == "")
        #expect(DictationVocabularyPrompt.whisperPrompt(terms: ["\u{00A0}"]) == "")
        #expect(DictationVocabularyPrompt.whisperPrompt(terms: ["\u{3000}"]) == "Names: \u{3000}.")
        #expect(DictationVocabularyPrompt.whisperPrompt(terms: ["\u{000B}"]) == "Names: \u{000B}.")
        #expect(DictationVocabularyPrompt.whisperPrompt(terms: ["\n\u{200B}\r"]) == "Names: \u{200B}.")
        #expect(DictationVocabularyPrompt.whisperPrompt(terms: ["\u{00A0}\u{200B}\u{00A0}"]) == "Names: \u{200B}.")
    }
}
