import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays in the clause trim inside `TranscriptPolish.selfCorrect`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Explicit meant clause box")
struct ExplicitMeantClauseBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(ExplicitMeantClauseBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(ExplicitMeantClauseBox.blankScalars.count == 5)
        #expect(ExplicitMeantClauseBox.blankScalars.contains(" "))
        #expect(ExplicitMeantClauseBox.blankScalars.contains("\t"))
        #expect(ExplicitMeantClauseBox.blankScalars.contains("\n"))
        #expect(ExplicitMeantClauseBox.blankScalars.contains("\r"))
        #expect(ExplicitMeantClauseBox.blankScalars.contains("\u{00A0}"))
        #expect(!ExplicitMeantClauseBox.blankScalars.contains("\u{200B}"))
        #expect(!ExplicitMeantClauseBox.blankScalars.contains("\u{000B}"))
        #expect(!ExplicitMeantClauseBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedClause() {
        #expect(ExplicitMeantClauseBox.trimmedClause("\u{200B}") == "\u{200B}")
        #expect(ExplicitMeantClauseBox.trimmedClause(" \u{200B} ") == "\u{200B}")
        #expect(ExplicitMeantClauseBox.trimmedClause("\t\u{200B}\n") == "\u{200B}")
        #expect(ExplicitMeantClauseBox.trimmedClause("\u{200B}Send") == "\u{200B}Send")
        #expect(ExplicitMeantClauseBox.trimmedClause("Send\u{200B}") == "Send\u{200B}")
        #expect(ExplicitMeantClauseBox.trimmedClause("Se\u{200B}nd") == "Se\u{200B}nd")
        #expect(ExplicitMeantClauseBox.trimmedClause(" \t\n\r\u{00A0}") == "")
        #expect(ExplicitMeantClauseBox.trimmedClause("") == "")
        #expect(ExplicitMeantClauseBox.trimmedClause("\u{000B}Send") == "\u{000B}Send")
        #expect(ExplicitMeantClauseBox.trimmedClause("\u{3000}Send") == "\u{3000}Send")
        #expect(ExplicitMeantClauseBox.trimmedClause(" \tSend\r\n") == "Send")
        #expect(ExplicitMeantClauseBox.trimmedClause("\u{00A0}Send\u{00A0}") == "Send")
        #expect(ExplicitMeantClauseBox.trimmedClause("Send") == "Send")
        #expect(ExplicitMeantClauseBox.trimmedClause("\n") == "")
        #expect(ExplicitMeantClauseBox.trimmedClause("\r") == "")
        #expect(ExplicitMeantClauseBox.trimmedClause("\n\u{200B}\r") == "\u{200B}")
        #expect(ExplicitMeantClauseBox.trimmedClause("\n\u{200B}\n") == "\u{200B}")
        #expect(ExplicitMeantClauseBox.trimmedClause("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(ExplicitMeantClauseBox.trimmedClause("\u{3000}") == "\u{3000}")
        #expect(ExplicitMeantClauseBox.trimmedClause("\u{000B}") == "\u{000B}")
    }

    @Test func aZeroWidthSpaceStaysInTheMeantClause() {
        let leading = TranscriptPolish.selfCorrect("\u{200B}Send it to Paul, no, I meant send it to Marc")
        #expect(leading == "\u{200B}Send it to send it to Marc")
        let spaced = TranscriptPolish.selfCorrect(" \u{200B}Send it to Paul, no, I meant send it to Marc")
        #expect(spaced == " \u{200B}Send it to send it to Marc")
        let second = TranscriptPolish.selfCorrect("Send it\u{200B} Paul, no, I meant send it to Marc")
        #expect(second == "Send it\u{200B} send it to Marc")
        let tabbed = TranscriptPolish.selfCorrect("\t\u{200B}Send it to Paul, no, I meant send it to Marc")
        #expect(tabbed == "\t\u{200B}Send it to send it to Marc")
        let ideographic = TranscriptPolish.selfCorrect("\u{3000}Send it to Paul, no, I meant send it to Marc")
        #expect(ideographic == "\u{3000}Send it to Marc")
        let vertical = TranscriptPolish.selfCorrect("\u{000B}Send it to Paul, no, I meant send it to Marc")
        #expect(vertical == "\u{000B}Send it to Marc")
        let onlyMark = TranscriptPolish.selfCorrect("\u{200B} Paul, no, I meant Marc")
        #expect(onlyMark == "\u{200B} Marc")
        let internalMark = TranscriptPolish.selfCorrect("Se\u{200B}nd it to Paul, no, I meant send it to Marc")
        #expect(internalMark == "Se\u{200B}nd it to send it to Marc")
        let ordinary = TranscriptPolish.selfCorrect("Send it to Paul, no, I meant send it to Marc")
        #expect(ordinary == "Send it to Marc")
        let padded = TranscriptPolish.selfCorrect(" \tSend it to Paul, no, I meant send it to Marc")
        #expect(padded == " \tSend it to Marc")
        let noBreak = TranscriptPolish.selfCorrect("\u{00A0}Send it to Paul, no, I meant send it to Marc")
        #expect(noBreak == "\u{00A0}Send it to Marc")
        let period = TranscriptPolish.selfCorrect("Send it to Paul, no, I meant send it to Marc.")
        #expect(period == "Send it to Marc.")
        let replacementMark = TranscriptPolish.selfCorrect("Send it to Paul, no, I meant \u{200B}Marc")
        #expect(replacementMark == "Send it to \u{200B}Marc")
        let blanks = TranscriptPolish.selfCorrect("Send it to Paul, no, I meant \t \u{00A0}")
        #expect(blanks == "Send it to Paul, no, I meant \t \u{00A0}")
        let quoted = TranscriptPolish.selfCorrect("She said \"Send it to Paul, no, I meant send it to Marc\".")
        #expect(quoted == "She said \"Send it to Paul, no, I meant send it to Marc\".")
        #expect(TranscriptPolish.prepareForInsert("Send it to Paul, no, I meant send it to Marc.") == "Send it to Marc.")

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
