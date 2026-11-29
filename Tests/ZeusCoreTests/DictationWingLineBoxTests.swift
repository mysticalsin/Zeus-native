import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the listening partial inside `DictationWingText.line`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Dictation wing line box")
struct DictationWingLineBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(DictationWingLineBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(DictationWingLineBox.blankScalars.count == 5)
        #expect(DictationWingLineBox.blankScalars.contains(" "))
        #expect(DictationWingLineBox.blankScalars.contains("\t"))
        #expect(DictationWingLineBox.blankScalars.contains("\n"))
        #expect(DictationWingLineBox.blankScalars.contains("\r"))
        #expect(DictationWingLineBox.blankScalars.contains("\u{00A0}"))
        #expect(!DictationWingLineBox.blankScalars.contains("\u{200B}"))
        #expect(!DictationWingLineBox.blankScalars.contains("\u{000B}"))
        #expect(!DictationWingLineBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedPartial() {
        #expect(DictationWingLineBox.trimmedPartial("\u{200B}") == "\u{200B}")
        #expect(DictationWingLineBox.trimmedPartial(" \u{200B} ") == "\u{200B}")
        #expect(DictationWingLineBox.trimmedPartial("\t\u{200B}\n") == "\u{200B}")
        #expect(DictationWingLineBox.trimmedPartial("\u{200B}hello") == "\u{200B}hello")
        #expect(DictationWingLineBox.trimmedPartial("hello\u{200B}") == "hello\u{200B}")
        #expect(DictationWingLineBox.trimmedPartial(" \t\n\r\u{00A0}") == "")
        #expect(DictationWingLineBox.trimmedPartial("") == "")
        #expect(DictationWingLineBox.trimmedPartial("\u{000B}hello") == "\u{000B}hello")
        #expect(DictationWingLineBox.trimmedPartial("\u{3000}hello") == "\u{3000}hello")
        #expect(DictationWingLineBox.trimmedPartial(" \thello\r\n") == "hello")
        #expect(DictationWingLineBox.trimmedPartial("\u{00A0}hello\u{00A0}") == "hello")
        #expect(DictationWingLineBox.trimmedPartial("hello") == "hello")
        #expect(DictationWingLineBox.trimmedPartial("hel\u{200B}lo") == "hel\u{200B}lo")
        #expect(DictationWingLineBox.trimmedPartial("\n") == "")
        #expect(DictationWingLineBox.trimmedPartial("\r") == "")
        #expect(DictationWingLineBox.trimmedPartial("\n\u{200B}\r") == "\u{200B}")
    }

    @Test func aZeroWidthSpaceStaysOnTheListeningLine() {
        #expect(DictationWingText.line(listening: true, partial: "\u{200B}") == "\u{200B}")
        #expect(DictationWingText.line(listening: true, partial: " \u{200B} ") == "\u{200B}")
        #expect(DictationWingText.line(listening: true, partial: "\t\u{200B}\n") == "\u{200B}")
        #expect(DictationWingText.line(listening: true, partial: "\u{200B}hello") == "\u{200B}hello")
        #expect(DictationWingText.line(listening: true, partial: "hello\u{200B}") == "hello\u{200B}")
        #expect(DictationWingText.line(listening: true, partial: " \t\n\r\u{00A0}") == nil)
        #expect(DictationWingText.line(listening: true, partial: "") == nil)
        #expect(DictationWingText.line(listening: true, partial: "\u{000B}") == "\u{000B}")
        #expect(DictationWingText.line(listening: true, partial: "\u{3000}") == "\u{3000}")
        #expect(DictationWingText.line(listening: true, partial: " \thello\r\n") == "hello")
        #expect(DictationWingText.line(listening: true, partial: "\u{00A0}hello\u{00A0}") == "hello")
        #expect(DictationWingText.line(listening: true, partial: "hello") == "hello")
        #expect(DictationWingText.line(listening: true, partial: "hel\u{200B}lo") == "hel\u{200B}lo")
        #expect(DictationWingText.line(listening: true, partial: "\n") == nil)
        #expect(DictationWingText.line(listening: true, partial: "\r") == nil)
        #expect(DictationWingText.line(listening: true, partial: "\n\u{200B}\r") == "\u{200B}")
        #expect(DictationWingText.line(listening: false, partial: "\u{200B}") == nil)
        #expect(DictationWingText.line(listening: false, partial: "hello") == nil)
        #expect(DictationWingText.line(listening: true, partial: "   ") == nil)
    }
}
