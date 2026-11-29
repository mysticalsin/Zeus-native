import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the line trim inside `ShellBlockDraw.from`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Shell block line box")
struct ShellBlockDrawLineBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(ShellBlockDrawLineBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(ShellBlockDrawLineBox.blankScalars.count == 5)
        #expect(ShellBlockDrawLineBox.blankScalars.contains(" "))
        #expect(ShellBlockDrawLineBox.blankScalars.contains("\t"))
        #expect(ShellBlockDrawLineBox.blankScalars.contains("\n"))
        #expect(ShellBlockDrawLineBox.blankScalars.contains("\r"))
        #expect(ShellBlockDrawLineBox.blankScalars.contains("\u{00A0}"))
        #expect(!ShellBlockDrawLineBox.blankScalars.contains("\u{200B}"))
        #expect(!ShellBlockDrawLineBox.blankScalars.contains("\u{000B}"))
        #expect(!ShellBlockDrawLineBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedLine() {
        #expect(ShellBlockDrawLineBox.trimmedLine("\u{200B}") == "\u{200B}")
        #expect(ShellBlockDrawLineBox.trimmedLine(" \u{200B} ") == "\u{200B}")
        #expect(ShellBlockDrawLineBox.trimmedLine("\t\u{200B}\n") == "\u{200B}")
        #expect(ShellBlockDrawLineBox.trimmedLine("\u{200B}rm is blocked") == "\u{200B}rm is blocked")
        #expect(ShellBlockDrawLineBox.trimmedLine("rm is blocked\u{200B}") == "rm is blocked\u{200B}")
        #expect(ShellBlockDrawLineBox.trimmedLine("r\u{200B}m") == "r\u{200B}m")
        #expect(ShellBlockDrawLineBox.trimmedLine(" \t\n\r\u{00A0}") == "")
        #expect(ShellBlockDrawLineBox.trimmedLine("") == "")
        #expect(ShellBlockDrawLineBox.trimmedLine("\u{000B}rm is blocked") == "\u{000B}rm is blocked")
        #expect(ShellBlockDrawLineBox.trimmedLine("\u{3000}rm is blocked") == "\u{3000}rm is blocked")
        #expect(ShellBlockDrawLineBox.trimmedLine(" \trm is blocked\r\n") == "rm is blocked")
        #expect(ShellBlockDrawLineBox.trimmedLine("\u{00A0}rm is blocked\u{00A0}") == "rm is blocked")
        #expect(ShellBlockDrawLineBox.trimmedLine("rm is blocked") == "rm is blocked")
        #expect(ShellBlockDrawLineBox.trimmedLine("\n") == "")
        #expect(ShellBlockDrawLineBox.trimmedLine("\r") == "")
        #expect(ShellBlockDrawLineBox.trimmedLine("\n\u{200B}\r") == "\u{200B}")
        #expect(ShellBlockDrawLineBox.trimmedLine("\n\u{200B}\n") == "\u{200B}")
        #expect(ShellBlockDrawLineBox.trimmedLine("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(ShellBlockDrawLineBox.trimmedLine("a\nb") == "a\nb")
    }

    @Test func aZeroWidthSpaceStaysOffTheBlockedShellLine() {
        let line = "rm is blocked"
        #expect(ShellBlockDraw.from(line: "\u{200B}" + line) == nil)
        #expect(ShellBlockDraw.from(line: line + "\u{200B}") == nil)
        #expect(ShellBlockDraw.from(line: " \u{200B}" + line) == nil)
        #expect(ShellBlockDraw.from(line: "\u{000B}" + line) == nil)
        #expect(ShellBlockDraw.from(line: "\u{3000}" + line) == nil)
        #expect(ShellBlockDraw.from(line: "\u{200B}") == nil)
        #expect(ShellBlockDraw.from(line: "\u{000B}") == nil)
        #expect(ShellBlockDraw.from(line: "\u{3000}") == nil)
        #expect(ShellBlockDraw.from(line: " " + line + " ") != nil)
        #expect(ShellBlockDraw.from(line: "\t" + line + "\r") != nil)
        #expect(ShellBlockDraw.from(line: "\u{00A0}" + line + "\u{00A0}") != nil)
        #expect(ShellBlockDraw.from(line: "\n" + line) != nil)
        #expect(ShellBlockDraw.from(line: line) != nil)
        let planned = ShellBlockDraw.from(line: " \t" + line + "\r\n")
        #expect(planned != nil)
        #expect(planned?.boltCaption(at: 0) == "Blocked")
    }
}
