import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays in the replacement trim inside `TranscriptPolish.selfCorrect`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Explicit meant replacement box")
struct ExplicitMeantReplacementBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(ExplicitMeantReplacementBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(ExplicitMeantReplacementBox.blankScalars.count == 5)
        #expect(ExplicitMeantReplacementBox.blankScalars.contains(" "))
        #expect(ExplicitMeantReplacementBox.blankScalars.contains("\t"))
        #expect(ExplicitMeantReplacementBox.blankScalars.contains("\n"))
        #expect(ExplicitMeantReplacementBox.blankScalars.contains("\r"))
        #expect(ExplicitMeantReplacementBox.blankScalars.contains("\u{00A0}"))
        #expect(!ExplicitMeantReplacementBox.blankScalars.contains("\u{200B}"))
        #expect(!ExplicitMeantReplacementBox.blankScalars.contains("\u{000B}"))
        #expect(!ExplicitMeantReplacementBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedReplacement() {
        #expect(ExplicitMeantReplacementBox.trimmedReplacement("\u{200B}") == "\u{200B}")
        #expect(ExplicitMeantReplacementBox.trimmedReplacement(" \u{200B} ") == "\u{200B}")
        #expect(ExplicitMeantReplacementBox.trimmedReplacement("\t\u{200B}\n") == "\u{200B}")
        #expect(ExplicitMeantReplacementBox.trimmedReplacement("\u{200B}Marc") == "\u{200B}Marc")
        #expect(ExplicitMeantReplacementBox.trimmedReplacement("Marc\u{200B}") == "Marc\u{200B}")
        #expect(ExplicitMeantReplacementBox.trimmedReplacement("Ma\u{200B}rc") == "Ma\u{200B}rc")
        #expect(ExplicitMeantReplacementBox.trimmedReplacement(" \t\n\r\u{00A0}") == "")
        #expect(ExplicitMeantReplacementBox.trimmedReplacement("") == "")
        #expect(ExplicitMeantReplacementBox.trimmedReplacement("\u{000B}Marc") == "\u{000B}Marc")
        #expect(ExplicitMeantReplacementBox.trimmedReplacement("\u{3000}Marc") == "\u{3000}Marc")
        #expect(ExplicitMeantReplacementBox.trimmedReplacement(" \tMarc\r\n") == "Marc")
        #expect(ExplicitMeantReplacementBox.trimmedReplacement("\u{00A0}Marc\u{00A0}") == "Marc")
        #expect(ExplicitMeantReplacementBox.trimmedReplacement("Marc") == "Marc")
        #expect(ExplicitMeantReplacementBox.trimmedReplacement("\n") == "")
        #expect(ExplicitMeantReplacementBox.trimmedReplacement("\r") == "")
        #expect(ExplicitMeantReplacementBox.trimmedReplacement("\n\u{200B}\r") == "\u{200B}")
        #expect(ExplicitMeantReplacementBox.trimmedReplacement("\n\u{200B}\n") == "\u{200B}")
        #expect(ExplicitMeantReplacementBox.trimmedReplacement("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(ExplicitMeantReplacementBox.trimmedReplacement("\u{3000}") == "\u{3000}")
        #expect(ExplicitMeantReplacementBox.trimmedReplacement("\u{000B}") == "\u{000B}")
    }

    @Test func aZeroWidthSpaceStaysInTheMeantReplacement() {
        let glued = TranscriptPolish.selfCorrect("Send it to Paul, no, I meant \u{200B}Marc")
        #expect(glued == "Send it to \u{200B}Marc")
        let spaced = TranscriptPolish.selfCorrect("Send it to Paul, no, I meant  \u{200B}Marc ")
        #expect(spaced == "Send it to \u{200B}Marc")
        let trailing = TranscriptPolish.selfCorrect("Send it to Paul, no, I meant Marc\u{200B}")
        #expect(trailing == "Send it to Marc\u{200B}")
        let ideographic = TranscriptPolish.selfCorrect("Send it to Paul, no, I meant \u{3000}Marc")
        #expect(ideographic == "Send it to \u{3000}Marc")
        let vertical = TranscriptPolish.selfCorrect("Send it to Paul, no, I meant \u{000B}Marc")
        #expect(vertical == "Send it to \u{000B}Marc")
        let onlyMark = TranscriptPolish.selfCorrect("Send it to Paul, no, I meant \u{200B}")
        #expect(onlyMark == "Send it to \u{200B}")
        let wrapped = TranscriptPolish.selfCorrect("Send it to Paul, no, I meant \t\u{200B}\r")
        #expect(wrapped == "Send it to \u{200B}")
        let noBreakMark = TranscriptPolish.selfCorrect("Send it to Paul, no, I meant \u{00A0}\u{200B}\u{00A0}")
        #expect(noBreakMark == "Send it to \u{200B}")
        let internalMark = TranscriptPolish.selfCorrect("Send it to Paul, no, I meant Ma\u{200B}rc")
        #expect(internalMark == "Send it to Ma\u{200B}rc")
        let ordinary = TranscriptPolish.selfCorrect("Send it to Paul, no, I meant Marc")
        #expect(ordinary == "Send it to Marc")
        let padded = TranscriptPolish.selfCorrect("Send it to Paul, no, I meant \tMarc\r")
        #expect(padded == "Send it to Marc")
        let noBreak = TranscriptPolish.selfCorrect("Send it to Paul, no, I meant \u{00A0}Marc\u{00A0}")
        #expect(noBreak == "Send it to Marc")
        let period = TranscriptPolish.selfCorrect("Send it to Paul, no, I meant Marc.")
        #expect(period == "Send it to Marc.")
        let blanks = TranscriptPolish.selfCorrect("Send it to Paul, no, I meant \t \u{00A0}")
        #expect(blanks == "Send it to Paul, no, I meant \t \u{00A0}")
        let quoted = TranscriptPolish.selfCorrect("She said \"Paul, no, I meant \u{200B}Marc\".")
        #expect(quoted == "She said \"Paul, no, I meant \u{200B}Marc\".")
        #expect(TranscriptPolish.prepareForInsert("Send it to Paul, no, I meant Marc.") == "Send it to Marc.")

        let known = DictationVocabularyPrompt.merged(Vocabulary(words: ["\u{200B}Zeus"]))
        #expect(known.words.first == "\u{200B}Zeus")
        #expect(known.words.contains("Zeus"))
        #expect(DictationVocabularyPrompt.whisperPrompt(terms: ["\u{200B}"]) == "Names: \u{200B}.")
        #expect(DictationVocabularyPrompt.whisperPrompt(terms: ["Zeus"]) == "Names: Zeus.")
        #expect(DictationVocabularyPrompt.cloudKeywords(["\u{200B}"]) == ["\u{200B}"])
        #expect(TranscriptPolish.tidy("\u{200B}") == "\u{200B}")
        #expect(TranscriptPolish.tidy("  hello  ") == "Hello")
        #expect(TranscriptPolish.dropLeadingSpeechFillers("\u{200B}") == "\u{200B}")
        #expect(Vocabulary(words: ["\u{200B}"]).hints == ["\u{200B}"])
        #expect(DictationMode(key: "plain", name: "Plain", prompt: "\u{200B}").usesAI == true)
        #expect(DictationFallback.decide(chosen: .apple, outcome: .text("\u{200B}"), live: "") == .nothing)
        #expect(DictationFallback.decide(chosen: .apple, outcome: .text("Zeus"), live: "") == .keep("Zeus"))
        #expect(WhisperKitCLI.clean("\u{200B}") == "\u{200B}")
    }
}
