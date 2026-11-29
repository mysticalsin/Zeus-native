import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the line trim inside `SendSkipDraw.from`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Send skip line box")
struct SendSkipDrawLineBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(SendSkipDrawLineBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(SendSkipDrawLineBox.blankScalars.count == 5)
        #expect(SendSkipDrawLineBox.blankScalars.contains(" "))
        #expect(SendSkipDrawLineBox.blankScalars.contains("\t"))
        #expect(SendSkipDrawLineBox.blankScalars.contains("\n"))
        #expect(SendSkipDrawLineBox.blankScalars.contains("\r"))
        #expect(SendSkipDrawLineBox.blankScalars.contains("\u{00A0}"))
        #expect(!SendSkipDrawLineBox.blankScalars.contains("\u{200B}"))
        #expect(!SendSkipDrawLineBox.blankScalars.contains("\u{000B}"))
        #expect(!SendSkipDrawLineBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedLine() {
        #expect(SendSkipDrawLineBox.trimmedLine("\u{200B}") == "\u{200B}")
        #expect(SendSkipDrawLineBox.trimmedLine(" \u{200B} ") == "\u{200B}")
        #expect(SendSkipDrawLineBox.trimmedLine("\t\u{200B}\n") == "\u{200B}")
        #expect(SendSkipDrawLineBox.trimmedLine("\u{200B}Send") == "\u{200B}Send")
        #expect(SendSkipDrawLineBox.trimmedLine("Send\u{200B}") == "Send\u{200B}")
        #expect(SendSkipDrawLineBox.trimmedLine("S\u{200B}end") == "S\u{200B}end")
        #expect(SendSkipDrawLineBox.trimmedLine(" \t\n\r\u{00A0}") == "")
        #expect(SendSkipDrawLineBox.trimmedLine("") == "")
        #expect(SendSkipDrawLineBox.trimmedLine("\u{000B}Send") == "\u{000B}Send")
        #expect(SendSkipDrawLineBox.trimmedLine("\u{3000}Send") == "\u{3000}Send")
        #expect(SendSkipDrawLineBox.trimmedLine(" \tSend\r\n") == "Send")
        #expect(SendSkipDrawLineBox.trimmedLine("\u{00A0}Send\u{00A0}") == "Send")
        #expect(SendSkipDrawLineBox.trimmedLine("Send") == "Send")
        #expect(SendSkipDrawLineBox.trimmedLine("\n") == "")
        #expect(SendSkipDrawLineBox.trimmedLine("\r") == "")
        #expect(SendSkipDrawLineBox.trimmedLine("\n\u{200B}\r") == "\u{200B}")
        #expect(SendSkipDrawLineBox.trimmedLine("\n\u{200B}\n") == "\u{200B}")
        #expect(SendSkipDrawLineBox.trimmedLine("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(SendSkipDrawLineBox.trimmedLine("a\nb") == "a\nb")
    }

    @Test func aZeroWidthSpaceStaysOffTheSendLine() {
        let line = SendSkipDraw.line
        #expect(SendSkipDraw.from(line: "\u{200B}" + line) == nil)
        #expect(SendSkipDraw.from(line: line + "\u{200B}") == nil)
        #expect(SendSkipDraw.from(line: " \u{200B}" + line) == nil)
        #expect(SendSkipDraw.from(line: "\u{000B}" + line) == nil)
        #expect(SendSkipDraw.from(line: "\u{3000}" + line) == nil)
        #expect(SendSkipDraw.from(line: "\u{200B}") == nil)
        #expect(SendSkipDraw.from(line: "\u{000B}") == nil)
        #expect(SendSkipDraw.from(line: "\u{3000}") == nil)
        #expect(SendSkipDraw.from(line: " " + line + " ") != nil)
        #expect(SendSkipDraw.from(line: "\t" + line + "\r") != nil)
        #expect(SendSkipDraw.from(line: "\u{00A0}" + line + "\u{00A0}") != nil)
        #expect(SendSkipDraw.from(line: "\n" + line) != nil)
        #expect(SendSkipDraw.from(line: line) != nil)
        let planned = SendSkipDraw.from(line: " \t" + line + "\r\n")
        #expect(planned != nil)
        #expect(planned?.boltCaption(at: 0) == "Send")
    }
}
