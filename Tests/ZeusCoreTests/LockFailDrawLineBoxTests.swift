import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the line trim inside `LockFailDraw.from`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Lock fail line box")
struct LockFailDrawLineBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(LockFailDrawLineBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(LockFailDrawLineBox.blankScalars.count == 5)
        #expect(LockFailDrawLineBox.blankScalars.contains(" "))
        #expect(LockFailDrawLineBox.blankScalars.contains("\t"))
        #expect(LockFailDrawLineBox.blankScalars.contains("\n"))
        #expect(LockFailDrawLineBox.blankScalars.contains("\r"))
        #expect(LockFailDrawLineBox.blankScalars.contains("\u{00A0}"))
        #expect(!LockFailDrawLineBox.blankScalars.contains("\u{200B}"))
        #expect(!LockFailDrawLineBox.blankScalars.contains("\u{000B}"))
        #expect(!LockFailDrawLineBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedLine() {
        #expect(LockFailDrawLineBox.trimmedLine("\u{200B}") == "\u{200B}")
        #expect(LockFailDrawLineBox.trimmedLine(" \u{200B} ") == "\u{200B}")
        #expect(LockFailDrawLineBox.trimmedLine("\t\u{200B}\n") == "\u{200B}")
        #expect(LockFailDrawLineBox.trimmedLine("\u{200B}Lock") == "\u{200B}Lock")
        #expect(LockFailDrawLineBox.trimmedLine("Lock\u{200B}") == "Lock\u{200B}")
        #expect(LockFailDrawLineBox.trimmedLine("L\u{200B}ock") == "L\u{200B}ock")
        #expect(LockFailDrawLineBox.trimmedLine(" \t\n\r\u{00A0}") == "")
        #expect(LockFailDrawLineBox.trimmedLine("") == "")
        #expect(LockFailDrawLineBox.trimmedLine("\u{000B}Lock") == "\u{000B}Lock")
        #expect(LockFailDrawLineBox.trimmedLine("\u{3000}Lock") == "\u{3000}Lock")
        #expect(LockFailDrawLineBox.trimmedLine(" \tLock\r\n") == "Lock")
        #expect(LockFailDrawLineBox.trimmedLine("\u{00A0}Lock\u{00A0}") == "Lock")
        #expect(LockFailDrawLineBox.trimmedLine("Lock") == "Lock")
        #expect(LockFailDrawLineBox.trimmedLine("\n") == "")
        #expect(LockFailDrawLineBox.trimmedLine("\r") == "")
        #expect(LockFailDrawLineBox.trimmedLine("\n\u{200B}\r") == "\u{200B}")
        #expect(LockFailDrawLineBox.trimmedLine("\n\u{200B}\n") == "\u{200B}")
        #expect(LockFailDrawLineBox.trimmedLine("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
    }

    @Test func aZeroWidthSpaceStaysOffTheLockLine() {
        let line = LockFailDraw.line
        #expect(LockFailDraw.from(line: "\u{200B}" + line) == nil)
        #expect(LockFailDraw.from(line: line + "\u{200B}") == nil)
        #expect(LockFailDraw.from(line: " \u{200B}" + line) == nil)
        #expect(LockFailDraw.from(line: "\u{000B}" + line) == nil)
        #expect(LockFailDraw.from(line: "\u{3000}" + line) == nil)
        #expect(LockFailDraw.from(line: "\u{200B}") == nil)
        #expect(LockFailDraw.from(line: " " + line + " ") != nil)
        #expect(LockFailDraw.from(line: "\t" + line + "\r") != nil)
        #expect(LockFailDraw.from(line: "\u{00A0}" + line + "\u{00A0}") != nil)
        #expect(LockFailDraw.from(line: "\n" + line) != nil)
        #expect(LockFailDraw.from(line: line) != nil)
        let planned = LockFailDraw.from(line: " \t" + line + "\r\n")
        #expect(planned != nil)
        #expect(planned?.boltCaption(at: 0) == "Lock")
    }
}
