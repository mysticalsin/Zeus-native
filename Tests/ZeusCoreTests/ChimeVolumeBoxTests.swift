import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the percent trim inside `ChimeSettingsPersistence.volume(from:)`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Chime volume box")
struct ChimeVolumeBoxTests {
    private func loadedVolume(_ stored: String?) -> Double {
        let name = NSTemporaryDirectory() + "zeus.chime.volume.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        let key = ChimeSettingsKey.defaultsKey(ChimeSettingsKey.volume)
        if let stored {
            defaults.set(stored, forKey: key)
        }
        return ChimeSettingsPersistence.load(defaults: defaults).volume
    }

    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(ChimeVolumeBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(ChimeVolumeBox.blankScalars.count == 5)
        #expect(ChimeVolumeBox.blankScalars.contains(" "))
        #expect(ChimeVolumeBox.blankScalars.contains("\t"))
        #expect(ChimeVolumeBox.blankScalars.contains("\n"))
        #expect(ChimeVolumeBox.blankScalars.contains("\r"))
        #expect(ChimeVolumeBox.blankScalars.contains("\u{00A0}"))
        #expect(!ChimeVolumeBox.blankScalars.contains("\u{200B}"))
        #expect(!ChimeVolumeBox.blankScalars.contains("\u{000B}"))
        #expect(!ChimeVolumeBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedPercent() {
        #expect(ChimeVolumeBox.trimmedVolume("\u{200B}") == "\u{200B}")
        #expect(ChimeVolumeBox.trimmedVolume(" \u{200B} ") == "\u{200B}")
        #expect(ChimeVolumeBox.trimmedVolume("\t\u{200B}\n") == "\u{200B}")
        #expect(ChimeVolumeBox.trimmedVolume("\u{200B}50") == "\u{200B}50")
        #expect(ChimeVolumeBox.trimmedVolume("50\u{200B}") == "50\u{200B}")
        #expect(ChimeVolumeBox.trimmedVolume("5\u{200B}0") == "5\u{200B}0")
        #expect(ChimeVolumeBox.trimmedVolume(" \t\n\r\u{00A0}") == "")
        #expect(ChimeVolumeBox.trimmedVolume("") == "")
        #expect(ChimeVolumeBox.trimmedVolume("\u{000B}50") == "\u{000B}50")
        #expect(ChimeVolumeBox.trimmedVolume("\u{3000}50") == "\u{3000}50")
        #expect(ChimeVolumeBox.trimmedVolume(" \t50\r\n") == "50")
        #expect(ChimeVolumeBox.trimmedVolume("\u{00A0}50\u{00A0}") == "50")
        #expect(ChimeVolumeBox.trimmedVolume("50") == "50")
        #expect(ChimeVolumeBox.trimmedVolume("\n") == "")
        #expect(ChimeVolumeBox.trimmedVolume("\r") == "")
        #expect(ChimeVolumeBox.trimmedVolume("\n\u{200B}\r") == "\u{200B}")
        #expect(ChimeVolumeBox.trimmedVolume("\n\u{200B}\n") == "\u{200B}")
        #expect(ChimeVolumeBox.trimmedVolume("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(ChimeVolumeBox.trimmedVolume("\u{3000}") == "\u{3000}")
        #expect(ChimeVolumeBox.trimmedVolume("\u{000B}") == "\u{000B}")
    }

    @Test func aZeroWidthSpaceIsNotAStoredPercent() {
        let fallback = ChimeSettingsSnapshot.defaultVolume
        #expect(loadedVolume("\u{200B}50") == fallback)
        #expect(loadedVolume(" \u{200B} ") == fallback)
        #expect(loadedVolume("\t\u{200B}\n") == fallback)
        #expect(loadedVolume("\u{200B}") == fallback)
        #expect(loadedVolume("50\u{200B}") == fallback)
        #expect(loadedVolume("5\u{200B}0") == fallback)
        #expect(loadedVolume("\u{3000}40") == fallback)
        #expect(loadedVolume("\u{000B}30") == fallback)
        #expect(loadedVolume("\u{3000}") == fallback)
        #expect(loadedVolume("\u{000B}") == fallback)
        #expect(loadedVolume("\n\u{200B}\r") == fallback)
        #expect(loadedVolume(" \t50\r\n") == 0.5)
        #expect(loadedVolume("\u{00A0}50\u{00A0}") == 0.5)
        #expect(loadedVolume("50") == 0.5)
        #expect(loadedVolume("100") == 1)
        #expect(loadedVolume("0") == 0)
        #expect(loadedVolume("\n") == fallback)
        #expect(loadedVolume("\r") == fallback)
        #expect(loadedVolume("\u{00A0}") == fallback)
        #expect(loadedVolume(" \t\n\r\u{00A0}") == fallback)
        #expect(loadedVolume("") == fallback)
        #expect(loadedVolume("   ") == fallback)
        #expect(loadedVolume(nil) == fallback)
    }
}
