import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the word trim inside `Vocabulary.hints`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Vocabulary hint box")
struct VocabularyHintBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(VocabularyHintBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(VocabularyHintBox.blankScalars.count == 5)
        #expect(VocabularyHintBox.blankScalars.contains(" "))
        #expect(VocabularyHintBox.blankScalars.contains("\t"))
        #expect(VocabularyHintBox.blankScalars.contains("\n"))
        #expect(VocabularyHintBox.blankScalars.contains("\r"))
        #expect(VocabularyHintBox.blankScalars.contains("\u{00A0}"))
        #expect(!VocabularyHintBox.blankScalars.contains("\u{200B}"))
        #expect(!VocabularyHintBox.blankScalars.contains("\u{000B}"))
        #expect(!VocabularyHintBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedWord() {
        #expect(VocabularyHintBox.trimmedWord("\u{200B}") == "\u{200B}")
        #expect(VocabularyHintBox.trimmedWord(" \u{200B} ") == "\u{200B}")
        #expect(VocabularyHintBox.trimmedWord("\t\u{200B}\n") == "\u{200B}")
        #expect(VocabularyHintBox.trimmedWord("\u{200B}zeus") == "\u{200B}zeus")
        #expect(VocabularyHintBox.trimmedWord("zeus\u{200B}") == "zeus\u{200B}")
        #expect(VocabularyHintBox.trimmedWord("ze\u{200B}us") == "ze\u{200B}us")
        #expect(VocabularyHintBox.trimmedWord(" \t\n\r\u{00A0}") == "")
        #expect(VocabularyHintBox.trimmedWord("") == "")
        #expect(VocabularyHintBox.trimmedWord("\u{000B}zeus") == "\u{000B}zeus")
        #expect(VocabularyHintBox.trimmedWord("\u{3000}zeus") == "\u{3000}zeus")
        #expect(VocabularyHintBox.trimmedWord(" \tzeus\r\n") == "zeus")
        #expect(VocabularyHintBox.trimmedWord("\u{00A0}zeus\u{00A0}") == "zeus")
        #expect(VocabularyHintBox.trimmedWord("zeus") == "zeus")
        #expect(VocabularyHintBox.trimmedWord("\n") == "")
        #expect(VocabularyHintBox.trimmedWord("\r") == "")
        #expect(VocabularyHintBox.trimmedWord("\n\u{200B}\r") == "\u{200B}")
        #expect(VocabularyHintBox.trimmedWord("\n\u{200B}\n") == "\u{200B}")
        #expect(VocabularyHintBox.trimmedWord("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(VocabularyHintBox.trimmedWord("\u{3000}") == "\u{3000}")
        #expect(VocabularyHintBox.trimmedWord("\u{000B}") == "\u{000B}")
    }

    @Test func aZeroWidthSpaceStaysOnTheHintList() {
        #expect(Vocabulary(words: ["\u{200B}"]).hints == ["\u{200B}"])
        #expect(Vocabulary(words: [" \u{200B} "]).hints == ["\u{200B}"])
        #expect(Vocabulary(words: ["\t\u{200B}\n"]).hints == ["\u{200B}"])
        #expect(Vocabulary(words: ["\u{200B}zeus"]).hints == ["\u{200B}zeus"])
        #expect(Vocabulary(words: ["zeus\u{200B}"]).hints == ["zeus\u{200B}"])
        #expect(Vocabulary(words: ["ze\u{200B}us"]).hints == ["ze\u{200B}us"])
        #expect(Vocabulary(words: ["\u{3000}zeus"]).hints == ["\u{3000}zeus"])
        #expect(Vocabulary(words: ["\u{000B}zeus"]).hints == ["\u{000B}zeus"])
        #expect(Vocabulary(words: ["\n\u{200B}\r"]).hints == ["\u{200B}"])
        #expect(Vocabulary(words: ["\n\u{200B}\n"]).hints == ["\u{200B}"])
        #expect(Vocabulary(words: ["\u{00A0}\u{200B}\u{00A0}"]).hints == ["\u{200B}"])
        #expect(Vocabulary(words: ["\u{3000}"]).hints == ["\u{3000}"])
        #expect(Vocabulary(words: ["\u{000B}"]).hints == ["\u{000B}"])
        #expect(Vocabulary(words: [" \tzeus\r\n"]).hints == ["zeus"])
        #expect(Vocabulary(words: ["\u{00A0}zeus\u{00A0}"]).hints == ["zeus"])
        #expect(Vocabulary(words: ["zeus"]).hints == ["zeus"])
        #expect(Vocabulary(words: ["\nzeus\n"]).hints == ["zeus"])
        #expect(Vocabulary(words: ["\rzeus\r"]).hints == ["zeus"])
        #expect(Vocabulary(words: ["\tzeus\t"]).hints == ["zeus"])
        #expect(Vocabulary(words: [""]).hints == [])
        #expect(Vocabulary(words: ["   "]).hints == [])
        #expect(Vocabulary(words: ["\t"]).hints == [])
        #expect(Vocabulary(words: ["\n"]).hints == [])
        #expect(Vocabulary(words: ["\r"]).hints == [])
        #expect(Vocabulary(words: ["\u{00A0}"]).hints == [])
        #expect(Vocabulary(words: [" \t\n\r\u{00A0}"]).hints == [])
        #expect(Vocabulary(words: ["Zeus", "  ZEUS  "]).hints == ["Zeus"])
        #expect(Vocabulary(words: ["Zeus", "\u{200B}zeus"]).hints == ["Zeus", "\u{200B}zeus"])
        #expect(Vocabulary(words: (0..<101).map { "w\($0)" }).hints == (0..<100).map { "w\($0)" })

        #expect(Vocabulary.parse("\u{200B}zeus").words == ["\u{200B}zeus"])
        #expect(Vocabulary.parse("  zeus  ").words == ["zeus"])
        #expect(Vocabulary.parse("\n").words == [])
        #expect(DictationMode(key: "plain", name: "Plain", prompt: "\u{200B}").usesAI)
        #expect(DictationMode(key: "plain", name: "Plain", prompt: " \thello\r\n").usesAI)
        let replaced = Vocabulary(replacements: [Replacement(original: "\u{200B}hello", with: "x")])
        #expect(replaced.apply(to: "say hello") == "say x")
        let blank = Vocabulary(replacements: [Replacement(original: "\u{200B}", with: "x")])
        #expect(blank.apply(to: "hello") == "hello")
    }
}
