import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the caption trim inside `NoteDraw.shortLine`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Note line box")
struct NoteDrawLineBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(NoteDrawLineBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(NoteDrawLineBox.blankScalars.count == 5)
        #expect(NoteDrawLineBox.blankScalars.contains(" "))
        #expect(NoteDrawLineBox.blankScalars.contains("\t"))
        #expect(NoteDrawLineBox.blankScalars.contains("\n"))
        #expect(NoteDrawLineBox.blankScalars.contains("\r"))
        #expect(NoteDrawLineBox.blankScalars.contains("\u{00A0}"))
        #expect(!NoteDrawLineBox.blankScalars.contains("\u{200B}"))
        #expect(!NoteDrawLineBox.blankScalars.contains("\u{000B}"))
        #expect(!NoteDrawLineBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedLine() {
        #expect(NoteDrawLineBox.trimmedLine("\u{200B}") == "\u{200B}")
        #expect(NoteDrawLineBox.trimmedLine(" \u{200B} ") == "\u{200B}")
        #expect(NoteDrawLineBox.trimmedLine("\t\u{200B}\n") == "\u{200B}")
        #expect(NoteDrawLineBox.trimmedLine("\u{200B}Note") == "\u{200B}Note")
        #expect(NoteDrawLineBox.trimmedLine("Note\u{200B}") == "Note\u{200B}")
        #expect(NoteDrawLineBox.trimmedLine("H\u{200B}i") == "H\u{200B}i")
        #expect(NoteDrawLineBox.trimmedLine(" \t\n\r\u{00A0}") == "")
        #expect(NoteDrawLineBox.trimmedLine("") == "")
        #expect(NoteDrawLineBox.trimmedLine("\u{000B}Note") == "\u{000B}Note")
        #expect(NoteDrawLineBox.trimmedLine("\u{3000}Note") == "\u{3000}Note")
        #expect(NoteDrawLineBox.trimmedLine(" \tNote\r\n") == "Note")
        #expect(NoteDrawLineBox.trimmedLine("\u{00A0}Note\u{00A0}") == "Note")
        #expect(NoteDrawLineBox.trimmedLine("Note") == "Note")
        #expect(NoteDrawLineBox.trimmedLine("\n") == "")
        #expect(NoteDrawLineBox.trimmedLine("\r") == "")
        #expect(NoteDrawLineBox.trimmedLine("\n\u{200B}\r") == "\u{200B}")
        #expect(NoteDrawLineBox.trimmedLine("\n\u{200B}\n") == "\u{200B}")
        #expect(NoteDrawLineBox.trimmedLine("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(NoteDrawLineBox.trimmedLine("a\nb") == "a\nb")
    }

    @Test func aZeroWidthSpaceStaysOnTheNoteCaption() {
        let words = "Buy milk"
        let leading = NoteDraw.plan(text: "\u{200B}" + words)
        #expect(leading != nil)
        #expect(leading?.note == "\u{200B}" + words)
        #expect(leading?.boltCaption(at: 0) == "Note")
        #expect(leading?.boltCaption(at: ExplainBeatSchedule.gap) == "\u{200B}" + words)
        let trailing = NoteDraw.plan(text: words + "\u{200B}")
        #expect(trailing?.boltCaption(at: ExplainBeatSchedule.gap) == words + "\u{200B}")
        let spaced = NoteDraw.plan(text: " \u{200B}" + words)
        #expect(spaced?.note == "\u{200B}" + words)
        #expect(spaced?.boltCaption(at: ExplainBeatSchedule.gap) == "\u{200B}" + words)
        #expect(NoteDraw.plan(text: " " + words + " ")?.boltCaption(at: ExplainBeatSchedule.gap) == words)
        #expect(NoteDraw.plan(text: "\t" + words + "\r")?.boltCaption(at: ExplainBeatSchedule.gap) == words)
        #expect(NoteDraw.plan(text: "\u{00A0}" + words + "\u{00A0}")?.boltCaption(at: ExplainBeatSchedule.gap) == words)
        #expect(NoteDraw.plan(text: "\n" + words)?.boltCaption(at: ExplainBeatSchedule.gap) == words)
        #expect(NoteDraw.plan(text: words)?.boltCaption(at: ExplainBeatSchedule.gap) == words)
        #expect(NoteDraw.plan(text: words)?.boltCaption(at: 0) == "Note")
        let planned = NoteDraw.plan(text: " \t" + words + "\r\n")
        #expect(planned != nil)
        #expect(planned?.boltCaption(at: 0) == "Note")
        #expect(planned?.boltCaption(at: ExplainBeatSchedule.gap) == words)
    }
}
