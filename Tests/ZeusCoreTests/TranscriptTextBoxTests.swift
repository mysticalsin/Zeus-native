import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the transcript trim inside `TranscriptionRouter.transcribe`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Transcript text box")
struct TranscriptTextBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(TranscriptTextBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(TranscriptTextBox.blankScalars.count == 5)
        #expect(TranscriptTextBox.blankScalars.contains(" "))
        #expect(TranscriptTextBox.blankScalars.contains("\t"))
        #expect(TranscriptTextBox.blankScalars.contains("\n"))
        #expect(TranscriptTextBox.blankScalars.contains("\r"))
        #expect(TranscriptTextBox.blankScalars.contains("\u{00A0}"))
        #expect(!TranscriptTextBox.blankScalars.contains("\u{200B}"))
        #expect(!TranscriptTextBox.blankScalars.contains("\u{000B}"))
        #expect(!TranscriptTextBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedText() {
        #expect(TranscriptTextBox.trimmedText("\u{200B}") == "\u{200B}")
        #expect(TranscriptTextBox.trimmedText(" \u{200B} ") == "\u{200B}")
        #expect(TranscriptTextBox.trimmedText("\t\u{200B}\n") == "\u{200B}")
        #expect(TranscriptTextBox.trimmedText("\u{200B}hello") == "\u{200B}hello")
        #expect(TranscriptTextBox.trimmedText("hello\u{200B}") == "hello\u{200B}")
        #expect(TranscriptTextBox.trimmedText("k\u{200B}ey") == "k\u{200B}ey")
        #expect(TranscriptTextBox.trimmedText(" \t\n\r\u{00A0}") == "")
        #expect(TranscriptTextBox.trimmedText("") == "")
        #expect(TranscriptTextBox.trimmedText("\u{000B}hello") == "\u{000B}hello")
        #expect(TranscriptTextBox.trimmedText("\u{3000}hello") == "\u{3000}hello")
        #expect(TranscriptTextBox.trimmedText(" \thello\r\n") == "hello")
        #expect(TranscriptTextBox.trimmedText("\u{00A0}hello\u{00A0}") == "hello")
        #expect(TranscriptTextBox.trimmedText("hello") == "hello")
        #expect(TranscriptTextBox.trimmedText("\n") == "")
        #expect(TranscriptTextBox.trimmedText("\r") == "")
        #expect(TranscriptTextBox.trimmedText("\n\u{200B}\r") == "\u{200B}")
    }

    @Test func aZeroWidthSpaceStaysInTheRouterTranscript() async throws {
        #expect(try await heard("hello\u{200B}") == "hello\u{200B}")
        #expect(try await heard("\u{200B}hello") == "\u{200B}hello")
        #expect(try await heard("hello\u{3000}") == "hello\u{3000}")
        #expect(try await heard("hello\u{000B}") == "hello\u{000B}")
        #expect(try await heard("hello\n\u{200B}\r") == "hello\n\u{200B}")
        #expect(try await heard("hello\n") == "hello")
        #expect(try await heard("hello\r") == "hello")
        #expect(try await heard("\u{00A0}hello\u{00A0}") == "hello")
        #expect(try await heard("  \thello\r\n") == "hello")
        #expect(try await heard("k\u{200B}ey") == "k\u{200B}ey")
        #expect(try await heard("\u{200B}") == "\u{200B}")
        #expect(try await heard("  local words \n") == "local words")
        #expect(try await heard(" \t\n\r\u{00A0}") == "")
    }
}

private struct StubEngine: TranscriptionEngine {
    let text: String
    var kind: TranscriptionEngineKind { .parakeet }
    func availability() async -> EngineAvailability { .ready }
    func prepare(progress: (@Sendable (Double) -> Void)?) async throws {}
    func transcribe(samples: [Float], hints: [String], language: String?) async throws -> String { text }
}

private func heard(_ text: String) async throws -> String {
    let router = TranscriptionRouter(engines: [StubEngine(text: text)])
    return try await router.transcribe(samples: [0], preferred: .parakeet).text
}
