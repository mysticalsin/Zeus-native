import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the key trim inside `VoiceProviderSession.saveKey`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Provider session key box")
struct ProviderSessionKeyBoxTests {
    private let service = "session-key-box"
    private let account = "account"

    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(ProviderSessionKeyBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(ProviderSessionKeyBox.blankScalars.count == 5)
        #expect(ProviderSessionKeyBox.blankScalars.contains(" "))
        #expect(ProviderSessionKeyBox.blankScalars.contains("\t"))
        #expect(ProviderSessionKeyBox.blankScalars.contains("\n"))
        #expect(ProviderSessionKeyBox.blankScalars.contains("\r"))
        #expect(ProviderSessionKeyBox.blankScalars.contains("\u{00A0}"))
        #expect(!ProviderSessionKeyBox.blankScalars.contains("\u{200B}"))
        #expect(!ProviderSessionKeyBox.blankScalars.contains("\u{000B}"))
        #expect(!ProviderSessionKeyBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedKey() {
        #expect(ProviderSessionKeyBox.trimmedKey("\u{200B}") == "\u{200B}")
        #expect(ProviderSessionKeyBox.trimmedKey(" \u{200B} ") == "\u{200B}")
        #expect(ProviderSessionKeyBox.trimmedKey("\t\u{200B}\n") == "\u{200B}")
        #expect(ProviderSessionKeyBox.trimmedKey("\u{200B}12345678") == "\u{200B}12345678")
        #expect(ProviderSessionKeyBox.trimmedKey("12345678\u{200B}") == "12345678\u{200B}")
        #expect(ProviderSessionKeyBox.trimmedKey("1234\u{200B}5678") == "1234\u{200B}5678")
        #expect(ProviderSessionKeyBox.trimmedKey(" \t\n\r\u{00A0}") == "")
        #expect(ProviderSessionKeyBox.trimmedKey("") == "")
        #expect(ProviderSessionKeyBox.trimmedKey("\u{000B}12345678") == "\u{000B}12345678")
        #expect(ProviderSessionKeyBox.trimmedKey("\u{3000}12345678") == "\u{3000}12345678")
        #expect(ProviderSessionKeyBox.trimmedKey(" \t12345678\r\n") == "12345678")
        #expect(ProviderSessionKeyBox.trimmedKey("\u{00A0}12345678\u{00A0}") == "12345678")
        #expect(ProviderSessionKeyBox.trimmedKey("12345678") == "12345678")
        #expect(ProviderSessionKeyBox.trimmedKey("\n") == "")
        #expect(ProviderSessionKeyBox.trimmedKey("\r") == "")
        #expect(ProviderSessionKeyBox.trimmedKey("\n\u{200B}\r") == "\u{200B}")
        #expect(ProviderSessionKeyBox.trimmedKey("\n\u{200B}\n") == "\u{200B}")
        #expect(ProviderSessionKeyBox.trimmedKey("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(ProviderSessionKeyBox.trimmedKey("\u{3000}") == "\u{3000}")
        #expect(ProviderSessionKeyBox.trimmedKey("\u{000B}") == "\u{000B}")
    }

    @Test func aZeroWidthSpaceStaysOnTheSavedKey() async {
        let kept = "\u{200B}" + String(repeating: "a", count: 256)
        #expect(await saved("\u{200B}12345678") == "\u{200B}12345678")
        #expect(await saved("12345678\u{200B}") == "12345678\u{200B}")
        #expect(await saved("1234\u{200B}5678") == "1234\u{200B}5678")
        #expect(await saved("\u{3000}12345678") == "\u{3000}12345678")
        #expect(await saved("\u{000B}12345678") == "\u{000B}12345678")
        #expect(await saved("\n\u{200B}12345678\r") == "\u{200B}12345678")
        #expect(await saved(" \u{200B}12345678 ") == "\u{200B}12345678")
        #expect(await saved(kept) == kept)
        #expect(await saved("12345678") == "12345678")
        #expect(await saved(" \t12345678\r\n") == "12345678")
        #expect(await saved("\u{00A0}12345678\u{00A0}") == "12345678")
        #expect(await saved("\n12345678\n") == "12345678")
        #expect(await saved("\r12345678\r") == "12345678")
        #expect(await saved("\t12345678\t") == "12345678")
        #expect(await saved(String(repeating: "a", count: 256)) == String(repeating: "a", count: 256))
        #expect(await status(after: "\u{200B}12345678") == "ElevenLabs: Key rejected.")
        #expect(await saved("\u{200B}") == nil)
        #expect(await saved(" \u{200B} ") == nil)
        #expect(await saved("\n\u{200B}\n") == nil)
        #expect(await saved("\u{00A0}\u{200B}\u{00A0}") == nil)
        #expect(await saved("\t\u{200B}\n") == nil)
        #expect(await saved("\u{3000}") == nil)
        #expect(await saved("\u{000B}") == nil)
        #expect(await saved("\n\u{200B}\r") == nil)
        #expect(await saved("") == nil)
        #expect(await saved("   ") == nil)
        #expect(await saved("\t") == nil)
        #expect(await saved("\n") == nil)
        #expect(await saved("\r") == nil)
        #expect(await saved("\u{00A0}") == nil)
        #expect(await saved(" \t\n\r\u{00A0}") == nil)
        #expect(await saved("1234567") == nil)
        #expect(await saved("\u{200B}1234567") == nil)
        #expect(await saved(String(repeating: "a", count: 257)) == nil)
        #expect(await saved("\u{200B}" + String(repeating: "a", count: 257)) == nil)
        #expect(await status(after: "\u{200B}") == "ElevenLabs: the key is not valid.")
        #expect(await status(after: "") == "ElevenLabs: the key is not valid.")
        #expect(await status(after: "1234567") == "ElevenLabs: the key is not valid.")
        let missing = harness()
        await missing.session.saveKey(providerID: "missing", key: "\u{200B}12345678")
        #expect(missing.store.read(service: service, account: account) == nil)
        #expect(await missing.session.card().statusLine == "Speaking with the local voice.")
        #expect(VoiceProviderKeyPolicy.accepts("\u{200B}12345678"))
        #expect(VoiceProviderKeyPolicy.accepts("12345678\u{200B}"))
        #expect(VoiceProviderKeyPolicy.accepts("\u{3000}12345678"))
        #expect(VoiceProviderKeyPolicy.accepts("\u{000B}12345678"))
        #expect(VoiceProviderKeyPolicy.accepts(" 12345678 "))
        #expect(!VoiceProviderKeyPolicy.accepts("\u{200B}"))
        #expect(!VoiceProviderKeyPolicy.accepts("1234567"))
        #expect(!VoiceProviderKeyPolicy.accepts(String(repeating: "a", count: 257)))
        await missing.session.chooseVoice(providerID: ElevenLabsTTSAdapter.id, voiceID: "\u{200B}voice-1")
        #expect(missing.store.read(service: service, account: "elevenlabs.voice-id") == "voice-1")
        #expect(missing.defaults.string(forKey: VoiceProviderAccounts.voiceDefaultsKey(for: ElevenLabsTTSAdapter.id)) == "voice-1")
        let spoken = harness()
        let empty = await spoken.session.speak("\u{200B}")
        #expect(empty.route == .local(.selected))
        #expect(empty.audio.isEmpty)
        #expect(spoken.local.linesHeard().isEmpty)
        let keptSpeak = await spoken.session.speak("\u{200B}hello")
        #expect(keptSpeak.route == .local(.selected))
        #expect(spoken.local.linesHeard() == ["hello"])
        _ = await spoken.session.speak("\u{3000}hello")
        _ = await spoken.session.speak("\u{000B}hello")
        _ = await spoken.session.speak(" \thello\r\n")
        _ = await spoken.session.speak("\u{00A0}hello\u{00A0}")
        #expect(spoken.local.linesHeard() == ["hello", "hello", "hello", "hello", "hello"])
    }

    private func saved(_ key: String) async -> String? {
        let rig = harness()
        await rig.session.saveKey(providerID: ElevenLabsTTSAdapter.id, key: key)
        return rig.store.read(service: service, account: account)
    }

    private func status(after key: String) async -> String {
        let rig = harness()
        await rig.session.saveKey(providerID: ElevenLabsTTSAdapter.id, key: key)
        return await rig.session.card().statusLine
    }

    private func harness() -> Rig {
        let store = MemoryCredentialStore()
        let local = HeardLocal()
        let defaultsDirectory = NSTemporaryDirectory() + "zeus.provider-session-key-box.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: defaultsDirectory)!
        let boundService = service
        let boundAccount = account
        let session = VoiceProviderSession(
            store: store,
            transport: RefusalTransport(),
            local: local,
            preferences: VoiceProviderPreferences(defaults: defaults),
            serviceName: { _ in boundService },
            keyAccount: { _ in boundAccount }
        )
        return Rig(session: session, store: store, local: local, defaults: defaults)
    }
}

private struct Rig {
    var session: VoiceProviderSession
    var store: MemoryCredentialStore
    var local: HeardLocal
    var defaults: UserDefaults
}

private struct RefusalTransport: ProviderHTTPTransport {
    func send(_ request: ProviderHTTPRequest) async throws -> ProviderHTTPResponse {
        _ = request
        return ProviderHTTPResponse(status: 401, body: Data())
    }

    func stream(_ request: ProviderHTTPRequest) -> AsyncThrowingStream<ProviderStreamEvent, Error> {
        _ = request
        return AsyncThrowingStream { continuation in
            continuation.finish()
        }
    }
}

private final class HeardLocal: LocalVoiceSpeaking, @unchecked Sendable {
    nonisolated(unsafe) private var lines: [String] = []

    func speak(_ text: String) async -> Data {
        lines.append(text)
        return Data([0x01])
    }

    func linesHeard() -> [String] { lines }
}
