import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the field trim inside `ProviderCredential.value`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Provider credential field box")
struct ProviderCredentialFieldBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(ProviderCredentialFieldBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(ProviderCredentialFieldBox.blankScalars.count == 5)
        #expect(ProviderCredentialFieldBox.blankScalars.contains(" "))
        #expect(ProviderCredentialFieldBox.blankScalars.contains("\t"))
        #expect(ProviderCredentialFieldBox.blankScalars.contains("\n"))
        #expect(ProviderCredentialFieldBox.blankScalars.contains("\r"))
        #expect(ProviderCredentialFieldBox.blankScalars.contains("\u{00A0}"))
        #expect(!ProviderCredentialFieldBox.blankScalars.contains("\u{200B}"))
        #expect(!ProviderCredentialFieldBox.blankScalars.contains("\u{000B}"))
        #expect(!ProviderCredentialFieldBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedField() {
        #expect(ProviderCredentialFieldBox.trimmedField("\u{200B}") == "\u{200B}")
        #expect(ProviderCredentialFieldBox.trimmedField(" \u{200B} ") == "\u{200B}")
        #expect(ProviderCredentialFieldBox.trimmedField("\t\u{200B}\n") == "\u{200B}")
        #expect(ProviderCredentialFieldBox.trimmedField("\u{200B}token") == "\u{200B}token")
        #expect(ProviderCredentialFieldBox.trimmedField("token\u{200B}") == "token\u{200B}")
        #expect(ProviderCredentialFieldBox.trimmedField("to\u{200B}ken") == "to\u{200B}ken")
        #expect(ProviderCredentialFieldBox.trimmedField(" \t\n\r\u{00A0}") == "")
        #expect(ProviderCredentialFieldBox.trimmedField("") == "")
        #expect(ProviderCredentialFieldBox.trimmedField("\u{000B}token") == "\u{000B}token")
        #expect(ProviderCredentialFieldBox.trimmedField("\u{3000}token") == "\u{3000}token")
        #expect(ProviderCredentialFieldBox.trimmedField(" \ttoken\r\n") == "token")
        #expect(ProviderCredentialFieldBox.trimmedField("\u{00A0}token\u{00A0}") == "token")
        #expect(ProviderCredentialFieldBox.trimmedField("token") == "token")
        #expect(ProviderCredentialFieldBox.trimmedField("\n") == "")
        #expect(ProviderCredentialFieldBox.trimmedField("\r") == "")
        #expect(ProviderCredentialFieldBox.trimmedField("\n\u{200B}\r") == "\u{200B}")
        #expect(ProviderCredentialFieldBox.trimmedField("\n\u{200B}\n") == "\u{200B}")
        #expect(ProviderCredentialFieldBox.trimmedField("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(ProviderCredentialFieldBox.trimmedField("\u{3000}") == "\u{3000}")
        #expect(ProviderCredentialFieldBox.trimmedField("\u{000B}") == "\u{000B}")
    }

    @Test func aZeroWidthSpaceStaysInTheCredentialField() {
        #expect(field("\u{200B}") == "\u{200B}")
        #expect(field(" \u{200B} ") == "\u{200B}")
        #expect(field("\n\u{200B}\n") == "\u{200B}")
        #expect(field("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(field("\t\u{200B}\n") == "\u{200B}")
        #expect(field("\u{200B}token") == "\u{200B}token")
        #expect(field("token\u{200B}") == "token\u{200B}")
        #expect(field("to\u{200B}ken") == "to\u{200B}ken")
        #expect(field("\u{3000}token") == "\u{3000}token")
        #expect(field("\u{000B}token") == "\u{000B}token")
        #expect(field("\u{3000}") == "\u{3000}")
        #expect(field("\u{000B}") == "\u{000B}")
        #expect(field("token") == "token")
        #expect(field(" \ttoken\r\n") == "token")
        #expect(field("\u{00A0}token\u{00A0}") == "token")
        #expect(field("\ntoken\n") == "token")
        #expect(field("\rtoken\r") == "token")
        #expect(field("\ttoken\t") == "token")
        #expect(field("") == nil)
        #expect(field("   ") == nil)
        #expect(field("\t") == nil)
        #expect(field("\n") == nil)
        #expect(field("\r") == nil)
        #expect(field("\u{00A0}") == nil)
        #expect(field(" \t\n\r\u{00A0}") == nil)
        #expect(field("\n\u{200B}\r") == "\u{200B}")
        #expect(ProviderCredential(fields: [:]).value(ProviderCredentialLocation.account) == nil)
        #expect(ProviderCredential(fields: ["other": "\u{200B}"]).value(ProviderCredentialLocation.account) == nil)
    }

    private func field(_ raw: String) -> String? {
        ProviderCredential(fields: [ProviderCredentialLocation.account: raw]).value(ProviderCredentialLocation.account)
    }
}
