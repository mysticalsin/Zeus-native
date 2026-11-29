import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the line trim inside `MemoryUnreadDraw.from`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Memory unread line box")
struct MemoryUnreadDrawLineBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(MemoryUnreadDrawLineBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(MemoryUnreadDrawLineBox.blankScalars.count == 5)
        #expect(MemoryUnreadDrawLineBox.blankScalars.contains(" "))
        #expect(MemoryUnreadDrawLineBox.blankScalars.contains("\t"))
        #expect(MemoryUnreadDrawLineBox.blankScalars.contains("\n"))
        #expect(MemoryUnreadDrawLineBox.blankScalars.contains("\r"))
        #expect(MemoryUnreadDrawLineBox.blankScalars.contains("\u{00A0}"))
        #expect(!MemoryUnreadDrawLineBox.blankScalars.contains("\u{200B}"))
        #expect(!MemoryUnreadDrawLineBox.blankScalars.contains("\u{000B}"))
        #expect(!MemoryUnreadDrawLineBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedLine() {
        #expect(MemoryUnreadDrawLineBox.trimmedLine("\u{200B}") == "\u{200B}")
        #expect(MemoryUnreadDrawLineBox.trimmedLine(" \u{200B} ") == "\u{200B}")
        #expect(MemoryUnreadDrawLineBox.trimmedLine("\t\u{200B}\n") == "\u{200B}")
        #expect(MemoryUnreadDrawLineBox.trimmedLine("\u{200B}Unread") == "\u{200B}Unread")
        #expect(MemoryUnreadDrawLineBox.trimmedLine("Unread\u{200B}") == "Unread\u{200B}")
        #expect(MemoryUnreadDrawLineBox.trimmedLine("H\u{200B}i") == "H\u{200B}i")
        #expect(MemoryUnreadDrawLineBox.trimmedLine(" \t\n\r\u{00A0}") == "")
        #expect(MemoryUnreadDrawLineBox.trimmedLine("") == "")
        #expect(MemoryUnreadDrawLineBox.trimmedLine("\u{000B}Unread") == "\u{000B}Unread")
        #expect(MemoryUnreadDrawLineBox.trimmedLine("\u{3000}Unread") == "\u{3000}Unread")
        #expect(MemoryUnreadDrawLineBox.trimmedLine(" \tUnread\r\n") == "Unread")
        #expect(MemoryUnreadDrawLineBox.trimmedLine("\u{00A0}Unread\u{00A0}") == "Unread")
        #expect(MemoryUnreadDrawLineBox.trimmedLine("Unread") == "Unread")
        #expect(MemoryUnreadDrawLineBox.trimmedLine("\n") == "")
        #expect(MemoryUnreadDrawLineBox.trimmedLine("\r") == "")
        #expect(MemoryUnreadDrawLineBox.trimmedLine("\n\u{200B}\r") == "\u{200B}")
        #expect(MemoryUnreadDrawLineBox.trimmedLine("\n\u{200B}\n") == "\u{200B}")
        #expect(MemoryUnreadDrawLineBox.trimmedLine("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(MemoryUnreadDrawLineBox.trimmedLine("a\nb") == "a\nb")
    }

    @Test func aZeroWidthSpaceStaysOffTheUnreadLine() {
        let line = MemoryUnreadDraw.line
        #expect(MemoryUnreadDraw.from(line: "\u{200B}" + line) == nil)
        #expect(MemoryUnreadDraw.from(line: line + "\u{200B}") == nil)
        #expect(MemoryUnreadDraw.from(line: " \u{200B}" + line) == nil)
        #expect(MemoryUnreadDraw.from(line: "\u{000B}" + line) == nil)
        #expect(MemoryUnreadDraw.from(line: "\u{3000}" + line) == nil)
        #expect(MemoryUnreadDraw.from(line: "\u{200B}") == nil)
        #expect(MemoryUnreadDraw.from(line: " " + line + " ") != nil)
        #expect(MemoryUnreadDraw.from(line: "\t" + line + "\r") != nil)
        #expect(MemoryUnreadDraw.from(line: "\u{00A0}" + line + "\u{00A0}") != nil)
        #expect(MemoryUnreadDraw.from(line: "\n" + line) != nil)
        #expect(MemoryUnreadDraw.from(line: line) != nil)
        let planned = MemoryUnreadDraw.from(line: " \t" + line + "\r\n")
        #expect(planned != nil)
        #expect(planned?.boltCaption(at: 0) == "Memory")
    }
}
