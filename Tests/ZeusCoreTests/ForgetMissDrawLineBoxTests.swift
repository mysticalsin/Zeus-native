import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the line trim inside `ForgetMissDraw.from`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Forget miss line box")
struct ForgetMissDrawLineBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(ForgetMissDrawLineBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(ForgetMissDrawLineBox.blankScalars.count == 5)
        #expect(ForgetMissDrawLineBox.blankScalars.contains(" "))
        #expect(ForgetMissDrawLineBox.blankScalars.contains("\t"))
        #expect(ForgetMissDrawLineBox.blankScalars.contains("\n"))
        #expect(ForgetMissDrawLineBox.blankScalars.contains("\r"))
        #expect(ForgetMissDrawLineBox.blankScalars.contains("\u{00A0}"))
        #expect(!ForgetMissDrawLineBox.blankScalars.contains("\u{200B}"))
        #expect(!ForgetMissDrawLineBox.blankScalars.contains("\u{000B}"))
        #expect(!ForgetMissDrawLineBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedLine() {
        #expect(ForgetMissDrawLineBox.trimmedLine("\u{200B}") == "\u{200B}")
        #expect(ForgetMissDrawLineBox.trimmedLine(" \u{200B} ") == "\u{200B}")
        #expect(ForgetMissDrawLineBox.trimmedLine("\t\u{200B}\n") == "\u{200B}")
        #expect(ForgetMissDrawLineBox.trimmedLine("\u{200B}Forget") == "\u{200B}Forget")
        #expect(ForgetMissDrawLineBox.trimmedLine("Forget\u{200B}") == "Forget\u{200B}")
        #expect(ForgetMissDrawLineBox.trimmedLine("H\u{200B}i") == "H\u{200B}i")
        #expect(ForgetMissDrawLineBox.trimmedLine(" \t\n\r\u{00A0}") == "")
        #expect(ForgetMissDrawLineBox.trimmedLine("") == "")
        #expect(ForgetMissDrawLineBox.trimmedLine("\u{000B}Forget") == "\u{000B}Forget")
        #expect(ForgetMissDrawLineBox.trimmedLine("\u{3000}Forget") == "\u{3000}Forget")
        #expect(ForgetMissDrawLineBox.trimmedLine(" \tForget\r\n") == "Forget")
        #expect(ForgetMissDrawLineBox.trimmedLine("\u{00A0}Forget\u{00A0}") == "Forget")
        #expect(ForgetMissDrawLineBox.trimmedLine("Forget") == "Forget")
        #expect(ForgetMissDrawLineBox.trimmedLine("\n") == "")
        #expect(ForgetMissDrawLineBox.trimmedLine("\r") == "")
        #expect(ForgetMissDrawLineBox.trimmedLine("\n\u{200B}\r") == "\u{200B}")
        #expect(ForgetMissDrawLineBox.trimmedLine("\n\u{200B}\n") == "\u{200B}")
        #expect(ForgetMissDrawLineBox.trimmedLine("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
    }

    @Test func aZeroWidthSpaceStaysOffTheForgetLine() {
        let line = ForgetMissDraw.line
        #expect(ForgetMissDraw.from(line: "\u{200B}" + line) == nil)
        #expect(ForgetMissDraw.from(line: line + "\u{200B}") == nil)
        #expect(ForgetMissDraw.from(line: " \u{200B}" + line) == nil)
        #expect(ForgetMissDraw.from(line: "\u{000B}" + line) == nil)
        #expect(ForgetMissDraw.from(line: "\u{3000}" + line) == nil)
        #expect(ForgetMissDraw.from(line: "\u{200B}") == nil)
        #expect(ForgetMissDraw.from(line: " " + line + " ") != nil)
        #expect(ForgetMissDraw.from(line: "\t" + line + "\r") != nil)
        #expect(ForgetMissDraw.from(line: "\u{00A0}" + line + "\u{00A0}") != nil)
        #expect(ForgetMissDraw.from(line: "\n" + line) != nil)
        #expect(ForgetMissDraw.from(line: line) != nil)
        let planned = ForgetMissDraw.from(line: " \t" + line + "\r\n")
        #expect(planned != nil)
        #expect(planned?.boltCaption(at: 0) == "Forget")
    }
}
