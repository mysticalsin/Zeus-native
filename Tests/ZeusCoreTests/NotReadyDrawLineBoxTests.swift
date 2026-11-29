import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the line trim inside `NotReadyDraw.from`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Not ready line box")
struct NotReadyDrawLineBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(NotReadyDrawLineBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(NotReadyDrawLineBox.blankScalars.count == 5)
        #expect(NotReadyDrawLineBox.blankScalars.contains(" "))
        #expect(NotReadyDrawLineBox.blankScalars.contains("\t"))
        #expect(NotReadyDrawLineBox.blankScalars.contains("\n"))
        #expect(NotReadyDrawLineBox.blankScalars.contains("\r"))
        #expect(NotReadyDrawLineBox.blankScalars.contains("\u{00A0}"))
        #expect(!NotReadyDrawLineBox.blankScalars.contains("\u{200B}"))
        #expect(!NotReadyDrawLineBox.blankScalars.contains("\u{000B}"))
        #expect(!NotReadyDrawLineBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedLine() {
        #expect(NotReadyDrawLineBox.trimmedLine("\u{200B}") == "\u{200B}")
        #expect(NotReadyDrawLineBox.trimmedLine(" \u{200B} ") == "\u{200B}")
        #expect(NotReadyDrawLineBox.trimmedLine("\t\u{200B}\n") == "\u{200B}")
        #expect(NotReadyDrawLineBox.trimmedLine("\u{200B}Ready") == "\u{200B}Ready")
        #expect(NotReadyDrawLineBox.trimmedLine("Ready\u{200B}") == "Ready\u{200B}")
        #expect(NotReadyDrawLineBox.trimmedLine("H\u{200B}i") == "H\u{200B}i")
        #expect(NotReadyDrawLineBox.trimmedLine(" \t\n\r\u{00A0}") == "")
        #expect(NotReadyDrawLineBox.trimmedLine("") == "")
        #expect(NotReadyDrawLineBox.trimmedLine("\u{000B}Ready") == "\u{000B}Ready")
        #expect(NotReadyDrawLineBox.trimmedLine("\u{3000}Ready") == "\u{3000}Ready")
        #expect(NotReadyDrawLineBox.trimmedLine(" \tReady\r\n") == "Ready")
        #expect(NotReadyDrawLineBox.trimmedLine("\u{00A0}Ready\u{00A0}") == "Ready")
        #expect(NotReadyDrawLineBox.trimmedLine("Ready") == "Ready")
        #expect(NotReadyDrawLineBox.trimmedLine("\n") == "")
        #expect(NotReadyDrawLineBox.trimmedLine("\r") == "")
        #expect(NotReadyDrawLineBox.trimmedLine("\n\u{200B}\r") == "\u{200B}")
        #expect(NotReadyDrawLineBox.trimmedLine("\n\u{200B}\n") == "\u{200B}")
        #expect(NotReadyDrawLineBox.trimmedLine("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(NotReadyDrawLineBox.trimmedLine("a\nb") == "a\nb")
    }

    @Test func aZeroWidthSpaceStaysOffTheNotReadyLine() {
        let line = NotReadyDraw.line
        #expect(NotReadyDraw.from(line: "\u{200B}" + line) == nil)
        #expect(NotReadyDraw.from(line: line + "\u{200B}") == nil)
        #expect(NotReadyDraw.from(line: " \u{200B}" + line) == nil)
        #expect(NotReadyDraw.from(line: "\u{000B}" + line) == nil)
        #expect(NotReadyDraw.from(line: "\u{3000}" + line) == nil)
        #expect(NotReadyDraw.from(line: "\u{200B}") == nil)
        #expect(NotReadyDraw.from(line: " " + line + " ") != nil)
        #expect(NotReadyDraw.from(line: "\t" + line + "\r") != nil)
        #expect(NotReadyDraw.from(line: "\u{00A0}" + line + "\u{00A0}") != nil)
        #expect(NotReadyDraw.from(line: "\n" + line) != nil)
        #expect(NotReadyDraw.from(line: line) != nil)
        let planned = NotReadyDraw.from(line: " \t" + line + "\r\n")
        #expect(planned != nil)
        #expect(planned?.boltCaption(at: 0) == "Zeus")
    }
}
