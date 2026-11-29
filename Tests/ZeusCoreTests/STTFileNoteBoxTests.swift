import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the text trim inside `STTFileRecognition.note`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("STT file note box")
struct STTFileNoteBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(STTFileNoteBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(STTFileNoteBox.blankScalars.count == 5)
        #expect(STTFileNoteBox.blankScalars.contains(" "))
        #expect(STTFileNoteBox.blankScalars.contains("\t"))
        #expect(STTFileNoteBox.blankScalars.contains("\n"))
        #expect(STTFileNoteBox.blankScalars.contains("\r"))
        #expect(STTFileNoteBox.blankScalars.contains("\u{00A0}"))
        #expect(!STTFileNoteBox.blankScalars.contains("\u{200B}"))
        #expect(!STTFileNoteBox.blankScalars.contains("\u{000B}"))
        #expect(!STTFileNoteBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedText() {
        #expect(STTFileNoteBox.trimmedText("\u{200B}") == "\u{200B}")
        #expect(STTFileNoteBox.trimmedText(" \u{200B} ") == "\u{200B}")
        #expect(STTFileNoteBox.trimmedText("\t\u{200B}\n") == "\u{200B}")
        #expect(STTFileNoteBox.trimmedText("\u{200B}hello") == "\u{200B}hello")
        #expect(STTFileNoteBox.trimmedText("hello\u{200B}") == "hello\u{200B}")
        #expect(STTFileNoteBox.trimmedText("hel\u{200B}lo") == "hel\u{200B}lo")
        #expect(STTFileNoteBox.trimmedText(" \t\n\r\u{00A0}") == "")
        #expect(STTFileNoteBox.trimmedText("") == "")
        #expect(STTFileNoteBox.trimmedText("\u{000B}hello") == "\u{000B}hello")
        #expect(STTFileNoteBox.trimmedText("\u{3000}hello") == "\u{3000}hello")
        #expect(STTFileNoteBox.trimmedText(" \thello\r\n") == "hello")
        #expect(STTFileNoteBox.trimmedText("\u{00A0}hello\u{00A0}") == "hello")
        #expect(STTFileNoteBox.trimmedText("hello") == "hello")
        #expect(STTFileNoteBox.trimmedText("\n") == "")
        #expect(STTFileNoteBox.trimmedText("\r") == "")
        #expect(STTFileNoteBox.trimmedText("\n\u{200B}\r") == "\u{200B}")
        #expect(STTFileNoteBox.trimmedText("\n\u{200B}\n") == "\u{200B}")
        #expect(STTFileNoteBox.trimmedText("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(STTFileNoteBox.trimmedText("\u{3000}") == "\u{3000}")
        #expect(STTFileNoteBox.trimmedText("\u{000B}") == "\u{000B}")
    }

    @Test func aZeroWidthSpaceStaysOnTheStoredPartial() {
        #expect(STTFileRecognition().note(text: "\u{200B}", isFinal: true, failed: false) == "\u{200B}")
        #expect(STTFileRecognition().note(text: " \u{200B} ", isFinal: true, failed: false) == "\u{200B}")
        #expect(STTFileRecognition().note(text: "\t\u{200B}\n", isFinal: true, failed: false) == "\u{200B}")
        #expect(STTFileRecognition().note(text: "\u{200B}hello", isFinal: true, failed: false) == "\u{200B}hello")
        #expect(STTFileRecognition().note(text: "hello\u{200B}", isFinal: true, failed: false) == "hello\u{200B}")
        #expect(STTFileRecognition().note(text: "hel\u{200B}lo", isFinal: true, failed: false) == "hel\u{200B}lo")
        #expect(STTFileRecognition().note(text: "\u{3000}hello", isFinal: true, failed: false) == "\u{3000}hello")
        #expect(STTFileRecognition().note(text: "\u{000B}hello", isFinal: true, failed: false) == "\u{000B}hello")
        #expect(STTFileRecognition().note(text: "\n\u{200B}\r", isFinal: true, failed: false) == "\u{200B}")
        #expect(STTFileRecognition().note(text: "\n\u{200B}\n", isFinal: true, failed: false) == "\u{200B}")
        #expect(STTFileRecognition().note(text: "\u{00A0}\u{200B}\u{00A0}", isFinal: true, failed: false) == "\u{200B}")
        #expect(STTFileRecognition().note(text: "\u{3000}", isFinal: true, failed: false) == "\u{3000}")
        #expect(STTFileRecognition().note(text: "\u{000B}", isFinal: true, failed: false) == "\u{000B}")
        #expect(STTFileRecognition().note(text: " \thello\r\n", isFinal: true, failed: false) == "hello")
        #expect(STTFileRecognition().note(text: "\u{00A0}hello\u{00A0}", isFinal: true, failed: false) == "hello")
        #expect(STTFileRecognition().note(text: "hello", isFinal: true, failed: false) == "hello")
        #expect(STTFileRecognition().note(text: "\nhello\n", isFinal: true, failed: false) == "hello")
        #expect(STTFileRecognition().note(text: "\rhello\r", isFinal: true, failed: false) == "hello")
        #expect(STTFileRecognition().note(text: "\thello\t", isFinal: true, failed: false) == "hello")
        #expect(STTFileRecognition().note(text: "\n", isFinal: true, failed: false) == "")
        #expect(STTFileRecognition().note(text: "\r", isFinal: true, failed: false) == "")
        #expect(STTFileRecognition().note(text: "", isFinal: true, failed: false) == "")
        #expect(STTFileRecognition().note(text: "   ", isFinal: true, failed: false) == "")
        #expect(STTFileRecognition().note(text: "\t", isFinal: true, failed: false) == "")
        #expect(STTFileRecognition().note(text: "\u{00A0}", isFinal: true, failed: false) == "")
        #expect(STTFileRecognition().note(text: " \t\n\r\u{00A0}", isFinal: true, failed: false) == "")
        #expect(STTFileRecognition().note(text: nil, isFinal: true, failed: false) == "")
        #expect(STTFileRecognition().note(text: "\u{200B}hello", isFinal: false, failed: true) == "\u{200B}hello")

        let waiting = STTFileRecognition()
        #expect(waiting.note(text: "\u{200B}hello", isFinal: false, failed: false) == nil)
        #expect(waiting.note(text: nil, isFinal: true, failed: false) == "\u{200B}hello")

        let gave = STTFileRecognition()
        #expect(gave.note(text: "\u{3000}hello", isFinal: false, failed: false) == nil)
        #expect(gave.giveUp() == "\u{3000}hello")

        let vertical = STTFileRecognition()
        #expect(vertical.note(text: "\u{000B}hello", isFinal: false, failed: false) == nil)
        #expect(vertical.giveUp() == "\u{000B}hello")

        let settled = STTFileRecognition()
        #expect(settled.note(text: "hello", isFinal: true, failed: false) == "hello")
        #expect(settled.note(text: "\u{200B}again", isFinal: true, failed: false) == nil)
        #expect(settled.giveUp() == nil)
    }
}
