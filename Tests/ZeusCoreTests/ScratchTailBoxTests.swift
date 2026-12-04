import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the scratch-that tail trim.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
/// `prepareForInsert` still runs tidy before and after that trim. Tidy's whitespace collapse
/// still consumes U+000B and U+3000, so those scalars do not reach the tail. The box trim
/// itself keeps both. The filler pattern and `WhisperKitCLI.clean` are not this box.
@Suite("Scratch tail box")
struct ScratchTailBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(ScratchTailBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(ScratchTailBox.blankScalars.count == 5)
        #expect(ScratchTailBox.blankScalars.contains(" "))
        #expect(ScratchTailBox.blankScalars.contains("\t"))
        #expect(ScratchTailBox.blankScalars.contains("\n"))
        #expect(ScratchTailBox.blankScalars.contains("\r"))
        #expect(ScratchTailBox.blankScalars.contains("\u{00A0}"))
        #expect(!ScratchTailBox.blankScalars.contains("\u{200B}"))
        #expect(!ScratchTailBox.blankScalars.contains("\u{000B}"))
        #expect(!ScratchTailBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedText() {
        #expect(ScratchTailBox.trimmedText("\u{200B}") == "\u{200B}")
        #expect(ScratchTailBox.trimmedText(" \u{200B} ") == "\u{200B}")
        #expect(ScratchTailBox.trimmedText("\t\u{200B}\n") == "\u{200B}")
        #expect(ScratchTailBox.trimmedText("\u{200B}Zeus") == "\u{200B}Zeus")
        #expect(ScratchTailBox.trimmedText("Zeus\u{200B}") == "Zeus\u{200B}")
        #expect(ScratchTailBox.trimmedText("Ze\u{200B}us") == "Ze\u{200B}us")
        #expect(ScratchTailBox.trimmedText(" \t\n\r\u{00A0}") == "")
        #expect(ScratchTailBox.trimmedText("") == "")
        #expect(ScratchTailBox.trimmedText("\u{000B}Zeus") == "\u{000B}Zeus")
        #expect(ScratchTailBox.trimmedText("\u{3000}Zeus") == "\u{3000}Zeus")
        #expect(ScratchTailBox.trimmedText(" \tZeus\r\n") == "Zeus")
        #expect(ScratchTailBox.trimmedText("\u{00A0}Zeus\u{00A0}") == "Zeus")
        #expect(ScratchTailBox.trimmedText("Zeus") == "Zeus")
        #expect(ScratchTailBox.trimmedText("\n") == "")
        #expect(ScratchTailBox.trimmedText("\r") == "")
        #expect(ScratchTailBox.trimmedText("\n\u{200B}\r") == "\u{200B}")
        #expect(ScratchTailBox.trimmedText("\n\u{200B}\n") == "\u{200B}")
        #expect(ScratchTailBox.trimmedText("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(ScratchTailBox.trimmedText("\u{3000}") == "\u{3000}")
        #expect(ScratchTailBox.trimmedText("\u{000B}") == "\u{000B}")
    }

    @Test func aZeroWidthSpaceStaysWhenTheScratchTailIsKept() {
        #expect(TranscriptPolish.prepareForInsert("um, send it Tuesday, scratch that, Wednesday") == "Send it Wednesday")
        #expect(TranscriptPolish.prepareForInsert("um, send it Tuesday, scratch that, \u{200B}Wednesday") == "Send it \u{200B}Wednesday")
        #expect(TranscriptPolish.prepareForInsert("send it Tuesday, scratch that, \u{200B}one two three four") == "Send it \u{200B}one two three four")
        #expect(TranscriptPolish.prepareForInsert("send it Tuesday, scratch that, \u{200B}one two three four five") == "\u{200B}one two three four five")
        #expect(TranscriptPolish.prepareForInsert("send it mardi, efface ça, \u{200B}mercredi") == "Send it \u{200B}mercredi")
        #expect(TranscriptPolish.prepareForInsert("send it Tuesday, scratch that, Wednesday\u{200B}night") == "Send it Wednesday\u{200B}night")
        #expect(TranscriptPolish.prepareForInsert("send it Tuesday, scratch that, \u{00A0}Wednesday") == "Send it Wednesday")
        #expect(TranscriptPolish.prepareForInsert("send it Tuesday, scratch that, \u{3000}Wednesday") == "Send it Wednesday")
        #expect(TranscriptPolish.prepareForInsert("send it Tuesday, scratch that, \u{000B}Wednesday") == "Send it Wednesday")
        #expect(TranscriptPolish.prepareForInsert("call Paul, scratch that, \u{200B}Marc") == "\u{200B}Marc")
    }
}
