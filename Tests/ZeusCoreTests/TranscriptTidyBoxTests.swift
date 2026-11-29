import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the trim inside `TranscriptPolish.tidy`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
/// The tidy pattern that collapses whitespace still runs before the trim, so U+000B and U+3000
/// do not reach it. The box trim itself keeps both.
@Suite("Transcript tidy box")
struct TranscriptTidyBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(TranscriptTidyBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(TranscriptTidyBox.blankScalars.count == 5)
        #expect(TranscriptTidyBox.blankScalars.contains(" "))
        #expect(TranscriptTidyBox.blankScalars.contains("\t"))
        #expect(TranscriptTidyBox.blankScalars.contains("\n"))
        #expect(TranscriptTidyBox.blankScalars.contains("\r"))
        #expect(TranscriptTidyBox.blankScalars.contains("\u{00A0}"))
        #expect(!TranscriptTidyBox.blankScalars.contains("\u{200B}"))
        #expect(!TranscriptTidyBox.blankScalars.contains("\u{000B}"))
        #expect(!TranscriptTidyBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedText() {
        #expect(TranscriptTidyBox.trimmedText("\u{200B}") == "\u{200B}")
        #expect(TranscriptTidyBox.trimmedText(" \u{200B} ") == "\u{200B}")
        #expect(TranscriptTidyBox.trimmedText("\t\u{200B}\n") == "\u{200B}")
        #expect(TranscriptTidyBox.trimmedText("\u{200B}Zeus") == "\u{200B}Zeus")
        #expect(TranscriptTidyBox.trimmedText("Zeus\u{200B}") == "Zeus\u{200B}")
        #expect(TranscriptTidyBox.trimmedText("Ze\u{200B}us") == "Ze\u{200B}us")
        #expect(TranscriptTidyBox.trimmedText(" \t\n\r\u{00A0}") == "")
        #expect(TranscriptTidyBox.trimmedText("") == "")
        #expect(TranscriptTidyBox.trimmedText("\u{000B}Zeus") == "\u{000B}Zeus")
        #expect(TranscriptTidyBox.trimmedText("\u{3000}Zeus") == "\u{3000}Zeus")
        #expect(TranscriptTidyBox.trimmedText(" \tZeus\r\n") == "Zeus")
        #expect(TranscriptTidyBox.trimmedText("\u{00A0}Zeus\u{00A0}") == "Zeus")
        #expect(TranscriptTidyBox.trimmedText("Zeus") == "Zeus")
        #expect(TranscriptTidyBox.trimmedText("\n") == "")
        #expect(TranscriptTidyBox.trimmedText("\r") == "")
        #expect(TranscriptTidyBox.trimmedText("\n\u{200B}\r") == "\u{200B}")
        #expect(TranscriptTidyBox.trimmedText("\n\u{200B}\n") == "\u{200B}")
        #expect(TranscriptTidyBox.trimmedText("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(TranscriptTidyBox.trimmedText("\u{3000}") == "\u{3000}")
        #expect(TranscriptTidyBox.trimmedText("\u{000B}") == "\u{000B}")
    }

    @Test func aZeroWidthSpaceStaysInTidy() {
        #expect(TranscriptPolish.tidy("\u{200B}") == "\u{200B}")
        #expect(TranscriptPolish.tidy(" \u{200B} ") == "\u{200B}")
        #expect(TranscriptPolish.tidy("\t\u{200B}\n") == "\u{200B}")
        #expect(TranscriptPolish.tidy("\u{200B}Zeus") == "\u{200B}Zeus")
        #expect(TranscriptPolish.tidy("Zeus\u{200B}") == "Zeus\u{200B}")
        #expect(TranscriptPolish.tidy("Ze\u{200B}us") == "Ze\u{200B}us")
        #expect(TranscriptPolish.tidy(" \t\n\r\u{00A0}") == "")
        #expect(TranscriptPolish.tidy("") == "")
        #expect(TranscriptPolish.tidy(" \tZeus\r\n") == "Zeus")
        #expect(TranscriptPolish.tidy("\u{00A0}Zeus\u{00A0}") == "Zeus")
        #expect(TranscriptPolish.tidy("\n") == "")
        #expect(TranscriptPolish.tidy("\r") == "")
        #expect(TranscriptPolish.tidy("\n\u{200B}\r") == "\u{200B}")
        #expect(TranscriptPolish.tidy("\n\u{200B}\n") == "\u{200B}")
        #expect(TranscriptPolish.tidy("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(TranscriptPolish.tidy("\u{3000}") == "")
        #expect(TranscriptPolish.tidy("\u{000B}") == "")
        #expect(TranscriptPolish.tidy("\u{3000}Zeus") == "Zeus")
        #expect(TranscriptPolish.tidy("\u{000B}Zeus") == "Zeus")
        #expect(TranscriptPolish.tidy("  hello   there , zeus .  ") == "Hello there, zeus.")
        #expect(TranscriptPolish.tidy("Already fine.") == "Already fine.")
        #expect(TranscriptPolish.tidy("élan vital") == "Élan vital")
        #expect(TranscriptPolish.tidy("\u{200B}hello") == "\u{200B}hello")
        #expect(TranscriptPolish.tidy("hello\u{200B}") == "Hello\u{200B}")
    }
}
