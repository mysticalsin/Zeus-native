import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the line trim inside `DriveAccessDraw.from`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Drive access line box")
struct DriveAccessDrawLineBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(DriveAccessDrawLineBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(DriveAccessDrawLineBox.blankScalars.count == 5)
        #expect(DriveAccessDrawLineBox.blankScalars.contains(" "))
        #expect(DriveAccessDrawLineBox.blankScalars.contains("\t"))
        #expect(DriveAccessDrawLineBox.blankScalars.contains("\n"))
        #expect(DriveAccessDrawLineBox.blankScalars.contains("\r"))
        #expect(DriveAccessDrawLineBox.blankScalars.contains("\u{00A0}"))
        #expect(!DriveAccessDrawLineBox.blankScalars.contains("\u{200B}"))
        #expect(!DriveAccessDrawLineBox.blankScalars.contains("\u{000B}"))
        #expect(!DriveAccessDrawLineBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedLine() {
        #expect(DriveAccessDrawLineBox.trimmedLine("\u{200B}") == "\u{200B}")
        #expect(DriveAccessDrawLineBox.trimmedLine(" \u{200B} ") == "\u{200B}")
        #expect(DriveAccessDrawLineBox.trimmedLine("\t\u{200B}\n") == "\u{200B}")
        #expect(DriveAccessDrawLineBox.trimmedLine("\u{200B}Drive") == "\u{200B}Drive")
        #expect(DriveAccessDrawLineBox.trimmedLine("Drive\u{200B}") == "Drive\u{200B}")
        #expect(DriveAccessDrawLineBox.trimmedLine("Dr\u{200B}ive") == "Dr\u{200B}ive")
        #expect(DriveAccessDrawLineBox.trimmedLine(" \t\n\r\u{00A0}") == "")
        #expect(DriveAccessDrawLineBox.trimmedLine("") == "")
        #expect(DriveAccessDrawLineBox.trimmedLine("\u{000B}Drive") == "\u{000B}Drive")
        #expect(DriveAccessDrawLineBox.trimmedLine("\u{3000}Drive") == "\u{3000}Drive")
        #expect(DriveAccessDrawLineBox.trimmedLine(" \tDrive\r\n") == "Drive")
        #expect(DriveAccessDrawLineBox.trimmedLine("\u{00A0}Drive\u{00A0}") == "Drive")
        #expect(DriveAccessDrawLineBox.trimmedLine("Drive") == "Drive")
        #expect(DriveAccessDrawLineBox.trimmedLine("\n") == "")
        #expect(DriveAccessDrawLineBox.trimmedLine("\r") == "")
        #expect(DriveAccessDrawLineBox.trimmedLine("\n\u{200B}\r") == "\u{200B}")
        #expect(DriveAccessDrawLineBox.trimmedLine("\n\u{200B}\n") == "\u{200B}")
        #expect(DriveAccessDrawLineBox.trimmedLine("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
    }

    @Test func aZeroWidthSpaceStaysOffTheAccessLine() {
        let line = DriveAccessDraw.line
        let lead = "I need Accessibility access to drive your Mac."
        #expect(DriveAccessDraw.from(line: "\u{200B}" + line) == nil)
        #expect(DriveAccessDraw.from(line: lead + "\u{200B}") == nil)
        #expect(DriveAccessDraw.from(line: line + "\u{200B}") != nil)
        #expect(DriveAccessDraw.from(line: " \u{200B}" + line) == nil)
        #expect(DriveAccessDraw.from(line: "\u{000B}" + line) == nil)
        #expect(DriveAccessDraw.from(line: "\u{3000}" + line) == nil)
        #expect(DriveAccessDraw.from(line: "\u{200B}") == nil)
        #expect(DriveAccessDraw.from(line: " " + line + " ") != nil)
        #expect(DriveAccessDraw.from(line: "\t" + line + "\r") != nil)
        #expect(DriveAccessDraw.from(line: "\u{00A0}" + line + "\u{00A0}") != nil)
        #expect(DriveAccessDraw.from(line: "\n" + line) != nil)
        #expect(DriveAccessDraw.from(line: line) != nil)
        let planned = DriveAccessDraw.from(line: " \t" + line + "\r\n")
        #expect(planned != nil)
        #expect(planned?.boltCaption(at: 0) == "Accessibility")
    }
}
