import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the path trim inside `ChimeSettingsPersistence.file`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Chime file path box")
struct ChimeFilePathBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(ChimeFilePathBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(ChimeFilePathBox.blankScalars.count == 5)
        #expect(ChimeFilePathBox.blankScalars.contains(" "))
        #expect(ChimeFilePathBox.blankScalars.contains("\t"))
        #expect(ChimeFilePathBox.blankScalars.contains("\n"))
        #expect(ChimeFilePathBox.blankScalars.contains("\r"))
        #expect(ChimeFilePathBox.blankScalars.contains("\u{00A0}"))
        #expect(!ChimeFilePathBox.blankScalars.contains("\u{200B}"))
        #expect(!ChimeFilePathBox.blankScalars.contains("\u{000B}"))
        #expect(!ChimeFilePathBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedPath() {
        #expect(ChimeFilePathBox.trimmedPath("\u{200B}") == "\u{200B}")
        #expect(ChimeFilePathBox.trimmedPath(" \u{200B} ") == "\u{200B}")
        #expect(ChimeFilePathBox.trimmedPath("\t\u{200B}\n") == "\u{200B}")
        #expect(ChimeFilePathBox.trimmedPath("\u{200B}/tmp/a") == "\u{200B}/tmp/a")
        #expect(ChimeFilePathBox.trimmedPath("/tmp/a\u{200B}") == "/tmp/a\u{200B}")
        #expect(ChimeFilePathBox.trimmedPath("/tm\u{200B}p") == "/tm\u{200B}p")
        #expect(ChimeFilePathBox.trimmedPath(" \t\n\r\u{00A0}") == "")
        #expect(ChimeFilePathBox.trimmedPath("") == "")
        #expect(ChimeFilePathBox.trimmedPath("\u{000B}/tmp/a") == "\u{000B}/tmp/a")
        #expect(ChimeFilePathBox.trimmedPath("\u{3000}/tmp/a") == "\u{3000}/tmp/a")
        #expect(ChimeFilePathBox.trimmedPath(" \t/tmp/a\r\n") == "/tmp/a")
        #expect(ChimeFilePathBox.trimmedPath("\u{00A0}/tmp/a\u{00A0}") == "/tmp/a")
        #expect(ChimeFilePathBox.trimmedPath("/tmp/a") == "/tmp/a")
        #expect(ChimeFilePathBox.trimmedPath("\n") == "")
        #expect(ChimeFilePathBox.trimmedPath("\r") == "")
        #expect(ChimeFilePathBox.trimmedPath("\n\u{200B}\r") == "\u{200B}")
    }

    @Test func aZeroWidthSpaceStillCountsAsAStoredChimePath() throws {
        let marked = loaded(close: "\u{200B}")
        #expect(marked.close?.path == "\u{200B}")
        #expect(marked.open == nil)
        #expect(loaded(close: " \u{200B} ").close?.path == "\u{200B}")
        #expect(loaded(close: "\t\u{200B}\n").close?.path == "\u{200B}")
        #expect(loaded(close: "\u{200B}/tmp/a").close?.path == "\u{200B}/tmp/a")
        #expect(loaded(close: "/tmp/a\u{200B}").close?.path == "/tmp/a\u{200B}")
        #expect(loaded(close: "\u{3000}").close?.path == "\u{3000}")
        #expect(loaded(close: "\u{3000}/tmp/a").close?.path == "\u{3000}/tmp/a")
        #expect(loaded(close: "\u{000B}").close?.path == "\u{000B}")
        #expect(loaded(close: "\u{000B}/tmp/a").close?.path == "\u{000B}/tmp/a")
        #expect(loaded(close: "\n").close == nil)
        #expect(loaded(close: "\r").close == nil)
        #expect(loaded(close: "\n\u{200B}\r").close?.path == "\u{200B}")
        #expect(loaded(close: " \t/tmp/a\r\n").close?.path == "/tmp/a")
        #expect(loaded(close: "\u{00A0}/tmp/a\u{00A0}").close?.path == "/tmp/a")
        #expect(loaded(close: "/tmp/a").close?.path == "/tmp/a")
        #expect(loaded(close: "  ").close == nil)
        #expect(loaded(close: " ").close == nil)
        #expect(loaded(close: "").close == nil)
        #expect(loaded(close: "   ").close == nil)
        #expect(loaded(close: "\u{00A0}").close == nil)
        #expect(loaded(close: "\t\n\r").close == nil)
        let open = loaded(open: " \t/tmp/open\r\n")
        #expect(open.open?.path == "/tmp/open")
        #expect(open.close == nil)

        let (defaults, name) = makeSuite()
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set("\u{3000}40", forKey: ChimeSettingsKey.defaultsKey(ChimeSettingsKey.volume))
        #expect(ChimeSettingsPersistence.load(defaults: defaults).volume == 0.7)
        defaults.set("\u{200B}50", forKey: ChimeSettingsKey.defaultsKey(ChimeSettingsKey.volume))
        #expect(ChimeSettingsPersistence.load(defaults: defaults).volume == 0.7)
        defaults.set("\u{000B}30", forKey: ChimeSettingsKey.defaultsKey(ChimeSettingsKey.volume))
        #expect(ChimeSettingsPersistence.load(defaults: defaults).volume == 0.7)

        let markedSound = ChimeSoundResolver.resolve(event: .close, path: "\u{200B}", readable: true)
        #expect(markedSound.source == .customFile(path: "\u{200B}"))
        #expect(markedSound.fellBack == false)
        let spaced = ChimeSoundResolver.resolve(event: .open, path: " /tmp/owned-open.wav ", readable: true)
        #expect(spaced.source == .customFile(path: "/tmp/owned-open.wav"))

        let root = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("zeus-chime-file-path-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("open.caf")
        try Data([1, 2, 3, 4]).write(to: file)
        #expect(ChimeSettingsImport.storedPath(path: "\u{200B}" + file.path, readable: true, seconds: 0.4) == "")
        #expect(ChimeSettingsImport.storedPath(path: "  ", readable: true, seconds: 0.4) == "")
    }
}

private func loaded(close: String? = nil, open: String? = nil) -> ChimeSettingsSnapshot {
    let (defaults, name) = makeSuite()
    defer { defaults.removePersistentDomain(forName: name) }
    if let close {
        defaults.set(close, forKey: ChimeSettingsKey.defaultsKey(ChimeSettingsKey.closePath))
    }
    if let open {
        defaults.set(open, forKey: ChimeSettingsKey.defaultsKey(ChimeSettingsKey.openPath))
    }
    return ChimeSettingsPersistence.load(defaults: defaults)
}

private func makeSuite() -> (UserDefaults, String) {
    let name = NSTemporaryDirectory() + "zeus-chime-file-path-\(UUID().uuidString)"
    return (UserDefaults(suiteName: name)!, name)
}
