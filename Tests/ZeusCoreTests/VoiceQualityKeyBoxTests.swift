import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the key trim inside `VoiceQualityKeyGate.accepted`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Voice quality key box")
struct VoiceQualityKeyBoxTests {
    private let voice = "EXAVITQu4vr4xnSDxMaL"
    private let googleVoice = "en-US-Neural2-D"

    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(VoiceQualityKeyBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(VoiceQualityKeyBox.blankScalars.count == 5)
        #expect(VoiceQualityKeyBox.blankScalars.contains(" "))
        #expect(VoiceQualityKeyBox.blankScalars.contains("\t"))
        #expect(VoiceQualityKeyBox.blankScalars.contains("\n"))
        #expect(VoiceQualityKeyBox.blankScalars.contains("\r"))
        #expect(VoiceQualityKeyBox.blankScalars.contains("\u{00A0}"))
        #expect(!VoiceQualityKeyBox.blankScalars.contains("\u{200B}"))
        #expect(!VoiceQualityKeyBox.blankScalars.contains("\u{000B}"))
        #expect(!VoiceQualityKeyBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedKey() {
        #expect(VoiceQualityKeyBox.trimmedKey("\u{200B}") == "\u{200B}")
        #expect(VoiceQualityKeyBox.trimmedKey(" \u{200B} ") == "\u{200B}")
        #expect(VoiceQualityKeyBox.trimmedKey("\t\u{200B}\n") == "\u{200B}")
        #expect(VoiceQualityKeyBox.trimmedKey("\u{200B}12345678") == "\u{200B}12345678")
        #expect(VoiceQualityKeyBox.trimmedKey("12345678\u{200B}") == "12345678\u{200B}")
        #expect(VoiceQualityKeyBox.trimmedKey("1234\u{200B}5678") == "1234\u{200B}5678")
        #expect(VoiceQualityKeyBox.trimmedKey(" \t\n\r\u{00A0}") == "")
        #expect(VoiceQualityKeyBox.trimmedKey("") == "")
        #expect(VoiceQualityKeyBox.trimmedKey("\u{000B}12345678") == "\u{000B}12345678")
        #expect(VoiceQualityKeyBox.trimmedKey("\u{3000}12345678") == "\u{3000}12345678")
        #expect(VoiceQualityKeyBox.trimmedKey(" \t12345678\r\n") == "12345678")
        #expect(VoiceQualityKeyBox.trimmedKey("\u{00A0}12345678\u{00A0}") == "12345678")
        #expect(VoiceQualityKeyBox.trimmedKey("12345678") == "12345678")
        #expect(VoiceQualityKeyBox.trimmedKey("\n") == "")
        #expect(VoiceQualityKeyBox.trimmedKey("\r") == "")
        #expect(VoiceQualityKeyBox.trimmedKey("\n\u{200B}\r") == "\u{200B}")
        #expect(VoiceQualityKeyBox.trimmedKey("\n\u{200B}\n") == "\u{200B}")
        #expect(VoiceQualityKeyBox.trimmedKey("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(VoiceQualityKeyBox.trimmedKey("\u{3000}") == "\u{3000}")
        #expect(VoiceQualityKeyBox.trimmedKey("\u{000B}") == "\u{000B}")
    }

    @Test func aZeroWidthSpaceStaysOnTheAcceptedKey() throws {
        let marker = "LEN256-TAIL-7c"
        let exact = String(repeating: "a", count: 256 - marker.count) + marker
        let kept = "\u{200B}" + exact
        #expect(exact.count == 256)
        #expect(VoiceQualityKeyGate.accepted("\u{200B}12345678") == "\u{200B}12345678")
        #expect(VoiceQualityKeyGate.accepted("12345678\u{200B}") == "12345678\u{200B}")
        #expect(VoiceQualityKeyGate.accepted("1234\u{200B}5678") == "1234\u{200B}5678")
        #expect(VoiceQualityKeyGate.accepted("\u{3000}12345678") == "\u{3000}12345678")
        #expect(VoiceQualityKeyGate.accepted("\u{000B}12345678") == "\u{000B}12345678")
        #expect(VoiceQualityKeyGate.accepted("\n\u{200B}12345678\r") == "\u{200B}12345678")
        #expect(VoiceQualityKeyGate.accepted(" \u{200B}12345678 ") == "\u{200B}12345678")
        #expect(VoiceQualityKeyGate.accepted(kept) == kept)
        #expect(VoiceQualityKeyGate.accepted("12345678") == "12345678")
        #expect(VoiceQualityKeyGate.accepted(" \t12345678\r\n") == "12345678")
        #expect(VoiceQualityKeyGate.accepted("\u{00A0}12345678\u{00A0}") == "12345678")
        #expect(VoiceQualityKeyGate.accepted("\n12345678\n") == "12345678")
        #expect(VoiceQualityKeyGate.accepted("\r12345678\r") == "12345678")
        #expect(VoiceQualityKeyGate.accepted("\t12345678\t") == "12345678")
        #expect(VoiceQualityKeyGate.accepted(exact) == exact)
        #expect(VoiceQualityKeyGate.accepted("\n" + exact + "\n") == exact)
        #expect(VoiceQualityKeyGate.accepted("\u{00A0}" + exact + "\u{00A0}") == exact)
        #expect(VoiceQualityKeyGate.accepted(String(repeating: "a", count: 256)) == String(repeating: "a", count: 256))
        #expect(header("\u{200B}12345678") == "\u{200B}12345678")
        #expect(header("12345678\u{200B}") == "12345678\u{200B}")
        #expect(header("\u{3000}12345678") == "\u{3000}12345678")
        #expect(header("\u{000B}12345678") == "\u{000B}12345678")
        #expect(header("\n\u{200B}12345678\r") == "\u{200B}12345678")
        #expect(header(" \u{200B}12345678 ") == "\u{200B}12345678")
        #expect(header(kept) == kept)
        #expect(header(" \t12345678\r\n") == "12345678")
        #expect(header("\u{00A0}12345678\u{00A0}") == "12345678")
        #expect(header("\n" + exact + "\n") == exact)
        #expect(header("\u{200B}12345678", preset: .googleNeural2, voiceID: googleVoice) == "\u{200B}12345678")
        #expect(header("\n12345678\n", preset: .googleNeural2, voiceID: googleVoice) == "12345678")
        #expect(VoiceQualityKeyGate.accepted("\u{200B}") == nil)
        #expect(VoiceQualityKeyGate.accepted(" \u{200B} ") == nil)
        #expect(VoiceQualityKeyGate.accepted("\n\u{200B}\n") == nil)
        #expect(VoiceQualityKeyGate.accepted("\u{00A0}\u{200B}\u{00A0}") == nil)
        #expect(VoiceQualityKeyGate.accepted("\t\u{200B}\n") == nil)
        #expect(VoiceQualityKeyGate.accepted("\u{3000}") == nil)
        #expect(VoiceQualityKeyGate.accepted("\u{000B}") == nil)
        #expect(VoiceQualityKeyGate.accepted("\n\u{200B}\r") == nil)
        #expect(VoiceQualityKeyGate.accepted("") == nil)
        #expect(VoiceQualityKeyGate.accepted("   ") == nil)
        #expect(VoiceQualityKeyGate.accepted("\t") == nil)
        #expect(VoiceQualityKeyGate.accepted("\n") == nil)
        #expect(VoiceQualityKeyGate.accepted("\r") == nil)
        #expect(VoiceQualityKeyGate.accepted("\u{00A0}") == nil)
        #expect(VoiceQualityKeyGate.accepted(" \t\n\r\u{00A0}") == nil)
        #expect(VoiceQualityKeyGate.accepted("1234567") == nil)
        #expect(VoiceQualityKeyGate.accepted("\u{200B}1234567") == nil)
        #expect(VoiceQualityKeyGate.accepted(String(repeating: "a", count: 257)) == nil)
        #expect(VoiceQualityKeyGate.accepted("\u{200B}" + String(repeating: "a", count: 257)) == nil)
        #expect(VoiceQualityKeyGate.accepted("\n" + exact + "Z") == nil)
        #expect(header("\u{200B}") == nil)
        #expect(header("\u{3000}") == nil)
        #expect(header("\u{000B}") == nil)
        #expect(header("") == nil)
        #expect(header("1234567") == nil)
        #expect(header(String(repeating: "a", count: 257)) == nil)
        #expect(VoiceProviderKeyPolicy.accepts("\u{200B}12345678"))
        #expect(VoiceProviderKeyPolicy.accepts("12345678\u{200B}"))
        #expect(VoiceProviderKeyPolicy.accepts("\u{3000}12345678"))
        #expect(VoiceProviderKeyPolicy.accepts("\u{000B}12345678"))
        #expect(VoiceProviderKeyPolicy.accepts(" 12345678 "))
        #expect(!VoiceProviderKeyPolicy.accepts("\u{200B}"))
        #expect(!VoiceProviderKeyPolicy.accepts("1234567"))
        #expect(!VoiceProviderKeyPolicy.accepts(String(repeating: "a", count: 257)))
        #expect(VoiceQualityAllowList.accepts("\u{200B}" + voice, providerID: ElevenLabsTTSAdapter.id))
        #expect(VoiceQualityAllowList.accepts(" " + voice + " ", providerID: ElevenLabsTTSAdapter.id))
        #expect(VoiceQualityAllowList.accepts("\u{3000}" + voice, providerID: ElevenLabsTTSAdapter.id))
        #expect(VoiceQualityAllowList.accepts("\u{000B}" + voice, providerID: ElevenLabsTTSAdapter.id))
        #expect(VoiceQualityAllowList.accepts("\u{00A0}" + voice + "\u{00A0}", providerID: ElevenLabsTTSAdapter.id))
        #expect(!VoiceQualityAllowList.accepts("\u{200B}", providerID: ElevenLabsTTSAdapter.id))
        #expect(!VoiceQualityAllowList.accepts(" \u{200B} ", providerID: ElevenLabsTTSAdapter.id))
        let edged = ProviderCredential(fields: [ProviderCredentialLocation.account: "\u{200B}12345678"])
        #expect(edged.value(ProviderCredentialLocation.account) == "\u{200B}12345678")
        let ideographic = ProviderCredential(fields: [ProviderCredentialLocation.account: "\u{3000}12345678"])
        #expect(ideographic.value(ProviderCredentialLocation.account) == "\u{3000}12345678")
        let vertical = ProviderCredential(fields: [ProviderCredentialLocation.account: "\u{000B}12345678"])
        #expect(vertical.value(ProviderCredentialLocation.account) == "\u{000B}12345678")
        let blank = ProviderCredential(fields: [ProviderCredentialLocation.account: "\u{200B}"])
        #expect(blank.value(ProviderCredentialLocation.account) == "\u{200B}")
    }

    private func header(_ key: String, preset: VoiceQualityPreset = .elevenLabsFast, voiceID: String? = nil) -> String? {
        let spokenVoice = voiceID ?? voice
        let credential = ProviderCredential(fields: [ProviderCredentialLocation.account: key])
        guard let request = try? VoiceQualityRequestBuilder.make(
            text: "Hello",
            preset: preset,
            voiceID: spokenVoice,
            credential: credential
        ) else { return nil }
        let name = preset.providerID == GoogleCloudTTSAdapter.id ? "X-Goog-Api-Key" : "xi-api-key"
        return request.header(name)
    }
}
