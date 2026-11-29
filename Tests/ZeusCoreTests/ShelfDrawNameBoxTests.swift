import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the name inside `ShelfAsk.cardName`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Shelf name box")
struct ShelfDrawNameBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(ShelfDrawNameBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(ShelfDrawNameBox.blankScalars.count == 5)
        #expect(ShelfDrawNameBox.blankScalars.contains(" "))
        #expect(ShelfDrawNameBox.blankScalars.contains("\t"))
        #expect(ShelfDrawNameBox.blankScalars.contains("\n"))
        #expect(ShelfDrawNameBox.blankScalars.contains("\r"))
        #expect(ShelfDrawNameBox.blankScalars.contains("\u{00A0}"))
        #expect(!ShelfDrawNameBox.blankScalars.contains("\u{200B}"))
        #expect(!ShelfDrawNameBox.blankScalars.contains("\u{000B}"))
        #expect(!ShelfDrawNameBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedName() {
        #expect(ShelfDrawNameBox.trimmedName("\u{200B}") == "\u{200B}")
        #expect(ShelfDrawNameBox.trimmedName(" \u{200B} ") == "\u{200B}")
        #expect(ShelfDrawNameBox.trimmedName("\t\u{200B}\n") == "\u{200B}")
        #expect(ShelfDrawNameBox.trimmedName("\u{200B}Notes.pdf") == "\u{200B}Notes.pdf")
        #expect(ShelfDrawNameBox.trimmedName("Notes.pdf\u{200B}") == "Notes.pdf\u{200B}")
        #expect(ShelfDrawNameBox.trimmedName("No\u{200B}tes") == "No\u{200B}tes")
        #expect(ShelfDrawNameBox.trimmedName(" \t\n\r\u{00A0}") == "")
        #expect(ShelfDrawNameBox.trimmedName("") == "")
        #expect(ShelfDrawNameBox.trimmedName("\u{000B}Notes.pdf") == "\u{000B}Notes.pdf")
        #expect(ShelfDrawNameBox.trimmedName("\u{3000}Notes.pdf") == "\u{3000}Notes.pdf")
        #expect(ShelfDrawNameBox.trimmedName(" \tNotes.pdf\r\n") == "Notes.pdf")
        #expect(ShelfDrawNameBox.trimmedName("\u{00A0}Notes.pdf\u{00A0}") == "Notes.pdf")
        #expect(ShelfDrawNameBox.trimmedName("Notes.pdf") == "Notes.pdf")
        #expect(ShelfDrawNameBox.trimmedName("\n") == "")
        #expect(ShelfDrawNameBox.trimmedName("\r") == "")
        #expect(ShelfDrawNameBox.trimmedName("\n\u{200B}\r") == "\u{200B}")
        #expect(ShelfDrawNameBox.trimmedName("\n\u{200B}\n") == "\u{200B}")
        #expect(ShelfDrawNameBox.trimmedName("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
    }

    @Test func aZeroWidthSpaceStaysOnTheCardName() {
        #expect(ShelfAsk.cardName("\u{200B}") == "\u{200B}")
        #expect(ShelfAsk.cardName(" \u{200B} ") == "\u{200B}")
        #expect(ShelfAsk.cardName("\t\u{200B}\n") == "\u{200B}")
        #expect(ShelfAsk.cardName("\u{200B}Notes.pdf") == "\u{200B}Notes.pdf")
        #expect(ShelfAsk.cardName("Notes.pdf\u{200B}") == "Notes.pdf\u{200B}")
        #expect(ShelfAsk.cardName("No\u{200B}tes") == "No\u{200B}tes")
        #expect(ShelfAsk.cardName(" \t\n\r\u{00A0}") == nil)
        #expect(ShelfAsk.cardName("") == nil)
        #expect(ShelfAsk.cardName("\u{000B}Notes.pdf") == "\u{000B}Notes.pdf")
        #expect(ShelfAsk.cardName("\u{3000}Notes.pdf") == "\u{3000}Notes.pdf")
        #expect(ShelfAsk.cardName(" \tNotes.pdf\r\n") == "Notes.pdf")
        #expect(ShelfAsk.cardName("\u{00A0}Notes.pdf\u{00A0}") == "Notes.pdf")
        #expect(ShelfAsk.cardName("Notes.pdf") == "Notes.pdf")
        #expect(ShelfAsk.cardName("\n") == nil)
        #expect(ShelfAsk.cardName("\r") == nil)
        #expect(ShelfAsk.cardName("\n\u{200B}\r") == "\u{200B}")
        #expect(ShelfAsk.cardName("\n\u{200B}\n") == "\u{200B}")
        #expect(ShelfAsk.cardName("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
    }
}
