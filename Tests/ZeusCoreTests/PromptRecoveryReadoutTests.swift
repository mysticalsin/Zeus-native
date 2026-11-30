import Testing
@testable import ZeusCore

@Suite("Prompt recovery readout")
struct PromptRecoveryReadoutTests {
    private let prompt = "Names: Zeus, Parakeet, WhisperKit, São Paulo."

    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(PromptRecoveryReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(PromptRecoveryReadout.blankScalars.count == 5)
        #expect(PromptRecoveryReadout.blankScalars.contains(" "))
        #expect(PromptRecoveryReadout.blankScalars.contains("\t"))
        #expect(PromptRecoveryReadout.blankScalars.contains("\n"))
        #expect(PromptRecoveryReadout.blankScalars.contains("\r"))
        #expect(PromptRecoveryReadout.blankScalars.contains("\u{00A0}"))
        #expect(!PromptRecoveryReadout.blankScalars.contains("\u{200B}"))
        #expect(!PromptRecoveryReadout.blankScalars.contains("\u{000B}"))
        #expect(!PromptRecoveryReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(PromptRecoveryReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(PromptRecoveryReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(PromptRecoveryReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(PromptRecoveryReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(PromptRecoveryReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(PromptRecoveryReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(PromptRecoveryReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(PromptRecoveryReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(PromptRecoveryReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(PromptRecoveryReadout.trimmedNote("a\nb") == "a\nb")
        #expect(PromptRecoveryReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(PromptRecoveryReadout.trimmedNote("") == "")
        #expect(PromptRecoveryReadout.trimmedNote(" lid ") == "lid")
        #expect(PromptRecoveryReadout.trimmedNote("\u{00A0}lid\u{00A0}") == "lid")
    }

    @Test func anEmptyTranscriptStaysQuietAndThePromptIsNotRead() {
        #expect(PromptRecoveryReadout.title(text: "", sentPrompt: prompt, note: "Secret") == "")
        #expect(PromptRecoveryReadout.title(text: " \t\n\r\u{00A0}", sentPrompt: "Secret Names", note: "Secret") == "")
        #expect(PromptRecoveryReadout.title(text: "\n\r", sentPrompt: prompt, note: "\u{200B}") == "")
        #expect(WhisperPromptRecovery.recoveryReadout(text: "", sentPrompt: prompt, note: "Parakeet") == "")
        let quiet = PromptRecoveryReadout.title(text: " \u{00A0} ", sentPrompt: "Secret Parakeet", note: "")
        #expect(quiet == "")
        #expect(!quiet.contains("Secret"))
        #expect(!quiet.contains("Parakeet"))
    }

    @Test func ordinarySpeechSpeaksKeptAndDoesNotReadThePrompt() {
        #expect(PromptRecoveryReadout.title(text: "Zeus", sentPrompt: prompt, note: "") == "Kept")
        #expect(PromptRecoveryReadout.title(text: "Please send the Zeus notes.", sentPrompt: prompt, note: "") == "Kept")
        #expect(PromptRecoveryReadout.title(text: "Zeus", sentPrompt: prompt, note: " \t\n\r\u{00A0}") == "Kept")
        #expect(PromptRecoveryReadout.title(text: " \tZeus\n", sentPrompt: prompt, note: "") == "Kept")
        let kept = PromptRecoveryReadout.title(text: "Zeus", sentPrompt: prompt, note: "lid")
        #expect(kept == "Kept lid")
        #expect(!kept.contains("Parakeet"))
        #expect(WhisperPromptRecovery.recoveryReadout(text: "Please send the Zeus notes.", sentPrompt: prompt) == "Kept")
    }

    @Test func aRecitalOrALoopSpeaksRetryAndANoteKeepsTheThreeScalars() {
        #expect(PromptRecoveryReadout.title(text: "Zeus, Parakeet, WhisperKit, São Paulo.", sentPrompt: prompt, note: "") == "Retry")
        #expect(PromptRecoveryReadout.title(text: "WhisperKit WhisperKit WhisperKit", sentPrompt: prompt, note: "") == "Retry")
        #expect(PromptRecoveryReadout.title(text: "Zeus, Parakeet, WhisperKit, São Paulo.", sentPrompt: prompt, note: " \t\n\r\u{00A0}") == "Retry")
        #expect(PromptRecoveryReadout.title(text: "WhisperKit WhisperKit WhisperKit", sentPrompt: prompt, note: "\u{200B}") == "Retry \u{200B}")
        #expect(PromptRecoveryReadout.title(text: "Zeus, Parakeet, WhisperKit, São Paulo.", sentPrompt: prompt, note: " \u{200B} ") == "Retry \u{200B}")
        #expect(PromptRecoveryReadout.title(text: "WhisperKit WhisperKit WhisperKit", sentPrompt: prompt, note: "\u{000B}") == "Retry \u{000B}")
        #expect(PromptRecoveryReadout.title(text: "Zeus, Parakeet, WhisperKit, São Paulo.", sentPrompt: prompt, note: "\u{3000}") == "Retry \u{3000}")
        let spoken = WhisperPromptRecovery.recoveryReadout(text: "WhisperKit WhisperKit WhisperKit", sentPrompt: prompt, note: "\t\u{200B}\n")
        #expect(spoken == "Retry \u{200B}")
        #expect(!spoken.contains("Parakeet"))
        #expect(!spoken.contains("WhisperKit"))
    }

    @Test func aMarkedTranscriptStaysKeptAndTheMarksStay() {
        #expect(PromptRecoveryReadout.title(text: "\u{200B}", sentPrompt: prompt, note: "") == "Kept")
        #expect(PromptRecoveryReadout.title(text: "\u{000B}Zeus", sentPrompt: prompt, note: "") == "Kept")
        #expect(PromptRecoveryReadout.title(text: "\u{3000}", sentPrompt: prompt, note: "") == "Kept")
        #expect(PromptRecoveryReadout.title(text: "Zeus", sentPrompt: prompt, note: "\n\u{200B}\r") == "Kept \u{200B}")
        #expect(PromptRecoveryReadout.title(text: "Zeus", sentPrompt: prompt, note: "\u{00A0}\u{3000}\u{00A0}") == "Kept \u{3000}")
        #expect(WhisperPromptRecovery.recoveryReadout(text: "\u{200B}Zeus", sentPrompt: prompt, note: "\u{000B}") == "Kept \u{000B}")
    }
}
