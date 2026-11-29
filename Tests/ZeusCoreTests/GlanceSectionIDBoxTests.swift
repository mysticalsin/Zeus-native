import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the section-name trim inside `GlanceSettingsSnapshotMapping.resolveSectionID`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Glance section id box")
struct GlanceSectionIDBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(GlanceSectionIDBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(GlanceSectionIDBox.blankScalars.count == 5)
        #expect(GlanceSectionIDBox.blankScalars.contains(" "))
        #expect(GlanceSectionIDBox.blankScalars.contains("\t"))
        #expect(GlanceSectionIDBox.blankScalars.contains("\n"))
        #expect(GlanceSectionIDBox.blankScalars.contains("\r"))
        #expect(GlanceSectionIDBox.blankScalars.contains("\u{00A0}"))
        #expect(!GlanceSectionIDBox.blankScalars.contains("\u{200B}"))
        #expect(!GlanceSectionIDBox.blankScalars.contains("\u{000B}"))
        #expect(!GlanceSectionIDBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedName() {
        #expect(GlanceSectionIDBox.trimmedName("\u{200B}") == "\u{200B}")
        #expect(GlanceSectionIDBox.trimmedName(" \u{200B} ") == "\u{200B}")
        #expect(GlanceSectionIDBox.trimmedName("\t\u{200B}\n") == "\u{200B}")
        #expect(GlanceSectionIDBox.trimmedName("\u{200B}appearance") == "\u{200B}appearance")
        #expect(GlanceSectionIDBox.trimmedName("appearance\u{200B}") == "appearance\u{200B}")
        #expect(GlanceSectionIDBox.trimmedName("appea\u{200B}rance") == "appea\u{200B}rance")
        #expect(GlanceSectionIDBox.trimmedName(" \t\n\r\u{00A0}") == "")
        #expect(GlanceSectionIDBox.trimmedName("") == "")
        #expect(GlanceSectionIDBox.trimmedName("\u{000B}appearance") == "\u{000B}appearance")
        #expect(GlanceSectionIDBox.trimmedName("\u{3000}appearance") == "\u{3000}appearance")
        #expect(GlanceSectionIDBox.trimmedName("\u{3000}") == "\u{3000}")
        #expect(GlanceSectionIDBox.trimmedName("\u{000B}") == "\u{000B}")
        #expect(GlanceSectionIDBox.trimmedName(" \tappearance\r\n") == "appearance")
        #expect(GlanceSectionIDBox.trimmedName("\u{00A0}appearance\u{00A0}") == "appearance")
        #expect(GlanceSectionIDBox.trimmedName("appearance") == "appearance")
        #expect(GlanceSectionIDBox.trimmedName("\n") == "")
        #expect(GlanceSectionIDBox.trimmedName("\r") == "")
        #expect(GlanceSectionIDBox.trimmedName("\n\u{200B}\r") == "\u{200B}")
        #expect(GlanceSectionIDBox.trimmedName("\n\u{200B}\n") == "\u{200B}")
        #expect(GlanceSectionIDBox.trimmedName("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
    }

    @Test func aZeroWidthSpaceStaysOnTheResolvedSection() {
        #expect(GlanceSettingsSnapshotMapping.resolveSectionID("\u{200B}") == nil)
        #expect(GlanceSettingsSnapshotMapping.resolveSectionID(" \u{200B} ") == nil)
        #expect(GlanceSettingsSnapshotMapping.resolveSectionID("\t\u{200B}\n") == nil)
        #expect(GlanceSettingsSnapshotMapping.resolveSectionID("\u{200B}appearance") == nil)
        #expect(GlanceSettingsSnapshotMapping.resolveSectionID("appearance\u{200B}") == nil)
        #expect(GlanceSettingsSnapshotMapping.resolveSectionID("appea\u{200B}rance") == nil)
        #expect(GlanceSettingsSnapshotMapping.resolveSectionID("\u{3000}appearance") == nil)
        #expect(GlanceSettingsSnapshotMapping.resolveSectionID("\u{000B}appearance") == nil)
        #expect(GlanceSettingsSnapshotMapping.resolveSectionID("\u{3000}") == nil)
        #expect(GlanceSettingsSnapshotMapping.resolveSectionID("\u{000B}") == nil)
        #expect(GlanceSettingsSnapshotMapping.resolveSectionID("\n\u{200B}\r") == nil)
        #expect(GlanceSettingsSnapshotMapping.resolveSectionID("\n\u{200B}\n") == nil)
        #expect(GlanceSettingsSnapshotMapping.resolveSectionID("\u{00A0}\u{200B}\u{00A0}") == nil)
        #expect(GlanceSettingsSnapshotMapping.glanceSectionID(forLegacySection: "\u{200B}iPhone") == nil)
        #expect(GlanceSettingsSnapshotMapping.resolveSectionID("appearance") == "appearance")
        #expect(GlanceSettingsSnapshotMapping.resolveSectionID("  SHELF ") == "shelf")
        #expect(GlanceSettingsSnapshotMapping.resolveSectionID("\u{00A0}Voice\u{00A0}") == "voice")
        #expect(GlanceSettingsSnapshotMapping.resolveSectionID(" \tappearance\r\n") == "appearance")
        #expect(GlanceSettingsSnapshotMapping.resolveSectionID("\n") == nil)
        #expect(GlanceSettingsSnapshotMapping.resolveSectionID("\r") == nil)
        #expect(GlanceSettingsSnapshotMapping.resolveSectionID(" \t\n\r\u{00A0}") == nil)
        #expect(GlanceSettingsSnapshotMapping.resolveSectionID("top bar") == "appearance")
        #expect(GlanceSettingsSnapshotMapping.resolveSectionID("iPhone") == "iPhone")
        #expect(GlanceSettingsSnapshotMapping.resolveSectionID("Voice") == "voice")
        #expect(GlanceSettingsSnapshotMapping.resolveSectionID("todo") == "features")
        #expect(GlanceSettingsSnapshotMapping.glanceSectionID(forLegacySection: "about") == "about")
    }
}
