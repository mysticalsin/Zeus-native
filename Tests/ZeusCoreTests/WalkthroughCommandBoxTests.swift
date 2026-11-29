import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the spoken trim in `WalkthroughSession.command`.
/// These tests name the blanks. Linux `CharacterSet.whitespaces` treats U+200B as blank.
@Suite("Walkthrough command box")
struct WalkthroughCommandBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(WalkthroughCommandBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(WalkthroughCommandBox.blankScalars.count == 5)
        #expect(WalkthroughCommandBox.blankScalars.contains(" "))
        #expect(WalkthroughCommandBox.blankScalars.contains("\t"))
        #expect(WalkthroughCommandBox.blankScalars.contains("\n"))
        #expect(WalkthroughCommandBox.blankScalars.contains("\r"))
        #expect(WalkthroughCommandBox.blankScalars.contains("\u{00A0}"))
        #expect(!WalkthroughCommandBox.blankScalars.contains("\u{200B}"))
        #expect(!WalkthroughCommandBox.blankScalars.contains("\u{000B}"))
        #expect(!WalkthroughCommandBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedCommand() {
        #expect(WalkthroughCommandBox.trimmedCommand("\u{200B}") == "\u{200B}")
        #expect(WalkthroughCommandBox.trimmedCommand(" \u{200B} ") == "\u{200B}")
        #expect(WalkthroughCommandBox.trimmedCommand("\t\u{200B}\n") == "\u{200B}")
        #expect(WalkthroughCommandBox.trimmedCommand("\u{200B}Next") == "\u{200B}next")
        #expect(WalkthroughCommandBox.trimmedCommand("Next\u{200B}") == "next\u{200B}")
        #expect(WalkthroughCommandBox.trimmedCommand("Ne\u{200B}xt") == "ne\u{200B}xt")
        #expect(WalkthroughCommandBox.trimmedCommand(" \t\n\r\u{00A0}") == "")
        #expect(WalkthroughCommandBox.trimmedCommand("") == "")
        #expect(WalkthroughCommandBox.trimmedCommand("\u{000B}Next") == "\u{000B}next")
        #expect(WalkthroughCommandBox.trimmedCommand("\u{3000}Next") == "\u{3000}next")
        #expect(WalkthroughCommandBox.trimmedCommand(" \tNext\r\n") == "next")
        #expect(WalkthroughCommandBox.trimmedCommand("\u{00A0}Next\u{00A0}") == "next")
        #expect(WalkthroughCommandBox.trimmedCommand("Next") == "next")
        #expect(WalkthroughCommandBox.trimmedCommand("Next.") == "next")
        #expect(WalkthroughCommandBox.trimmedCommand("\n") == "")
        #expect(WalkthroughCommandBox.trimmedCommand("\r") == "")
        #expect(WalkthroughCommandBox.trimmedCommand("\n\u{200B}\r") == "\u{200B}")
        #expect(WalkthroughCommandBox.trimmedCommand("\u{3000}") == "\u{3000}")
        #expect(WalkthroughCommandBox.trimmedCommand("\u{000B}") == "\u{000B}")
    }

    @Test func aZeroWidthSpaceStaysOnTheSpokenCommand() {
        #expect(WalkthroughSession.command(for: "\u{200B}") == nil)
        #expect(WalkthroughSession.command(for: " \u{200B} ") == nil)
        #expect(WalkthroughSession.command(for: "\u{200B}Next") == nil)
        #expect(WalkthroughSession.command(for: "Next\u{200B}") == nil)
        #expect(WalkthroughSession.command(for: "Ne\u{200B}xt") == nil)
        #expect(WalkthroughSession.command(for: "\u{3000}Next") == nil)
        #expect(WalkthroughSession.command(for: "\u{000B}Next") == nil)
        #expect(WalkthroughSession.command(for: "\n\u{200B}\r") == nil)
        #expect(WalkthroughSession.command(for: "\u{3000}") == nil)
        #expect(WalkthroughSession.command(for: "\u{000B}") == nil)
        #expect(WalkthroughSession.command(for: "Next.") == "next")
        #expect(WalkthroughSession.command(for: " next ") == "next")
        #expect(WalkthroughSession.command(for: "\nNext\n") == "next")
        #expect(WalkthroughSession.command(for: "\rback\r") == "back")
        #expect(WalkthroughSession.command(for: "\u{00A0}OK\u{00A0}") == "next")
        #expect(WalkthroughSession.command(for: " \tstop the tour\r\n") == "cancel")
        #expect(WalkthroughSession.command(for: "go back") == "back")
        #expect(WalkthroughSession.command(for: " \t\n\r\u{00A0}") == nil)
        #expect(WalkthroughSession.command(for: "") == nil)
        #expect(WalkthroughSession.command(for: "hello") == nil)
    }
}
