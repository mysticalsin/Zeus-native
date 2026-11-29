import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the names-prefix trim inside `WhisperPromptRecovery`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Names prefix box")
struct NamesPrefixBoxTests {
    private let prompt = "Names: Zeus, Parakeet, WhisperKit, São Paulo."
    private let recital = "Names: Zeus, Parakeet, WhisperKit, São Paulo."

    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(NamesPrefixBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(NamesPrefixBox.blankScalars.count == 5)
        #expect(NamesPrefixBox.blankScalars.contains(" "))
        #expect(NamesPrefixBox.blankScalars.contains("\t"))
        #expect(NamesPrefixBox.blankScalars.contains("\n"))
        #expect(NamesPrefixBox.blankScalars.contains("\r"))
        #expect(NamesPrefixBox.blankScalars.contains("\u{00A0}"))
        #expect(!NamesPrefixBox.blankScalars.contains("\u{200B}"))
        #expect(!NamesPrefixBox.blankScalars.contains("\u{000B}"))
        #expect(!NamesPrefixBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedText() {
        #expect(NamesPrefixBox.trimmedText("\u{200B}") == "\u{200B}")
        #expect(NamesPrefixBox.trimmedText(" \u{200B} ") == "\u{200B}")
        #expect(NamesPrefixBox.trimmedText("\t\u{200B}\n") == "\u{200B}")
        #expect(NamesPrefixBox.trimmedText("\u{200B}hello") == "\u{200B}hello")
        #expect(NamesPrefixBox.trimmedText("hello\u{200B}") == "hello\u{200B}")
        #expect(NamesPrefixBox.trimmedText("k\u{200B}ey") == "k\u{200B}ey")
        #expect(NamesPrefixBox.trimmedText(" \t\n\r\u{00A0}") == "")
        #expect(NamesPrefixBox.trimmedText("") == "")
        #expect(NamesPrefixBox.trimmedText("\u{000B}hello") == "\u{000B}hello")
        #expect(NamesPrefixBox.trimmedText("\u{3000}hello") == "\u{3000}hello")
        #expect(NamesPrefixBox.trimmedText(" \thello\r\n") == "hello")
        #expect(NamesPrefixBox.trimmedText("\u{00A0}hello\u{00A0}") == "hello")
        #expect(NamesPrefixBox.trimmedText("hello") == "hello")
        #expect(NamesPrefixBox.trimmedText("\n") == "")
        #expect(NamesPrefixBox.trimmedText("\r") == "")
        #expect(NamesPrefixBox.trimmedText("\n\u{200B}\r") == "\u{200B}")
    }

    @Test func aZeroWidthSpaceBeforeNamesSkipsTheRetry() async throws {
        #expect(!WhisperPromptRecovery.shouldRetry("\u{200B}" + recital, sentPrompt: prompt))
        #expect(!WhisperPromptRecovery.shouldRetry("\u{3000}" + recital, sentPrompt: prompt))
        #expect(!WhisperPromptRecovery.shouldRetry("\u{000B}" + recital, sentPrompt: prompt))
        #expect(WhisperPromptRecovery.shouldRetry("\n" + recital, sentPrompt: prompt))
        #expect(WhisperPromptRecovery.shouldRetry("\u{00A0}" + recital, sentPrompt: prompt))
        #expect(WhisperPromptRecovery.shouldRetry(" \t" + recital, sentPrompt: prompt))
        #expect(WhisperPromptRecovery.shouldRetry(" \t\n\r\u{00A0}" + recital + "\u{00A0}", sentPrompt: prompt))
        #expect(WhisperPromptRecovery.shouldRetry(recital + "\u{200B}", sentPrompt: prompt))
        #expect(WhisperPromptRecovery.shouldRetry("\u{200B}Zeus, Parakeet, WhisperKit, São Paulo.", sentPrompt: prompt))
        #expect(!WhisperPromptRecovery.shouldRetry("\u{200B}", sentPrompt: prompt))
        #expect(!WhisperPromptRecovery.shouldRetry(" \t\n\r\u{00A0}", sentPrompt: prompt))
        let kept = "\u{200B}" + recital
        let decoder = PromptNamesDecoder([.success(kept), .success("should not run")])
        let result = try await WhisperPromptRecovery.transcribe(sentPrompt: prompt) { try await decoder.decode($0) }
        #expect(result == kept)
        #expect(await decoder.attempts.count == 1)
        let wide = "\u{3000}" + recital
        let wideDecoder = PromptNamesDecoder([.success(wide), .success("should not run")])
        let wideResult = try await WhisperPromptRecovery.transcribe(sentPrompt: prompt) { try await wideDecoder.decode($0) }
        #expect(wideResult == wide)
        #expect(await wideDecoder.attempts.count == 1)
        let vertical = "\u{000B}" + recital
        let verticalDecoder = PromptNamesDecoder([.success(vertical), .success("should not run")])
        let verticalResult = try await WhisperPromptRecovery.transcribe(sentPrompt: prompt) { try await verticalDecoder.decode($0) }
        #expect(verticalResult == vertical)
        #expect(await verticalDecoder.attempts.count == 1)
        let newline = "\n" + recital
        let newlineDecoder = PromptNamesDecoder([.success(newline), .success("Send it tomorrow.")])
        let newlineResult = try await WhisperPromptRecovery.transcribe(sentPrompt: prompt) { try await newlineDecoder.decode($0) }
        #expect(newlineResult == "Send it tomorrow.")
        #expect(await newlineDecoder.attempts.count == 2)
    }
}

private actor PromptNamesDecoder {
    var results: [Result<String, Error>]
    private(set) var attempts: [WhisperPromptRecovery.Attempt] = []
    init(_ results: [Result<String, Error>]) { self.results = results }
    func decode(_ attempt: WhisperPromptRecovery.Attempt) throws -> String {
        attempts.append(attempt)
        return try results.removeFirst().get()
    }
}
