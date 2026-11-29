import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the language trim inside `GoogleCloudTTSAdapter.languageCode`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Google Cloud language box")
struct GoogleCloudLanguageBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(GoogleCloudLanguageBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(GoogleCloudLanguageBox.blankScalars.count == 5)
        #expect(GoogleCloudLanguageBox.blankScalars.contains(" "))
        #expect(GoogleCloudLanguageBox.blankScalars.contains("\t"))
        #expect(GoogleCloudLanguageBox.blankScalars.contains("\n"))
        #expect(GoogleCloudLanguageBox.blankScalars.contains("\r"))
        #expect(GoogleCloudLanguageBox.blankScalars.contains("\u{00A0}"))
        #expect(!GoogleCloudLanguageBox.blankScalars.contains("\u{200B}"))
        #expect(!GoogleCloudLanguageBox.blankScalars.contains("\u{000B}"))
        #expect(!GoogleCloudLanguageBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedLanguage() {
        #expect(GoogleCloudLanguageBox.trimmedLanguage("\u{200B}") == "\u{200B}")
        #expect(GoogleCloudLanguageBox.trimmedLanguage(" \u{200B} ") == "\u{200B}")
        #expect(GoogleCloudLanguageBox.trimmedLanguage("\t\u{200B}\n") == "\u{200B}")
        #expect(GoogleCloudLanguageBox.trimmedLanguage("\u{200B}en-US") == "\u{200B}en-US")
        #expect(GoogleCloudLanguageBox.trimmedLanguage("en-US\u{200B}") == "en-US\u{200B}")
        #expect(GoogleCloudLanguageBox.trimmedLanguage("en\u{200B}US") == "en\u{200B}US")
        #expect(GoogleCloudLanguageBox.trimmedLanguage(" \t\n\r\u{00A0}") == "")
        #expect(GoogleCloudLanguageBox.trimmedLanguage("") == "")
        #expect(GoogleCloudLanguageBox.trimmedLanguage("\u{000B}en-US") == "\u{000B}en-US")
        #expect(GoogleCloudLanguageBox.trimmedLanguage("\u{3000}en-US") == "\u{3000}en-US")
        #expect(GoogleCloudLanguageBox.trimmedLanguage(" \ten-US\r\n") == "en-US")
        #expect(GoogleCloudLanguageBox.trimmedLanguage("\u{00A0}en-US\u{00A0}") == "en-US")
        #expect(GoogleCloudLanguageBox.trimmedLanguage("en-US") == "en-US")
        #expect(GoogleCloudLanguageBox.trimmedLanguage("\n") == "")
        #expect(GoogleCloudLanguageBox.trimmedLanguage("\r") == "")
        #expect(GoogleCloudLanguageBox.trimmedLanguage("\n\u{200B}\r") == "\u{200B}")
        #expect(GoogleCloudLanguageBox.trimmedLanguage("\n\u{200B}\n") == "\u{200B}")
        #expect(GoogleCloudLanguageBox.trimmedLanguage("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
    }

    @Test func aZeroWidthSpaceStaysInTheLanguageCode() {
        #expect(code("\u{200B}") == "\u{200B}")
        #expect(code(" \u{200B} ") == "\u{200B}")
        #expect(code("\n\u{200B}\n") == "\u{200B}")
        #expect(code("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(code("\u{3000}") == "\u{3000}")
        #expect(code("\t\u{200B}\n") == "\u{200B}")
        #expect(code("\u{200B}en-US") == "\u{200B}en-US")
        #expect(code("en-US\u{200B}") == "en-US\u{200B}")
        #expect(code("en\u{200B}US") == "en\u{200B}US")
        #expect(code("\u{3000}en-US") == "\u{3000}en-US")
        #expect(code("\u{000B}en-US") == "\u{000B}en-US")
        #expect(code("\u{200B}", id: "plain") == "\u{200B}")
        #expect(code(" \ten-US\r\n") == "en-US")
        #expect(code("\u{00A0}en-US\u{00A0}") == "en-US")
        #expect(code("en-US") == "en-US")
        #expect(code("\n") == "en-US")
        #expect(code("\r") == "en-US")
        #expect(code("\u{00A0}") == "en-US")
        #expect(code(" \t\n\r\u{00A0}") == "en-US")
        #expect(code("") == "en-US")
        #expect(code("   ") == "en-US")
        #expect(code("\t") == "en-US")
        #expect(code("\ten-US\t") == "en-US")
        #expect(code(nil) == "en-US")
        #expect(code(nil, id: "plain") == "en-US")
        #expect(code("\n", id: "fr-FR-Wavenet-A") == "fr-FR")
        #expect(requested("\u{200B}") == "\u{200B}")
        #expect(requested(" \u{200B} ") == "\u{200B}")
        #expect(requested("\n\u{200B}\n") == "\u{200B}")
        #expect(requested("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(requested("\u{3000}") == "\u{3000}")
        #expect(requested("\t\u{200B}\n") == "\u{200B}")
        #expect(requested("\u{200B}en-US") == "\u{200B}en-US")
        #expect(requested("en-US\u{200B}") == "en-US\u{200B}")
        #expect(requested("en\u{200B}US") == "en\u{200B}US")
        #expect(requested("\u{3000}en-US") == "\u{3000}en-US")
        #expect(requested("\u{000B}en-US") == "\u{000B}en-US")
        #expect(requested("\u{200B}", id: "plain") == "\u{200B}")
        #expect(requested(" \ten-US\r\n") == "en-US")
        #expect(requested("\u{00A0}en-US\u{00A0}") == "en-US")
        #expect(requested("en-US") == "en-US")
        #expect(requested("\n") == "en-US")
        #expect(requested("\r") == "en-US")
        #expect(requested("\u{00A0}") == "en-US")
        #expect(requested(" \t\n\r\u{00A0}") == "en-US")
        #expect(requested("") == "en-US")
        #expect(requested("   ") == "en-US")
        #expect(requested("\t") == "en-US")
        #expect(requested("\ten-US\t") == "en-US")
        #expect(requested(nil) == "en-US")
        #expect(requested(nil, id: "plain") == "en-US")
        #expect(requested("\n", id: "fr-FR-Wavenet-A") == "fr-FR")
        #expect(voiceName("\u{200B}en-US") == "en-US-Neural2-C")
        #expect(voiceName("en-US") == "en-US-Neural2-C")
    }

    private func code(_ language: String?, id: String = "en-US-Neural2-C") -> String {
        GoogleCloudTTSAdapter.languageCode(for: ProviderVoice(id: id, name: "Neural2 C", language: language))
    }

    private func requested(_ language: String?, id: String = "en-US-Neural2-C") -> String? {
        let credential = ProviderCredential(fields: [ProviderCredentialLocation.account: "abcdefghij"])
        let voice = ProviderVoice(id: id, name: "Neural2 C", language: language)
        guard let body = GoogleCloudTTSAdapter.synthesizeRequest(text: "Hi", voice: voice, credential: credential)?.body,
              let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
              let voiceBody = json["voice"] as? [String: Any] else { return nil }
        return voiceBody["languageCode"] as? String
    }

    private func voiceName(_ language: String?) -> String? {
        let credential = ProviderCredential(fields: [ProviderCredentialLocation.account: "abcdefghij"])
        let voice = ProviderVoice(id: "en-US-Neural2-C", name: "Neural2 C", language: language)
        guard let body = GoogleCloudTTSAdapter.synthesizeRequest(text: "Hi", voice: voice, credential: credential)?.body,
              let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
              let voiceBody = json["voice"] as? [String: Any] else { return nil }
        return voiceBody["name"] as? String
    }
}
