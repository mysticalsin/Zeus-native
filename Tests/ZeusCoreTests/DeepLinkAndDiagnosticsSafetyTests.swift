import Foundation
import Testing
@testable import ZeusCore

@Suite("Link and export safety")
struct DeepLinkAndDiagnosticsSafetyTests {
    @Test func aLinkCannotStopOrCancelARecording() {
        #expect(!DeepLinkGuard.allows(.dictationStop, dictating: true))
        #expect(!DeepLinkGuard.allows(.dictationCancel, dictating: true))
        #expect(!DeepLinkGuard.allows(.dictationToggle, dictating: true))
        #expect(DeepLinkGuard.allows(.dictationToggle, dictating: false))
        #expect(DeepLinkGuard.allows(.dictationStart, dictating: false))
        #expect(DeepLinkGuard.allows(.chatNew, dictating: true))
    }

    @Test func aLinkNeverOverwritesWhatWasTyped() {
        #expect(DeepLinkGuard.draft(prefill: "from a link", existing: "my half written message") == "my half written message")
        #expect(DeepLinkGuard.draft(prefill: "from a link", existing: "  ") == "from a link")
    }

    @Test func diagnosticsSettingsAreAnAllowListWithoutFreeText() throws {
        let export = Data(#"{"format":"zeus.settings","version":1,"options":{"a":true,"n":3,"pick":"Fast","interview.context":"synthetic cv","bad":"synthetic choice","l":["synthetic"]},"app":{"flag":true,"name":"synthetic person"},"later":{"x":"synthetic"}}"#.utf8)
        let out = DiagnosticsSettingsRedaction.strip(export, choices: ["pick": ["Fast", "Deep"], "bad": ["Fast"]])
        #expect(!String(decoding: out, as: UTF8.self).contains("synthetic"))
        let root = try #require(JSONSerialization.jsonObject(with: out) as? [String: Any])
        let options = try #require(root["options"] as? [String: Any])
        #expect(Set(options.keys) == ["a", "n", "pick"])
        #expect((root["app"] as? [String: Any])?.keys.sorted() == ["flag"])
        #expect(root["format"] as? String == "zeus.settings")
    }

    @Test func linksCannotFloodStickyNotes() {
        let now = Date(timeIntervalSince1970: 1_000)
        let full = Array(repeating: now.addingTimeInterval(-1), count: DeepLinkGuard.noteLimit)
        #expect(!DeepLinkGuard.allowsNote(recent: full, now: now))
        #expect(DeepLinkGuard.allowsNote(recent: Array(full.dropLast()), now: now))
        let old = Array(repeating: now.addingTimeInterval(-DeepLinkGuard.noteWindow - 1), count: DeepLinkGuard.noteLimit)
        #expect(DeepLinkGuard.allowsNote(recent: old, now: now))
    }

    @Test func linksCannotStartOneModelLessonAfterAnother() {
        let now = Date(timeIntervalSince1970: 1_000)
        let full = Array(repeating: now.addingTimeInterval(-1), count: DeepLinkGuard.lessonLimit)
        #expect(!DeepLinkGuard.allowsLesson(recent: full, now: now))
        #expect(DeepLinkGuard.allowsLesson(recent: Array(full.dropLast()), now: now))
        let old = Array(repeating: now.addingTimeInterval(-DeepLinkGuard.lessonWindow - 1), count: DeepLinkGuard.lessonLimit)
        #expect(DeepLinkGuard.allowsLesson(recent: old, now: now))
    }

    @Test func diagnosticsSettingsCarryNoSnippetsTilesOrProfiles() throws {
        let export = Data(#"{"format":"zeus.settings","options":{"a":true},"dotfiles":{"snippets":[{"trigger":";iban","body":"FR76 synthetic"}],"quickPanelTiles":[1],"radialProfiles":[2]}}"#.utf8)
        let out = DiagnosticsSettingsRedaction.strip(export)
        let text = String(decoding: out, as: UTF8.self)
        #expect(!text.contains("synthetic") && !text.contains(";iban") && !text.contains("dotfiles"))
        let root = try #require(JSONSerialization.jsonObject(with: out) as? [String: Any])
        #expect(root["options"] != nil)
        #expect(String(decoding: DiagnosticsSettingsRedaction.strip(Data("not json".utf8)), as: UTF8.self) == "{}")
    }
}
