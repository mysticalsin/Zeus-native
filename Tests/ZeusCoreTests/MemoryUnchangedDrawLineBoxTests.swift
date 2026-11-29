import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the line trim inside `MemoryUnchangedDraw.from`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Memory unchanged line box")
struct MemoryUnchangedDrawLineBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(MemoryUnchangedDrawLineBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(MemoryUnchangedDrawLineBox.blankScalars.count == 5)
        #expect(MemoryUnchangedDrawLineBox.blankScalars.contains(" "))
        #expect(MemoryUnchangedDrawLineBox.blankScalars.contains("\t"))
        #expect(MemoryUnchangedDrawLineBox.blankScalars.contains("\n"))
        #expect(MemoryUnchangedDrawLineBox.blankScalars.contains("\r"))
        #expect(MemoryUnchangedDrawLineBox.blankScalars.contains("\u{00A0}"))
        #expect(!MemoryUnchangedDrawLineBox.blankScalars.contains("\u{200B}"))
        #expect(!MemoryUnchangedDrawLineBox.blankScalars.contains("\u{000B}"))
        #expect(!MemoryUnchangedDrawLineBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedLine() {
        #expect(MemoryUnchangedDrawLineBox.trimmedLine("\u{200B}") == "\u{200B}")
        #expect(MemoryUnchangedDrawLineBox.trimmedLine(" \u{200B} ") == "\u{200B}")
        #expect(MemoryUnchangedDrawLineBox.trimmedLine("\t\u{200B}\n") == "\u{200B}")
        #expect(MemoryUnchangedDrawLineBox.trimmedLine("\u{200B}Unchanged") == "\u{200B}Unchanged")
        #expect(MemoryUnchangedDrawLineBox.trimmedLine("Unchanged\u{200B}") == "Unchanged\u{200B}")
        #expect(MemoryUnchangedDrawLineBox.trimmedLine("H\u{200B}i") == "H\u{200B}i")
        #expect(MemoryUnchangedDrawLineBox.trimmedLine(" \t\n\r\u{00A0}") == "")
        #expect(MemoryUnchangedDrawLineBox.trimmedLine("") == "")
        #expect(MemoryUnchangedDrawLineBox.trimmedLine("\u{000B}Unchanged") == "\u{000B}Unchanged")
        #expect(MemoryUnchangedDrawLineBox.trimmedLine("\u{3000}Unchanged") == "\u{3000}Unchanged")
        #expect(MemoryUnchangedDrawLineBox.trimmedLine(" \tUnchanged\r\n") == "Unchanged")
        #expect(MemoryUnchangedDrawLineBox.trimmedLine("\u{00A0}Unchanged\u{00A0}") == "Unchanged")
        #expect(MemoryUnchangedDrawLineBox.trimmedLine("Unchanged") == "Unchanged")
        #expect(MemoryUnchangedDrawLineBox.trimmedLine("\n") == "")
        #expect(MemoryUnchangedDrawLineBox.trimmedLine("\r") == "")
        #expect(MemoryUnchangedDrawLineBox.trimmedLine("\n\u{200B}\r") == "\u{200B}")
        #expect(MemoryUnchangedDrawLineBox.trimmedLine("\n\u{200B}\n") == "\u{200B}")
        #expect(MemoryUnchangedDrawLineBox.trimmedLine("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(MemoryUnchangedDrawLineBox.trimmedLine("a\nb") == "a\nb")
    }

    @Test func aZeroWidthSpaceStaysOffTheUnchangedLine() {
        let line = MemoryUnchangedDraw.line
        #expect(MemoryUnchangedDraw.from(line: "\u{200B}" + line) == nil)
        #expect(MemoryUnchangedDraw.from(line: line + "\u{200B}") == nil)
        #expect(MemoryUnchangedDraw.from(line: " \u{200B}" + line) == nil)
        #expect(MemoryUnchangedDraw.from(line: "\u{000B}" + line) == nil)
        #expect(MemoryUnchangedDraw.from(line: "\u{3000}" + line) == nil)
        #expect(MemoryUnchangedDraw.from(line: "\u{200B}") == nil)
        #expect(MemoryUnchangedDraw.from(line: " " + line + " ") != nil)
        #expect(MemoryUnchangedDraw.from(line: "\t" + line + "\r") != nil)
        #expect(MemoryUnchangedDraw.from(line: "\u{00A0}" + line + "\u{00A0}") != nil)
        #expect(MemoryUnchangedDraw.from(line: "\n" + line) != nil)
        #expect(MemoryUnchangedDraw.from(line: line) != nil)
        let planned = MemoryUnchangedDraw.from(line: " \t" + line + "\r\n")
        #expect(planned != nil)
        #expect(planned?.boltCaption(at: 0) == "Memory")
    }
}
