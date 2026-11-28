import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the voice-id trim inside `ElevenLabsTTSAdapter.pathComponent`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("ElevenLabs voice path box")
struct ElevenLabsVoicePathBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(ElevenLabsVoicePathBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(ElevenLabsVoicePathBox.blankScalars.count == 5)
        #expect(ElevenLabsVoicePathBox.blankScalars.contains(" "))
        #expect(ElevenLabsVoicePathBox.blankScalars.contains("\t"))
        #expect(ElevenLabsVoicePathBox.blankScalars.contains("\n"))
        #expect(ElevenLabsVoicePathBox.blankScalars.contains("\r"))
        #expect(ElevenLabsVoicePathBox.blankScalars.contains("\u{00A0}"))
        #expect(!ElevenLabsVoicePathBox.blankScalars.contains("\u{200B}"))
        #expect(!ElevenLabsVoicePathBox.blankScalars.contains("\u{000B}"))
        #expect(!ElevenLabsVoicePathBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedVoiceID() {
        #expect(ElevenLabsVoicePathBox.trimmedVoiceID("\u{200B}") == "\u{200B}")
        #expect(ElevenLabsVoicePathBox.trimmedVoiceID(" \u{200B} ") == "\u{200B}")
        #expect(ElevenLabsVoicePathBox.trimmedVoiceID("\t\u{200B}\n") == "\u{200B}")
        #expect(ElevenLabsVoicePathBox.trimmedVoiceID("\u{200B}Rachel") == "\u{200B}Rachel")
        #expect(ElevenLabsVoicePathBox.trimmedVoiceID("Rachel\u{200B}") == "Rachel\u{200B}")
        #expect(ElevenLabsVoicePathBox.trimmedVoiceID("R\u{200B}a") == "R\u{200B}a")
        #expect(ElevenLabsVoicePathBox.trimmedVoiceID(" \t\n\r\u{00A0}") == "")
        #expect(ElevenLabsVoicePathBox.trimmedVoiceID("") == "")
        #expect(ElevenLabsVoicePathBox.trimmedVoiceID("\u{000B}Rachel") == "\u{000B}Rachel")
        #expect(ElevenLabsVoicePathBox.trimmedVoiceID("\u{3000}Rachel") == "\u{3000}Rachel")
        #expect(ElevenLabsVoicePathBox.trimmedVoiceID(" \tRachel\r\n") == "Rachel")
        #expect(ElevenLabsVoicePathBox.trimmedVoiceID("\u{00A0}Rachel\u{00A0}") == "Rachel")
        #expect(ElevenLabsVoicePathBox.trimmedVoiceID("Rachel") == "Rachel")
        #expect(ElevenLabsVoicePathBox.trimmedVoiceID("\n") == "")
        #expect(ElevenLabsVoicePathBox.trimmedVoiceID("\r") == "")
        #expect(ElevenLabsVoicePathBox.trimmedVoiceID("\n\u{200B}\r") == "\u{200B}")
        #expect(ElevenLabsVoicePathBox.trimmedVoiceID("\n\u{200B}\n") == "\u{200B}")
        #expect(ElevenLabsVoicePathBox.trimmedVoiceID("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
    }

    @Test func aZeroWidthSpaceStaysOutOfTheVoicePath() {
        #expect(component("\u{200B}") == nil)
        #expect(component(" \u{200B} ") == nil)
        #expect(component("\n\u{200B}\n") == nil)
        #expect(component("\u{00A0}\u{200B}\u{00A0}") == nil)
        #expect(component("\u{3000}") == nil)
        #expect(component("\t\u{200B}\n") == nil)
        #expect(component("\u{200B}Rachel") == nil)
        #expect(component("Rachel\u{200B}") == nil)
        #expect(component("R\u{200B}a") == nil)
        #expect(component("\u{3000}Rachel") == nil)
        #expect(component("\u{000B}Rachel") == nil)
        #expect(component(" \tRachel\r\n") == "Rachel")
        #expect(component("\u{00A0}Rachel\u{00A0}") == "Rachel")
        #expect(component("Rachel") == "Rachel")
        #expect(component("\n") == nil)
        #expect(component("\r") == nil)
        #expect(component("\u{00A0}") == nil)
        #expect(component(" \t\n\r\u{00A0}") == nil)
        #expect(component("") == nil)
        #expect(component("   ") == nil)
        #expect(component("\t") == nil)
        #expect(component("\tRachel\t") == "Rachel")
        #expect(component("Rachel/x") == nil)
        #expect(component("..") == nil)
        #expect(component("R\\x") == nil)
        #expect(requestPath("\u{200B}") == nil)
        #expect(requestPath(" \u{200B} ") == nil)
        #expect(requestPath("\n\u{200B}\n") == nil)
        #expect(requestPath("\u{00A0}\u{200B}\u{00A0}") == nil)
        #expect(requestPath("\u{3000}") == nil)
        #expect(requestPath("\t\u{200B}\n") == nil)
        #expect(requestPath("\u{200B}Rachel") == nil)
        #expect(requestPath("Rachel\u{200B}") == nil)
        #expect(requestPath("R\u{200B}a") == nil)
        #expect(requestPath("\u{3000}Rachel") == nil)
        #expect(requestPath("\u{000B}Rachel") == nil)
        #expect(requestPath(" \tRachel\r\n") == "/v1/text-to-speech/Rachel/stream")
        #expect(requestPath("\u{00A0}Rachel\u{00A0}") == "/v1/text-to-speech/Rachel/stream")
        #expect(requestPath("Rachel") == "/v1/text-to-speech/Rachel/stream")
        #expect(requestPath("\n") == nil)
        #expect(requestPath("\r") == nil)
        #expect(requestPath("\u{00A0}") == nil)
        #expect(requestPath(" \t\n\r\u{00A0}") == nil)
        #expect(requestPath("") == nil)
        #expect(requestPath("   ") == nil)
        #expect(requestPath("\t") == nil)
        #expect(requestPath("\tRachel\t") == "/v1/text-to-speech/Rachel/stream")
        #expect(requestPath("Rachel/x") == nil)
        #expect(requestPath("..") == nil)
        #expect(requestPath("https://example.com") == nil)
    }

    private func component(_ voiceID: String) -> String? {
        ElevenLabsTTSAdapter.pathComponent(voiceID)
    }

    private func requestPath(_ voiceID: String) -> String? {
        let credential = ProviderCredential(fields: [ProviderCredentialLocation.account: "abcdefghij"])
        return ElevenLabsTTSAdapter.streamRequest(text: "Hi", voiceID: voiceID, credential: credential)?.url.path
    }
}
