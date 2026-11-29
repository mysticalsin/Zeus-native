import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the term trim inside `DictationVocabularyPrompt.cloudKeywords`.
/// These tests name the blanks. Linux `CharacterSet.whitespaces` treats U+200B as blank.
@Suite("Cloud keyword box")
struct CloudKeywordBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(CloudKeywordBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(CloudKeywordBox.blankScalars.count == 5)
        #expect(CloudKeywordBox.blankScalars.contains(" "))
        #expect(CloudKeywordBox.blankScalars.contains("\t"))
        #expect(CloudKeywordBox.blankScalars.contains("\n"))
        #expect(CloudKeywordBox.blankScalars.contains("\r"))
        #expect(CloudKeywordBox.blankScalars.contains("\u{00A0}"))
        #expect(!CloudKeywordBox.blankScalars.contains("\u{200B}"))
        #expect(!CloudKeywordBox.blankScalars.contains("\u{000B}"))
        #expect(!CloudKeywordBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedKeyword() {
        #expect(CloudKeywordBox.trimmedKeyword("\u{200B}") == "\u{200B}")
        #expect(CloudKeywordBox.trimmedKeyword(" \u{200B} ") == "\u{200B}")
        #expect(CloudKeywordBox.trimmedKeyword("\t\u{200B}\n") == "\u{200B}")
        #expect(CloudKeywordBox.trimmedKeyword("\u{200B}Zeus") == "\u{200B}Zeus")
        #expect(CloudKeywordBox.trimmedKeyword("Zeus\u{200B}") == "Zeus\u{200B}")
        #expect(CloudKeywordBox.trimmedKeyword("Ze\u{200B}us") == "Ze\u{200B}us")
        #expect(CloudKeywordBox.trimmedKeyword(" \t\n\r\u{00A0}") == "")
        #expect(CloudKeywordBox.trimmedKeyword("") == "")
        #expect(CloudKeywordBox.trimmedKeyword("\u{000B}Zeus") == "\u{000B}Zeus")
        #expect(CloudKeywordBox.trimmedKeyword("\u{3000}Zeus") == "\u{3000}Zeus")
        #expect(CloudKeywordBox.trimmedKeyword(" \tZeus\r\n") == "Zeus")
        #expect(CloudKeywordBox.trimmedKeyword("\u{00A0}Zeus\u{00A0}") == "Zeus")
        #expect(CloudKeywordBox.trimmedKeyword("Zeus") == "Zeus")
        #expect(CloudKeywordBox.trimmedKeyword("\n") == "")
        #expect(CloudKeywordBox.trimmedKeyword("\r") == "")
        #expect(CloudKeywordBox.trimmedKeyword("\n\u{200B}\r") == "\u{200B}")
        #expect(CloudKeywordBox.trimmedKeyword("\n\u{200B}\n") == "\u{200B}")
        #expect(CloudKeywordBox.trimmedKeyword("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(CloudKeywordBox.trimmedKeyword("\u{3000}") == "\u{3000}")
        #expect(CloudKeywordBox.trimmedKeyword("\u{000B}") == "\u{000B}")
    }

    @Test func aZeroWidthSpaceStaysInCloudKeywords() {
        #expect(DictationVocabularyPrompt.cloudKeywords(["\u{200B}"]) == ["\u{200B}"])
        #expect(DictationVocabularyPrompt.cloudKeywords([" \u{200B} "]) == ["\u{200B}"])
        #expect(DictationVocabularyPrompt.cloudKeywords(["\t\u{200B}\n"]) == ["\u{200B}"])
        #expect(DictationVocabularyPrompt.cloudKeywords(["\u{200B}Zeus"]) == ["\u{200B}Zeus"])
        #expect(DictationVocabularyPrompt.cloudKeywords(["Zeus\u{200B}"]) == ["Zeus\u{200B}"])
        #expect(DictationVocabularyPrompt.cloudKeywords(["Ze\u{200B}us"]) == ["Ze\u{200B}us"])
        #expect(DictationVocabularyPrompt.cloudKeywords(["Zeus", " \u{200B} "]) == ["Zeus", "\u{200B}"])
        #expect(DictationVocabularyPrompt.cloudKeywords([" \tZeus\r\n"]) == ["Zeus"])
        #expect(DictationVocabularyPrompt.cloudKeywords(["\u{00A0}Zeus\u{00A0}"]) == ["Zeus"])
        #expect(DictationVocabularyPrompt.cloudKeywords(["\u{000B}Zeus"]) == ["\u{000B}Zeus"])
        #expect(DictationVocabularyPrompt.cloudKeywords(["\u{3000}Zeus"]) == ["\u{3000}Zeus"])
        #expect(DictationVocabularyPrompt.cloudKeywords([" \t\n\r\u{00A0}"]) == [])
        #expect(DictationVocabularyPrompt.cloudKeywords([""]) == [])
        #expect(DictationVocabularyPrompt.cloudKeywords([]) == [])
        #expect(DictationVocabularyPrompt.cloudKeywords(["\n"]) == [])
        #expect(DictationVocabularyPrompt.cloudKeywords(["\r"]) == [])
        #expect(DictationVocabularyPrompt.cloudKeywords(["\u{00A0}"]) == [])
        #expect(DictationVocabularyPrompt.cloudKeywords(["\u{3000}"]) == ["\u{3000}"])
        #expect(DictationVocabularyPrompt.cloudKeywords(["\u{000B}"]) == ["\u{000B}"])
        #expect(DictationVocabularyPrompt.cloudKeywords(["\n\u{200B}\r"]) == ["\u{200B}"])
        #expect(DictationVocabularyPrompt.cloudKeywords(["\u{00A0}\u{200B}\u{00A0}"]) == ["\u{200B}"])
        #expect(DictationVocabularyPrompt.cloudKeywords(["Zeus", "a<b", "line\nbreak", "zeus"]) == ["Zeus"])
    }
}
