import Foundation
import Testing
@testable import ZeusCore

/// The file shelf name keeps a zero-width space.
/// Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("File shelf name")
struct FileShelfNameTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(FileShelfName.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(FileShelfName.blankScalars.count == 5)
        #expect(FileShelfName.blankScalars.contains(" "))
        #expect(FileShelfName.blankScalars.contains("\t"))
        #expect(FileShelfName.blankScalars.contains("\n"))
        #expect(FileShelfName.blankScalars.contains("\r"))
        #expect(FileShelfName.blankScalars.contains("\u{00A0}"))
        #expect(!FileShelfName.blankScalars.contains("\u{200B}"))
        #expect(!FileShelfName.blankScalars.contains("\u{000B}"))
        #expect(!FileShelfName.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheShelfName() {
        #expect(FileShelfName.trimmedName("\u{200B}") == "\u{200B}")
        #expect(FileShelfName.trimmedName(" \u{200B} ") == "\u{200B}")
        #expect(FileShelfName.trimmedName("\t\u{200B}\n") == "\u{200B}")
        #expect(FileShelfName.trimmedName("\u{200B}notes.txt") == "\u{200B}notes.txt")
        #expect(FileShelfName.trimmedName("notes.txt\u{200B}") == "notes.txt\u{200B}")
        #expect(FileShelfName.trimmedName(" \t\n\r\u{00A0}") == "")
        #expect(FileShelfName.trimmedName("") == "")
        #expect(FileShelfName.trimmedName("\u{000B}") == "\u{000B}")
        #expect(FileShelfName.trimmedName("\u{3000}") == "\u{3000}")
        #expect(FileShelfName.trimmedName(" \tnotes.txt\r\n") == "notes.txt")
        #expect(FileShelfName.trimmedName("\u{00A0}notes.txt\u{00A0}") == "notes.txt")
        #expect(FileShelfName.trimmedName("notes.txt") == "notes.txt")
        #expect(FileShelfName.trimmedName("\n") == "")
        #expect(FileShelfName.trimmedName("\r") == "")
        #expect(FileShelfName.trimmedName("\n\u{200B}\r") == "\u{200B}")
        #expect(FileShelfName.trimmedName("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(FileShelfName.trimmedName("a\nb") == "a\nb")
        #expect(FileShelfName.trimmedName("\u{000B}notes.txt") == "\u{000B}notes.txt")
        #expect(FileShelfName.trimmedName("\u{3000}notes.txt") == "\u{3000}notes.txt")
    }

    @Test func theShelfShowsTheLastPathPiece() {
        #expect(FileShelfName.shown(path: "/Users/me/Shelf/notes.txt") == "notes.txt")
        #expect(FileShelfName.shown(path: "Notes/report.txt/") == "report.txt")
        #expect(FileShelfName.shown(path: " notes.txt ") == "notes.txt")
        #expect(FileShelfName.shown(path: "/Shelf/\u{200B}") == "\u{200B}")
        #expect(FileShelfName.shown(path: "/Shelf/ \u{200B} ") == "\u{200B}")
        #expect(FileShelfName.shown(path: "/Shelf/\u{000B}") == "\u{000B}")
        #expect(FileShelfName.shown(path: "/Shelf/\u{3000}") == "\u{3000}")
        #expect(FileShelfName.shown(path: "/Shelf/ \t") == nil)
        #expect(FileShelfName.shown(path: "") == nil)
        #expect(FileShelfName.shown(path: "/") == nil)
        #expect(FileShelfName.shown(path: "\u{00A0}report.txt\u{00A0}") == "report.txt")
        #expect(FileShelfName.shown(path: "dir/\u{000B}name") == "\u{000B}name")
        #expect(FileShelfName.shown(path: "dir/a\nb.txt") == "a\nb.txt")
    }
}
