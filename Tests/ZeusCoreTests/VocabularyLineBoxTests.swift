import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the line trim inside `Vocabulary.parse`.
/// These tests name the blanks. Linux `CharacterSet.whitespaces` treats U+200B as blank.
@Suite("Vocabulary line box")
struct VocabularyLineBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(VocabularyLineBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(VocabularyLineBox.blankScalars.count == 5)
        #expect(VocabularyLineBox.blankScalars.contains(" "))
        #expect(VocabularyLineBox.blankScalars.contains("\t"))
        #expect(VocabularyLineBox.blankScalars.contains("\n"))
        #expect(VocabularyLineBox.blankScalars.contains("\r"))
        #expect(VocabularyLineBox.blankScalars.contains("\u{00A0}"))
        #expect(!VocabularyLineBox.blankScalars.contains("\u{200B}"))
        #expect(!VocabularyLineBox.blankScalars.contains("\u{000B}"))
        #expect(!VocabularyLineBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedLine() {
        #expect(VocabularyLineBox.trimmedLine("\u{200B}") == "\u{200B}")
        #expect(VocabularyLineBox.trimmedLine(" \u{200B} ") == "\u{200B}")
        #expect(VocabularyLineBox.trimmedLine("\t\u{200B}\n") == "\u{200B}")
        #expect(VocabularyLineBox.trimmedLine("\u{200B}zeus") == "\u{200B}zeus")
        #expect(VocabularyLineBox.trimmedLine("zeus\u{200B}") == "zeus\u{200B}")
        #expect(VocabularyLineBox.trimmedLine("ze\u{200B}us") == "ze\u{200B}us")
        #expect(VocabularyLineBox.trimmedLine(" \t\n\r\u{00A0}") == "")
        #expect(VocabularyLineBox.trimmedLine("") == "")
        #expect(VocabularyLineBox.trimmedLine("\u{000B}zeus") == "\u{000B}zeus")
        #expect(VocabularyLineBox.trimmedLine("\u{3000}zeus") == "\u{3000}zeus")
        #expect(VocabularyLineBox.trimmedLine(" \tzeus\r\n") == "zeus")
        #expect(VocabularyLineBox.trimmedLine("\u{00A0}zeus\u{00A0}") == "zeus")
        #expect(VocabularyLineBox.trimmedLine("zeus") == "zeus")
        #expect(VocabularyLineBox.trimmedLine("\n") == "")
        #expect(VocabularyLineBox.trimmedLine("\r") == "")
        #expect(VocabularyLineBox.trimmedLine("\n\u{200B}\r") == "\u{200B}")
        #expect(VocabularyLineBox.trimmedLine("\n\u{200B}\n") == "\u{200B}")
        #expect(VocabularyLineBox.trimmedLine("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(VocabularyLineBox.trimmedLine("\u{3000}") == "\u{3000}")
        #expect(VocabularyLineBox.trimmedLine("\u{000B}") == "\u{000B}")
    }

    @Test func aZeroWidthSpaceStaysOnTheParsedLine() {
        #expect(Vocabulary.parse("\u{200B}").words == ["\u{200B}"])
        #expect(Vocabulary.parse(" \u{200B} ").words == ["\u{200B}"])
        #expect(Vocabulary.parse("\t\u{200B}\n").words == ["\u{200B}"])
        #expect(Vocabulary.parse("\u{200B}zeus").words == ["\u{200B}zeus"])
        #expect(Vocabulary.parse("zeus\u{200B}").words == ["zeus\u{200B}"])
        #expect(Vocabulary.parse("ze\u{200B}us").words == ["ze\u{200B}us"])
        #expect(Vocabulary.parse("\u{3000}zeus").words == ["\u{3000}zeus"])
        #expect(Vocabulary.parse("\u{000B}zeus").words == ["zeus"])
        #expect(Vocabulary.parse("\u{3000}").words == ["\u{3000}"])
        #expect(Vocabulary.parse("\u{000B}").words == [])
        #expect(Vocabulary.parse("\u{200B}# note").words == ["\u{200B}# note"])
        #expect(Vocabulary.parse(" \tzeus\r\n").words == ["zeus"])
        #expect(Vocabulary.parse("\u{00A0}zeus\u{00A0}").words == ["zeus"])
        #expect(Vocabulary.parse("zeus").words == ["zeus"])
        #expect(Vocabulary.parse("  zeus  ").words == ["zeus"])
        #expect(Vocabulary.parse("\nzeus\n").words == ["zeus"])
        #expect(Vocabulary.parse("\rzeus\r").words == ["zeus"])
        #expect(Vocabulary.parse("\tzeus\t").words == ["zeus"])
        #expect(Vocabulary.parse("").words == [])
        #expect(Vocabulary.parse("   ").words == [])
        #expect(Vocabulary.parse("\t").words == [])
        #expect(Vocabulary.parse("\n").words == [])
        #expect(Vocabulary.parse("\r").words == [])
        #expect(Vocabulary.parse("\u{00A0}").words == [])
        #expect(Vocabulary.parse(" \t\n\r\u{00A0}").words == [])
        #expect(Vocabulary.parse("# hidden").words == [])
        #expect(Vocabulary.parse("  # hidden").words == [])
        #expect(Vocabulary.parse("\u{00A0}# hidden").words == [])
        #expect(Vocabulary.parse("\u{200B}zeus -> app").replacements.map(\.original) == ["\u{200B}zeus"])
        #expect(Vocabulary.parse("zeus -> \u{200B}app").replacements.map(\.with) == ["app"])
        let arrow = Vocabulary.parse("  zeus  ->  app  ")
        #expect(arrow.replacements.map(\.original) == ["zeus"])
        #expect(arrow.replacements.map(\.with) == ["app"])
        #expect(arrow.words == [])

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
