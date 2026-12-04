import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on one piece inside `BannerDismissRulesBox.parseTickedApps`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Banner ticked apps box")
struct BannerTickedAppsBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(BannerTickedAppsBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(BannerTickedAppsBox.blankScalars.count == 5)
        #expect(BannerTickedAppsBox.blankScalars.contains(" "))
        #expect(BannerTickedAppsBox.blankScalars.contains("\t"))
        #expect(BannerTickedAppsBox.blankScalars.contains("\n"))
        #expect(BannerTickedAppsBox.blankScalars.contains("\r"))
        #expect(BannerTickedAppsBox.blankScalars.contains("\u{00A0}"))
        #expect(!BannerTickedAppsBox.blankScalars.contains("\u{200B}"))
        #expect(!BannerTickedAppsBox.blankScalars.contains("\u{000B}"))
        #expect(!BannerTickedAppsBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedPiece() {
        #expect(BannerTickedAppsBox.trimmedPiece("\u{200B}") == "\u{200B}")
        #expect(BannerTickedAppsBox.trimmedPiece(" \u{200B} ") == "\u{200B}")
        #expect(BannerTickedAppsBox.trimmedPiece("\t\u{200B}\n") == "\u{200B}")
        #expect(BannerTickedAppsBox.trimmedPiece("\u{200B}Mail") == "\u{200B}Mail")
        #expect(BannerTickedAppsBox.trimmedPiece("Mail\u{200B}") == "Mail\u{200B}")
        #expect(BannerTickedAppsBox.trimmedPiece(" \t\n\r\u{00A0}") == "")
        #expect(BannerTickedAppsBox.trimmedPiece("") == "")
        #expect(BannerTickedAppsBox.trimmedPiece("\u{000B}Mail") == "\u{000B}Mail")
        #expect(BannerTickedAppsBox.trimmedPiece("\u{3000}Mail") == "\u{3000}Mail")
        #expect(BannerTickedAppsBox.trimmedPiece(" \tMail\r\n") == "Mail")
        #expect(BannerTickedAppsBox.trimmedPiece("\u{00A0}Mail\u{00A0}") == "Mail")
        #expect(BannerTickedAppsBox.trimmedPiece("Mail") == "Mail")
        #expect(BannerTickedAppsBox.trimmedPiece("Ma\u{200B}il") == "Ma\u{200B}il")
        #expect(BannerTickedAppsBox.trimmedPiece("\n") == "")
        #expect(BannerTickedAppsBox.trimmedPiece("\r") == "")
        #expect(BannerTickedAppsBox.trimmedPiece("\n\u{200B}\r") == "\u{200B}")
        #expect(BannerTickedAppsBox.trimmedPiece("\u{3000}") == "\u{3000}")
        #expect(BannerTickedAppsBox.trimmedPiece("\u{000B}") == "\u{000B}")
    }

    @Test func aZeroWidthSpaceStaysInTheTickedSet() {
        #expect(BannerDismissRulesBox.parseTickedApps("\u{200B}") == ["\u{200B}"])
        #expect(BannerDismissRulesBox.parseTickedApps(" \u{200B} ") == ["\u{200B}"])
        #expect(BannerDismissRulesBox.parseTickedApps("\t\u{200B}\n") == ["\u{200B}"])
        #expect(BannerDismissRulesBox.parseTickedApps("\u{200B}Mail") == ["\u{200B}mail"])
        #expect(BannerDismissRulesBox.parseTickedApps("Mail\u{200B}") == ["mail\u{200B}"])
        #expect(BannerDismissRulesBox.parseTickedApps("Ma\u{200B}il") == ["ma\u{200B}il"])
        #expect(BannerDismissRulesBox.parseTickedApps("\u{3000}Mail") == ["\u{3000}mail"])
        #expect(BannerDismissRulesBox.parseTickedApps("\u{000B}Mail") == ["\u{000B}mail"])
        #expect(BannerDismissRulesBox.parseTickedApps("\u{3000}") == ["\u{3000}"])
        #expect(BannerDismissRulesBox.parseTickedApps("\u{000B}") == ["\u{000B}"])
        #expect(BannerDismissRulesBox.parseTickedApps("\u{00A0}Mail\u{00A0}") == ["mail"])
        #expect(BannerDismissRulesBox.parseTickedApps(" \tMail\r\n") == ["mail"])
        #expect(BannerDismissRulesBox.parseTickedApps("Mail") == ["mail"])
        #expect(BannerDismissRulesBox.parseTickedApps("\n").isEmpty)
        #expect(BannerDismissRulesBox.parseTickedApps("\r").isEmpty)
        #expect(BannerDismissRulesBox.parseTickedApps("\n\u{200B}\r") == ["\u{200B}"])
        #expect(BannerDismissRulesBox.parseTickedApps(" \t\n\r\u{00A0}").isEmpty)
        #expect(BannerDismissRulesBox.parseTickedApps("").isEmpty)
        #expect(BannerDismissRulesBox.parseTickedApps(" , , ").isEmpty)
        #expect(BannerDismissRulesBox.parseTickedApps("com.apple.MobileSMS, com.apple.mail ") == ["com.apple.mail", "com.apple.mobilesms"])
        #expect(BannerDismissRulesBox.parseTickedApps("\u{200B},Mail") == ["\u{200B}", "mail"])
        #expect(BannerDismissRulesBox.url(for: "\u{200B}")?.absoluteString == "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=%E2%80%8B")
        #expect(BannerDismissRulesBox.shouldDismiss(
            app: "\u{200B}",
            autoDismissEnabled: true,
            accessibilityTrusted: true,
            tickedApps: ["\u{200B}"],
            mirroredIDs: [1],
            notificationID: 1))
    }
}
