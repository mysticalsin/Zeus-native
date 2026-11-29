import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the line trim inside `DriveBusyDraw.from`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Drive busy line box")
struct DriveBusyDrawLineBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(DriveBusyDrawLineBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(DriveBusyDrawLineBox.blankScalars.count == 5)
        #expect(DriveBusyDrawLineBox.blankScalars.contains(" "))
        #expect(DriveBusyDrawLineBox.blankScalars.contains("\t"))
        #expect(DriveBusyDrawLineBox.blankScalars.contains("\n"))
        #expect(DriveBusyDrawLineBox.blankScalars.contains("\r"))
        #expect(DriveBusyDrawLineBox.blankScalars.contains("\u{00A0}"))
        #expect(!DriveBusyDrawLineBox.blankScalars.contains("\u{200B}"))
        #expect(!DriveBusyDrawLineBox.blankScalars.contains("\u{000B}"))
        #expect(!DriveBusyDrawLineBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedLine() {
        #expect(DriveBusyDrawLineBox.trimmedLine("\u{200B}") == "\u{200B}")
        #expect(DriveBusyDrawLineBox.trimmedLine(" \u{200B} ") == "\u{200B}")
        #expect(DriveBusyDrawLineBox.trimmedLine("\t\u{200B}\n") == "\u{200B}")
        #expect(DriveBusyDrawLineBox.trimmedLine("\u{200B}Drive") == "\u{200B}Drive")
        #expect(DriveBusyDrawLineBox.trimmedLine("Drive\u{200B}") == "Drive\u{200B}")
        #expect(DriveBusyDrawLineBox.trimmedLine("H\u{200B}i") == "H\u{200B}i")
        #expect(DriveBusyDrawLineBox.trimmedLine(" \t\n\r\u{00A0}") == "")
        #expect(DriveBusyDrawLineBox.trimmedLine("") == "")
        #expect(DriveBusyDrawLineBox.trimmedLine("\u{000B}Drive") == "\u{000B}Drive")
        #expect(DriveBusyDrawLineBox.trimmedLine("\u{3000}Drive") == "\u{3000}Drive")
        #expect(DriveBusyDrawLineBox.trimmedLine(" \tDrive\r\n") == "Drive")
        #expect(DriveBusyDrawLineBox.trimmedLine("\u{00A0}Drive\u{00A0}") == "Drive")
        #expect(DriveBusyDrawLineBox.trimmedLine("Drive") == "Drive")
        #expect(DriveBusyDrawLineBox.trimmedLine("\n") == "")
        #expect(DriveBusyDrawLineBox.trimmedLine("\r") == "")
        #expect(DriveBusyDrawLineBox.trimmedLine("\n\u{200B}\r") == "\u{200B}")
        #expect(DriveBusyDrawLineBox.trimmedLine("\n\u{200B}\n") == "\u{200B}")
        #expect(DriveBusyDrawLineBox.trimmedLine("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
    }

    @Test func aZeroWidthSpaceStaysOffTheBusyLine() {
        let line = DriveBusyDraw.line
        #expect(DriveBusyDraw.from(line: "\u{200B}" + line) == nil)
        #expect(DriveBusyDraw.from(line: line + "\u{200B}") == nil)
        #expect(DriveBusyDraw.from(line: " \u{200B}" + line) == nil)
        #expect(DriveBusyDraw.from(line: "\u{000B}" + line) == nil)
        #expect(DriveBusyDraw.from(line: "\u{3000}" + line) == nil)
        #expect(DriveBusyDraw.from(line: "\u{200B}") == nil)
        #expect(DriveBusyDraw.from(line: " " + line + " ") != nil)
        #expect(DriveBusyDraw.from(line: "\t" + line + "\r") != nil)
        #expect(DriveBusyDraw.from(line: "\u{00A0}" + line + "\u{00A0}") != nil)
        #expect(DriveBusyDraw.from(line: "\n" + line) != nil)
        #expect(DriveBusyDraw.from(line: line) != nil)
        let planned = DriveBusyDraw.from(line: " \t" + line + "\r\n")
        #expect(planned != nil)
        #expect(planned?.boltCaption(at: 0) == "Drive")
    }
}
