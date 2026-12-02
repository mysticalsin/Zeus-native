import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays in the known-word trim inside `DictationVocabularyPrompt.merged`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Vocabulary known word box")
struct VocabularyKnownWordBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(VocabularyKnownWordBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(VocabularyKnownWordBox.blankScalars.count == 5)
        #expect(VocabularyKnownWordBox.blankScalars.contains(" "))
        #expect(VocabularyKnownWordBox.blankScalars.contains("\t"))
        #expect(VocabularyKnownWordBox.blankScalars.contains("\n"))
        #expect(VocabularyKnownWordBox.blankScalars.contains("\r"))
        #expect(VocabularyKnownWordBox.blankScalars.contains("\u{00A0}"))
        #expect(!VocabularyKnownWordBox.blankScalars.contains("\u{200B}"))
        #expect(!VocabularyKnownWordBox.blankScalars.contains("\u{000B}"))
        #expect(!VocabularyKnownWordBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedWord() {
        #expect(VocabularyKnownWordBox.trimmedWord("\u{200B}") == "\u{200B}")
        #expect(VocabularyKnownWordBox.trimmedWord(" \u{200B} ") == "\u{200B}")
        #expect(VocabularyKnownWordBox.trimmedWord("\t\u{200B}\n") == "\u{200B}")
        #expect(VocabularyKnownWordBox.trimmedWord("\u{200B}Zeus") == "\u{200B}Zeus")
        #expect(VocabularyKnownWordBox.trimmedWord("Zeus\u{200B}") == "Zeus\u{200B}")
        #expect(VocabularyKnownWordBox.trimmedWord("Ze\u{200B}us") == "Ze\u{200B}us")
        #expect(VocabularyKnownWordBox.trimmedWord(" \t\n\r\u{00A0}") == "")
        #expect(VocabularyKnownWordBox.trimmedWord("") == "")
        #expect(VocabularyKnownWordBox.trimmedWord("\u{000B}Zeus") == "\u{000B}Zeus")
        #expect(VocabularyKnownWordBox.trimmedWord("\u{3000}Zeus") == "\u{3000}Zeus")
        #expect(VocabularyKnownWordBox.trimmedWord(" \tZeus\r\n") == "Zeus")
        #expect(VocabularyKnownWordBox.trimmedWord("\u{00A0}Zeus\u{00A0}") == "Zeus")
        #expect(VocabularyKnownWordBox.trimmedWord("Zeus") == "Zeus")
        #expect(VocabularyKnownWordBox.trimmedWord("\n") == "")
        #expect(VocabularyKnownWordBox.trimmedWord("\r") == "")
        #expect(VocabularyKnownWordBox.trimmedWord("\n\u{200B}\r") == "\u{200B}")
        #expect(VocabularyKnownWordBox.trimmedWord("\n\u{200B}\n") == "\u{200B}")
        #expect(VocabularyKnownWordBox.trimmedWord("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(VocabularyKnownWordBox.trimmedWord("\u{3000}") == "\u{3000}")
        #expect(VocabularyKnownWordBox.trimmedWord("\u{000B}") == "\u{000B}")
    }

    @Test func aZeroWidthSpaceDoesNotHideABuiltInName() {
        let glued = DictationVocabularyPrompt.merged(Vocabulary(words: ["\u{200B}Zeus"]))
        #expect(glued.words.first == "\u{200B}Zeus")
        #expect(glued.words.contains("Zeus"))
        let spaced = DictationVocabularyPrompt.merged(Vocabulary(words: [" \u{200B}Zeus "]))
        #expect(spaced.words.first == " \u{200B}Zeus ")
        #expect(spaced.words.contains("Zeus"))
        let trailing = DictationVocabularyPrompt.merged(Vocabulary(words: ["Zeus\u{200B}"]))
        #expect(trailing.words.first == "Zeus\u{200B}")
        #expect(trailing.words.contains("Zeus"))
        let ideographic = DictationVocabularyPrompt.merged(Vocabulary(words: ["\u{3000}Zeus"]))
        #expect(ideographic.words.first == "\u{3000}Zeus")
        #expect(ideographic.words.contains("Zeus"))
        let vertical = DictationVocabularyPrompt.merged(Vocabulary(words: ["\u{000B}Zeus"]))
        #expect(vertical.words.first == "\u{000B}Zeus")
        #expect(vertical.words.contains("Zeus"))
        let wrapped = DictationVocabularyPrompt.merged(Vocabulary(words: ["\n\u{200B}Zeus\r"]))
        #expect(wrapped.words.first == "\n\u{200B}Zeus\r")
        #expect(wrapped.words.contains("Zeus"))
        let internalMark = DictationVocabularyPrompt.merged(Vocabulary(words: ["Ze\u{200B}us"]))
        #expect(internalMark.words.first == "Ze\u{200B}us")
        #expect(internalMark.words.contains("Zeus"))
        let ordinary = DictationVocabularyPrompt.merged(Vocabulary(words: ["Zeus"]))
        #expect(ordinary.words.first == "Zeus")
        #expect(ordinary.words.filter { $0 == "Zeus" }.count == 1)
        let padded = DictationVocabularyPrompt.merged(Vocabulary(words: [" \tZeus\r\n"]))
        #expect(padded.words.first == " \tZeus\r\n")
        #expect(!padded.words.dropFirst().contains("Zeus"))
        let noBreak = DictationVocabularyPrompt.merged(Vocabulary(words: ["\u{00A0}Zeus\u{00A0}"]))
        #expect(noBreak.words.first == "\u{00A0}Zeus\u{00A0}")
        #expect(!noBreak.words.dropFirst().contains("Zeus"))
        let newline = DictationVocabularyPrompt.merged(Vocabulary(words: ["\nZeus\n"]))
        #expect(newline.words.first == "\nZeus\n")
        #expect(!newline.words.dropFirst().contains("Zeus"))
        let carriage = DictationVocabularyPrompt.merged(Vocabulary(words: ["\rZeus\r"]))
        #expect(carriage.words.first == "\rZeus\r")
        #expect(!carriage.words.dropFirst().contains("Zeus"))
        let blanks = DictationVocabularyPrompt.merged(Vocabulary(words: [" \t\n\r\u{00A0}"]))
        #expect(blanks.words.first == " \t\n\r\u{00A0}")
        #expect(blanks.words.contains("Zeus"))
        let empty = DictationVocabularyPrompt.merged(Vocabulary())
        #expect(empty.words == DictationVocabularyPrompt.names)
        let kept = DictationVocabularyPrompt.merged(Vocabulary(
            words: ["\u{200B}Zeus"],
            replacements: [Replacement(original: "a", with: "b")]
        ))
        #expect(kept.replacements.map(\.original) == ["a"])
        #expect(kept.replacements.map(\.with) == ["b"])

        #expect(DictationVocabularyPrompt.whisperPrompt(terms: ["\u{200B}"]) == "Names: \u{200B}.")
        #expect(DictationVocabularyPrompt.whisperPrompt(terms: ["\u{200B}Zeus"]) == "Names: \u{200B}Zeus.")
        #expect(DictationVocabularyPrompt.whisperPrompt(terms: ["Zeus"]) == "Names: Zeus.")
        #expect(DictationVocabularyPrompt.cloudKeywords(["\u{200B}"]) == ["\u{200B}"])
        #expect(DictationVocabularyPrompt.cloudKeywords([" \u{200B}Zeus "]) == ["\u{200B}Zeus"])
        #expect(TranscriptPolish.tidy("\u{200B}") == "\u{200B}")
        #expect(TranscriptPolish.tidy("  hello  ") == "Hello")
        #expect(Vocabulary(words: ["\u{200B}"]).hints == ["\u{200B}"])
        #expect(DictationVocabularyPrompt.terms(Vocabulary(words: ["zeus"])).filter { $0.lowercased() == "zeus" }.count == 1)
        #expect(DictationFallback.decide(chosen: .apple, outcome: .text("\u{200B}"), live: "") == .nothing)
        #expect(DictationFallback.decide(chosen: .apple, outcome: .text("Zeus"), live: "") == .keep("Zeus"))
    }
}
