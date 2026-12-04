import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the original side of an arrow inside `Vocabulary.parse`.
/// These tests name the blanks. Linux `CharacterSet.whitespaces` treats U+200B as blank.
@Suite("Vocabulary from box")
struct VocabularyFromBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(VocabularyFromBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(VocabularyFromBox.blankScalars.count == 5)
        #expect(VocabularyFromBox.blankScalars.contains(" "))
        #expect(VocabularyFromBox.blankScalars.contains("\t"))
        #expect(VocabularyFromBox.blankScalars.contains("\n"))
        #expect(VocabularyFromBox.blankScalars.contains("\r"))
        #expect(VocabularyFromBox.blankScalars.contains("\u{00A0}"))
        #expect(!VocabularyFromBox.blankScalars.contains("\u{200B}"))
        #expect(!VocabularyFromBox.blankScalars.contains("\u{000B}"))
        #expect(!VocabularyFromBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedOriginal() {
        #expect(VocabularyFromBox.trimmedFrom("\u{200B}") == "\u{200B}")
        #expect(VocabularyFromBox.trimmedFrom(" \u{200B} ") == "\u{200B}")
        #expect(VocabularyFromBox.trimmedFrom("\t\u{200B}\n") == "\u{200B}")
        #expect(VocabularyFromBox.trimmedFrom("\u{200B}zeus") == "\u{200B}zeus")
        #expect(VocabularyFromBox.trimmedFrom("zeus\u{200B}") == "zeus\u{200B}")
        #expect(VocabularyFromBox.trimmedFrom("ze\u{200B}us") == "ze\u{200B}us")
        #expect(VocabularyFromBox.trimmedFrom(" \t\n\r\u{00A0}") == "")
        #expect(VocabularyFromBox.trimmedFrom("") == "")
        #expect(VocabularyFromBox.trimmedFrom("\u{000B}zeus") == "\u{000B}zeus")
        #expect(VocabularyFromBox.trimmedFrom("\u{3000}zeus") == "\u{3000}zeus")
        #expect(VocabularyFromBox.trimmedFrom(" \tzeus\r\n") == "zeus")
        #expect(VocabularyFromBox.trimmedFrom("\u{00A0}zeus\u{00A0}") == "zeus")
        #expect(VocabularyFromBox.trimmedFrom("zeus") == "zeus")
        #expect(VocabularyFromBox.trimmedFrom("\n") == "")
        #expect(VocabularyFromBox.trimmedFrom("\r") == "")
        #expect(VocabularyFromBox.trimmedFrom("\n\u{200B}\r") == "\u{200B}")
        #expect(VocabularyFromBox.trimmedFrom("\n\u{200B}\n") == "\u{200B}")
        #expect(VocabularyFromBox.trimmedFrom("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(VocabularyFromBox.trimmedFrom("\u{3000}") == "\u{3000}")
        #expect(VocabularyFromBox.trimmedFrom("\u{000B}") == "\u{000B}")
    }

    @Test func aZeroWidthSpaceStaysOnTheParsedOriginal() {
        let kept = Vocabulary.parse("zeus\u{200B} -> app")
        #expect(kept.replacements.map(\.original) == ["zeus\u{200B}"])
        #expect(kept.replacements.map(\.with) == ["app"])
        #expect(kept.words == [])
        let spaced = Vocabulary.parse("zeus \u{200B}-> app")
        #expect(spaced.replacements.map(\.original) == ["zeus \u{200B}"])
        #expect(spaced.replacements.map(\.with) == ["app"])
        let ideographic = Vocabulary.parse("zeus\u{3000}-> app")
        #expect(ideographic.replacements.map(\.original) == ["zeus\u{3000}"])
        #expect(ideographic.replacements.map(\.with) == ["app"])
        #expect(Vocabulary.parse("ze\u{200B}us -> app").replacements.map(\.original) == ["ze\u{200B}us"])
        #expect(Vocabulary.parse("\u{200B}zeus -> app").replacements.map(\.original) == ["\u{200B}zeus"])
        #expect(Vocabulary.parse("zeus -> \u{200B}app").replacements.map(\.with) == ["app"])
        #expect(Vocabulary.parse("zeus -> \u{200B}app").replacements.map(\.original) == ["zeus"])
        let arrow = Vocabulary.parse("  zeus  ->  app  ")
        #expect(arrow.replacements.map(\.original) == ["zeus"])
        #expect(arrow.replacements.map(\.with) == ["app"])
        #expect(arrow.words == [])
        #expect(Vocabulary.parse("zeus\u{00A0}-> app").replacements.map(\.original) == ["zeus"])
        #expect(Vocabulary.parse("\u{200B} -> app").replacements.map(\.original) == ["\u{200B}"])
        #expect(Vocabulary.parse("   -> app").replacements.isEmpty)
        #expect(Vocabulary.parse("zeus").words == ["zeus"])
        #expect(Vocabulary.parse("\u{200B}").words == ["\u{200B}"])
        #expect(Vocabulary.parse("\u{200B}zeus").words == ["\u{200B}zeus"])

        #expect(Vocabulary.parse("\u{200B}").hints == ["\u{200B}"])
        #expect(Vocabulary(words: ["\u{200B}"]).hints == ["\u{200B}"])
        #expect(Vocabulary(words: [" \tzeus\r\n"]).hints == ["zeus"])
        let replaced = Vocabulary(replacements: [Replacement(original: "\u{200B}hello", with: "x")])
        #expect(replaced.apply(to: "say hello") == "say x")
        let blank = Vocabulary(replacements: [Replacement(original: "\u{200B}", with: "x")])
        #expect(blank.apply(to: "hello") == "hello")
        #expect(blank.apply(to: "") == "")
        #expect(blank.apply(to: "hello, world") == "hello, world")
        #expect(blank.apply(to: "  ") == "  ")
        #expect(Vocabulary.replaceWholeWord("\n", with: "x", in: "\n") == "x")
        #expect(Vocabulary.replaceWholeWord("\u{200B}hello", with: "x", in: "say hello") == "say x")
        #expect(DictationMode(key: "plain", name: "Plain", prompt: "\u{200B}").usesAI)
        #expect(DictationMode(key: "plain", name: "Plain", prompt: " \thello\r\n").usesAI)
    }
}
