import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the secret trim inside `AIConnectionRegistry.secretSaved`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("AI connection secret box")
struct AIConnectionSecretBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(AIConnectionSecretBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(AIConnectionSecretBox.blankScalars.count == 5)
        #expect(AIConnectionSecretBox.blankScalars.contains(" "))
        #expect(AIConnectionSecretBox.blankScalars.contains("\t"))
        #expect(AIConnectionSecretBox.blankScalars.contains("\n"))
        #expect(AIConnectionSecretBox.blankScalars.contains("\r"))
        #expect(AIConnectionSecretBox.blankScalars.contains("\u{00A0}"))
        #expect(!AIConnectionSecretBox.blankScalars.contains("\u{200B}"))
        #expect(!AIConnectionSecretBox.blankScalars.contains("\u{000B}"))
        #expect(!AIConnectionSecretBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedSecret() {
        #expect(AIConnectionSecretBox.trimmedSecret("\u{200B}") == "\u{200B}")
        #expect(AIConnectionSecretBox.trimmedSecret(" \u{200B} ") == "\u{200B}")
        #expect(AIConnectionSecretBox.trimmedSecret("\t\u{200B}\n") == "\u{200B}")
        #expect(AIConnectionSecretBox.trimmedSecret("\u{200B}key") == "\u{200B}key")
        #expect(AIConnectionSecretBox.trimmedSecret("key\u{200B}") == "key\u{200B}")
        #expect(AIConnectionSecretBox.trimmedSecret("k\u{200B}ey") == "k\u{200B}ey")
        #expect(AIConnectionSecretBox.trimmedSecret(" \t\n\r\u{00A0}") == "")
        #expect(AIConnectionSecretBox.trimmedSecret("") == "")
        #expect(AIConnectionSecretBox.trimmedSecret("\u{000B}key") == "\u{000B}key")
        #expect(AIConnectionSecretBox.trimmedSecret("\u{3000}key") == "\u{3000}key")
        #expect(AIConnectionSecretBox.trimmedSecret(" \tkey\r\n") == "key")
        #expect(AIConnectionSecretBox.trimmedSecret("\u{00A0}key\u{00A0}") == "key")
        #expect(AIConnectionSecretBox.trimmedSecret("key") == "key")
        #expect(AIConnectionSecretBox.trimmedSecret("\n") == "")
        #expect(AIConnectionSecretBox.trimmedSecret("\r") == "")
        #expect(AIConnectionSecretBox.trimmedSecret("\n\u{200B}\r") == "\u{200B}")
    }

    @Test func aZeroWidthSpaceStillCountsAsASavedSecret() {
        #expect(saved("\u{200B}") == true)
        #expect(saved(" \u{200B} ") == true)
        #expect(saved("\t\u{200B}\n") == true)
        #expect(saved("\u{200B}key") == true)
        #expect(saved("key\u{200B}") == true)
        #expect(saved("\u{3000}") == true)
        #expect(saved("\u{3000}key") == true)
        #expect(saved("\u{000B}") == true)
        #expect(saved("\u{000B}key") == true)
        #expect(saved("\n") == false)
        #expect(saved("\r") == false)
        #expect(saved("\n\u{200B}\r") == true)
        #expect(saved(" \tkey\r\n") == true)
        #expect(saved("\u{00A0}key\u{00A0}") == true)
        #expect(saved("key") == true)
        #expect(saved("  ") == false)
        #expect(saved(" ") == false)
        #expect(saved("") == false)
        #expect(saved("   ") == false)
        #expect(saved("\u{00A0}") == false)
        #expect(saved("\t\n\r") == false)
        #expect(status("\u{200B}").saved == true)
        #expect(status("\u{200B}").label == "Key saved")
        #expect(status("\u{200B}").diagnostic == "key present")
        #expect(status(" \u{200B} ").saved == true)
        #expect(status("\t\u{200B}\n").label == "Key saved")
        #expect(status("\u{3000}").saved == true)
        #expect(status("\u{3000}").label == "Key saved")
        #expect(status("\u{000B}").saved == true)
        #expect(status("\u{000B}").label == "Key saved")
        #expect(status("\n").saved == false)
        #expect(status("\n").label == "No key yet")
        #expect(status("\r").saved == false)
        #expect(status("\n\u{200B}\r").saved == true)
        #expect(status("\n\u{200B}\r").label == "Key saved")
        #expect(status("  ").saved == false)
        #expect(status("\u{00A0}").label == "No key yet")
        #expect(status("key").saved == true)
        #expect(status(" \tkey\r\n").label == "Key saved")

        let (defaults, name) = makeSuite()
        defer { defaults.removePersistentDomain(forName: name) }
        let store = KeychainStore(backend: MemoryKeychain(), defaults: defaults)
        var session = AIConnectionSession(defaults: defaults)
        session.setDraft("\u{200B}", plugID: "elevenlabs.voice")
        #expect(session.saveDraft(plugID: "elevenlabs.voice", store: store) == .saved)
        #expect(store.get("elevenlabs.api-key") == "\u{200B}")
        session.setDraft("\u{3000}", plugID: "elevenlabs.voice")
        #expect(session.saveDraft(plugID: "elevenlabs.voice", store: store) == .saved)
        session.setDraft("\u{000B}", plugID: "elevenlabs.voice")
        #expect(session.saveDraft(plugID: "elevenlabs.voice", store: store) == .saved)
        session.setDraft("\u{200B}key", plugID: "elevenlabs.voice")
        #expect(session.saveDraft(plugID: "elevenlabs.voice", store: store) == .saved)
        #expect(store.get("elevenlabs.api-key") == "\u{200B}key")
        session.setDraft("\u{3000}key", plugID: "elevenlabs.voice")
        #expect(session.saveDraft(plugID: "elevenlabs.voice", store: store) == .saved)
        #expect(store.get("elevenlabs.api-key") == "\u{3000}key")
        session.setDraft("\u{000B}key", plugID: "elevenlabs.voice")
        #expect(session.saveDraft(plugID: "elevenlabs.voice", store: store) == .saved)
        #expect(store.get("elevenlabs.api-key") == "\u{000B}key")
        session.setDraft(" \tkey\r\n", plugID: "elevenlabs.voice")
        #expect(session.saveDraft(plugID: "elevenlabs.voice", store: store) == .saved)
        #expect(store.get("elevenlabs.api-key") == "key")
        session.setDraft("\u{00A0}key\u{00A0}", plugID: "elevenlabs.voice")
        #expect(session.saveDraft(plugID: "elevenlabs.voice", store: store) == .saved)
        #expect(store.get("elevenlabs.api-key") == "key")
    }
}

private func saved(_ value: String) -> Bool {
    let (store, defaults, name) = loaded(value)
    defer { defaults.removePersistentDomain(forName: name) }
    return AIConnectionRegistry.secretSaved(examplePlug, store: store)
}

private func status(_ value: String) -> AIConnectionStatus {
    let (store, defaults, name) = loaded(value)
    defer { defaults.removePersistentDomain(forName: name) }
    var registry = AIConnectionRegistry()
    _ = registry.register(examplePlug)
    return registry.status(for: .voiceChat, store: store)
}

private func loaded(_ value: String) -> (KeychainStore, UserDefaults, String) {
    let (defaults, name) = makeSuite()
    let store = KeychainStore(backend: MemoryKeychain([
        "\(KeychainStore.service)|example.voice-key": value,
    ]), defaults: defaults)
    return (store, defaults, name)
}

private let examplePlug = AIConnectionPlug(
    id: "example.voice",
    title: "Example voice",
    kind: .voiceChat,
    keychainAccount: "example.voice-key",
    externalVoice: true
)

private func makeSuite() -> (UserDefaults, String) {
    let name = NSTemporaryDirectory() + "zeus-connection-secret-\(UUID().uuidString)"
    return (UserDefaults(suiteName: name)!, name)
}
