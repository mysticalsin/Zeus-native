import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the draft trim inside `AIConnectionSession.saveDraft`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("AI connection draft box")
struct AIConnectionDraftBoxTests {
    private func savedDraft(_ draft: String) -> (AIConnectionSaveResult, String?, Data) {
        let name = NSTemporaryDirectory() + "zeus.ai.draft.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        var session = AIConnectionSession(defaults: defaults)
        session.setDraft(draft, plugID: AIConnectionPlug.elevenLabs.id)
        let store = KeychainStore(backend: MemoryKeychain(), defaults: defaults)
        let result = session.saveDraft(plugID: AIConnectionPlug.elevenLabs.id, store: store)
        let stored = store.get(AIConnectionPlug.elevenLabs.keychainAccount ?? "")
        return (result, stored, session.preferencesData() ?? Data())
    }

    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(AIConnectionDraftBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(AIConnectionDraftBox.blankScalars.count == 5)
        #expect(AIConnectionDraftBox.blankScalars.contains(" "))
        #expect(AIConnectionDraftBox.blankScalars.contains("\t"))
        #expect(AIConnectionDraftBox.blankScalars.contains("\n"))
        #expect(AIConnectionDraftBox.blankScalars.contains("\r"))
        #expect(AIConnectionDraftBox.blankScalars.contains("\u{00A0}"))
        #expect(!AIConnectionDraftBox.blankScalars.contains("\u{200B}"))
        #expect(!AIConnectionDraftBox.blankScalars.contains("\u{000B}"))
        #expect(!AIConnectionDraftBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedDraft() {
        #expect(AIConnectionDraftBox.trimmedDraft("\u{200B}") == "\u{200B}")
        #expect(AIConnectionDraftBox.trimmedDraft(" \u{200B} ") == "\u{200B}")
        #expect(AIConnectionDraftBox.trimmedDraft("\t\u{200B}\n") == "\u{200B}")
        #expect(AIConnectionDraftBox.trimmedDraft("\u{200B}key") == "\u{200B}key")
        #expect(AIConnectionDraftBox.trimmedDraft("key\u{200B}") == "key\u{200B}")
        #expect(AIConnectionDraftBox.trimmedDraft("k\u{200B}ey") == "k\u{200B}ey")
        #expect(AIConnectionDraftBox.trimmedDraft(" \t\n\r\u{00A0}") == "")
        #expect(AIConnectionDraftBox.trimmedDraft("") == "")
        #expect(AIConnectionDraftBox.trimmedDraft("\u{000B}key") == "\u{000B}key")
        #expect(AIConnectionDraftBox.trimmedDraft("\u{3000}key") == "\u{3000}key")
        #expect(AIConnectionDraftBox.trimmedDraft(" \tkey\r\n") == "key")
        #expect(AIConnectionDraftBox.trimmedDraft("\u{00A0}key\u{00A0}") == "key")
        #expect(AIConnectionDraftBox.trimmedDraft("key") == "key")
        #expect(AIConnectionDraftBox.trimmedDraft("\n") == "")
        #expect(AIConnectionDraftBox.trimmedDraft("\r") == "")
        #expect(AIConnectionDraftBox.trimmedDraft("\n\u{200B}\r") == "\u{200B}")
        #expect(AIConnectionDraftBox.trimmedDraft("\n\u{200B}\n") == "\u{200B}")
        #expect(AIConnectionDraftBox.trimmedDraft("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(AIConnectionDraftBox.trimmedDraft("\u{3000}") == "\u{3000}")
        #expect(AIConnectionDraftBox.trimmedDraft("\u{000B}") == "\u{000B}")
    }

    @Test func aZeroWidthSpaceIsAStoredDraft() {
        let token = "synthetic-draft-secret"
        #expect(savedDraft("\u{200B}").0 == .saved)
        #expect(savedDraft("\u{200B}").1 == "\u{200B}")
        #expect(savedDraft(" \u{200B} ").0 == .saved)
        #expect(savedDraft(" \u{200B} ").1 == "\u{200B}")
        #expect(savedDraft("\t\u{200B}\n").0 == .saved)
        #expect(savedDraft("\t\u{200B}\n").1 == "\u{200B}")
        #expect(savedDraft("\u{200B}key").0 == .saved)
        #expect(savedDraft("\u{200B}key").1 == "\u{200B}key")
        #expect(savedDraft("key\u{200B}").0 == .saved)
        #expect(savedDraft("key\u{200B}").1 == "key\u{200B}")
        #expect(savedDraft("k\u{200B}ey").0 == .saved)
        #expect(savedDraft("k\u{200B}ey").1 == "k\u{200B}ey")
        #expect(savedDraft("\u{3000}key").0 == .saved)
        #expect(savedDraft("\u{3000}key").1 == "\u{3000}key")
        #expect(savedDraft("\u{000B}key").0 == .saved)
        #expect(savedDraft("\u{000B}key").1 == "\u{000B}key")
        #expect(savedDraft("\u{3000}").0 == .saved)
        #expect(savedDraft("\u{3000}").1 == "\u{3000}")
        #expect(savedDraft("\u{000B}").0 == .saved)
        #expect(savedDraft("\u{000B}").1 == "\u{000B}")
        #expect(savedDraft("\n\u{200B}\r").0 == .saved)
        #expect(savedDraft("\n\u{200B}\r").1 == "\u{200B}")
        #expect(savedDraft(" \tkey\r\n").0 == .saved)
        #expect(savedDraft(" \tkey\r\n").1 == "key")
        #expect(savedDraft("\u{00A0}key\u{00A0}").0 == .saved)
        #expect(savedDraft("\u{00A0}key\u{00A0}").1 == "key")
        #expect(savedDraft("key").0 == .saved)
        #expect(savedDraft("key").1 == "key")
        #expect(savedDraft("\n").0 == .empty)
        #expect(savedDraft("\n").1 == nil)
        #expect(savedDraft("\r").0 == .empty)
        #expect(savedDraft("\r").1 == nil)
        #expect(savedDraft("\u{00A0}").0 == .empty)
        #expect(savedDraft("\u{00A0}").1 == nil)
        #expect(savedDraft(" \t\n\r\u{00A0}").0 == .empty)
        #expect(savedDraft(" \t\n\r\u{00A0}").1 == nil)
        #expect(savedDraft("").0 == .empty)
        #expect(savedDraft("").1 == nil)
        #expect(savedDraft("   ").0 == .empty)
        #expect(savedDraft("   ").1 == nil)
        let kept = savedDraft(" \t\(token)\r\n")
        #expect(kept.0 == .saved)
        #expect(kept.1 == token)
        #expect(!String(decoding: kept.2, as: UTF8.self).contains(token))
        let marked = savedDraft("\u{200B}\(token)")
        #expect(marked.0 == .saved)
        #expect(marked.1 == "\u{200B}\(token)")
        #expect(!String(decoding: marked.2, as: UTF8.self).contains(token))
        #expect(!String(decoding: marked.2, as: UTF8.self).contains("\u{200B}"))
    }
}
