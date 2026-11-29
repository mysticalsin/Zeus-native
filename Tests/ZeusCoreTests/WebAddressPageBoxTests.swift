import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the page-address trim inside `WebAddress`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Web address page box")
struct WebAddressPageBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(WebAddressPageBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(WebAddressPageBox.blankScalars.count == 5)
        #expect(WebAddressPageBox.blankScalars.contains(" "))
        #expect(WebAddressPageBox.blankScalars.contains("\t"))
        #expect(WebAddressPageBox.blankScalars.contains("\n"))
        #expect(WebAddressPageBox.blankScalars.contains("\r"))
        #expect(WebAddressPageBox.blankScalars.contains("\u{00A0}"))
        #expect(!WebAddressPageBox.blankScalars.contains("\u{200B}"))
        #expect(!WebAddressPageBox.blankScalars.contains("\u{000B}"))
        #expect(!WebAddressPageBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedPage() {
        #expect(WebAddressPageBox.trimmedPage("\u{200B}") == "\u{200B}")
        #expect(WebAddressPageBox.trimmedPage(" \u{200B} ") == "\u{200B}")
        #expect(WebAddressPageBox.trimmedPage("\t\u{200B}\n") == "\u{200B}")
        #expect(WebAddressPageBox.trimmedPage("\u{200B}example.com") == "\u{200B}example.com")
        #expect(WebAddressPageBox.trimmedPage("example.com\u{200B}") == "example.com\u{200B}")
        #expect(WebAddressPageBox.trimmedPage("exam\u{200B}ple.com") == "exam\u{200B}ple.com")
        #expect(WebAddressPageBox.trimmedPage(" \t\n\r\u{00A0}") == "")
        #expect(WebAddressPageBox.trimmedPage("") == "")
        #expect(WebAddressPageBox.trimmedPage("\u{000B}example.com") == "\u{000B}example.com")
        #expect(WebAddressPageBox.trimmedPage("\u{3000}example.com") == "\u{3000}example.com")
        #expect(WebAddressPageBox.trimmedPage(" \texample.com\r\n") == "example.com")
        #expect(WebAddressPageBox.trimmedPage("\u{00A0}example.com\u{00A0}") == "example.com")
        #expect(WebAddressPageBox.trimmedPage("example.com") == "example.com")
        #expect(WebAddressPageBox.trimmedPage("\n") == "")
        #expect(WebAddressPageBox.trimmedPage("\r") == "")
        #expect(WebAddressPageBox.trimmedPage("\n\u{200B}\r") == "\u{200B}")
        #expect(WebAddressPageBox.trimmedPage("\n\u{200B}\n") == "\u{200B}")
        #expect(WebAddressPageBox.trimmedPage("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
    }

    @Test func aZeroWidthSpaceStaysOnTheOpenedPage() {
        #expect(WebAddress.page("\u{200B}example.com") == "https://\u{200B}example.com")
        #expect(WebAddress.page("example.com\u{200B}") == "https://example.com\u{200B}")
        #expect(WebAddress.page("exam\u{200B}ple.com") == "https://exam\u{200B}ple.com")
        #expect(WebAddress.page(" \u{200B}example.com ") == "https://\u{200B}example.com")
        #expect(WebAddress.page("\u{200B}localhost:3000") == nil)
        #expect(WebAddress.page("\u{3000}example.com") == nil)
        #expect(WebAddress.page("\u{000B}example.com") == nil)
        #expect(WebAddress.page("\u{200B}") == nil)
        #expect(WebAddress.page(" \u{200B} ") == nil)
        #expect(WebAddress.page("\n\u{200B}\r") == nil)
        #expect(WebAddress.page("\u{3000}") == nil)
        #expect(WebAddress.page("\u{000B}") == nil)
        #expect(WebAddress.page("  example.com  ") == "https://example.com")
        #expect(WebAddress.page("\u{00A0}example.com\u{00A0}") == "https://example.com")
        #expect(WebAddress.page("\nexample.com\t") == "https://example.com")
        #expect(WebAddress.page(" \tlocalhost:3000\r\n") == "https://localhost:3000")
        #expect(WebAddress.page("example.com") == "https://example.com")
        #expect(WebAddress.page("https://example.com") == "https://example.com")
        #expect(WebAddress.page("mailto:user@example.com") == nil)
        #expect(WebAddress.page("\n") == nil)
        #expect(WebAddress.page("\r") == nil)
        #expect(WebAddress.page("\u{00A0}") == nil)
        #expect(WebAddress.page(" \t\n\r\u{00A0}") == nil)
        #expect(WebAddress.page("") == nil)
        #expect(WebAddress.page("   ") == nil)
        #expect(WebAddress.page("\t") == nil)
    }
}
