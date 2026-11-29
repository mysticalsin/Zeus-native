import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the line trim inside `ForgotDraw.from`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Forgot line box")
struct ForgotDrawLineBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(ForgotDrawLineBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(ForgotDrawLineBox.blankScalars.count == 5)
        #expect(ForgotDrawLineBox.blankScalars.contains(" "))
        #expect(ForgotDrawLineBox.blankScalars.contains("\t"))
        #expect(ForgotDrawLineBox.blankScalars.contains("\n"))
        #expect(ForgotDrawLineBox.blankScalars.contains("\r"))
        #expect(ForgotDrawLineBox.blankScalars.contains("\u{00A0}"))
        #expect(!ForgotDrawLineBox.blankScalars.contains("\u{200B}"))
        #expect(!ForgotDrawLineBox.blankScalars.contains("\u{000B}"))
        #expect(!ForgotDrawLineBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedLine() {
        #expect(ForgotDrawLineBox.trimmedLine("\u{200B}") == "\u{200B}")
        #expect(ForgotDrawLineBox.trimmedLine(" \u{200B} ") == "\u{200B}")
        #expect(ForgotDrawLineBox.trimmedLine("\t\u{200B}\n") == "\u{200B}")
        #expect(ForgotDrawLineBox.trimmedLine("\u{200B}Forgot") == "\u{200B}Forgot")
        #expect(ForgotDrawLineBox.trimmedLine("Forgot\u{200B}") == "Forgot\u{200B}")
        #expect(ForgotDrawLineBox.trimmedLine("H\u{200B}i") == "H\u{200B}i")
        #expect(ForgotDrawLineBox.trimmedLine(" \t\n\r\u{00A0}") == "")
        #expect(ForgotDrawLineBox.trimmedLine("") == "")
        #expect(ForgotDrawLineBox.trimmedLine("\u{000B}Forgot") == "\u{000B}Forgot")
        #expect(ForgotDrawLineBox.trimmedLine("\u{3000}Forgot") == "\u{3000}Forgot")
        #expect(ForgotDrawLineBox.trimmedLine(" \tForgot\r\n") == "Forgot")
        #expect(ForgotDrawLineBox.trimmedLine("\u{00A0}Forgot\u{00A0}") == "Forgot")
        #expect(ForgotDrawLineBox.trimmedLine("Forgot") == "Forgot")
        #expect(ForgotDrawLineBox.trimmedLine("\n") == "")
        #expect(ForgotDrawLineBox.trimmedLine("\r") == "")
        #expect(ForgotDrawLineBox.trimmedLine("\n\u{200B}\r") == "\u{200B}")
        #expect(ForgotDrawLineBox.trimmedLine("\n\u{200B}\n") == "\u{200B}")
        #expect(ForgotDrawLineBox.trimmedLine("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
    }

    @Test func aZeroWidthSpaceStaysOffTheForgotLine() {
        let line = ForgotDraw.line
        #expect(ForgotDraw.from(line: "\u{200B}" + line) == nil)
        #expect(ForgotDraw.from(line: line + "\u{200B}") == nil)
        #expect(ForgotDraw.from(line: " \u{200B}" + line) == nil)
        #expect(ForgotDraw.from(line: "\u{000B}" + line) == nil)
        #expect(ForgotDraw.from(line: "\u{3000}" + line) == nil)
        #expect(ForgotDraw.from(line: "\u{200B}") == nil)
        #expect(ForgotDraw.from(line: " " + line + " ") != nil)
        #expect(ForgotDraw.from(line: "\t" + line + "\r") != nil)
        #expect(ForgotDraw.from(line: "\u{00A0}" + line + "\u{00A0}") != nil)
        #expect(ForgotDraw.from(line: "\n" + line) != nil)
        #expect(ForgotDraw.from(line: line) != nil)
        let planned = ForgotDraw.from(line: " \t" + line + "\r\n")
        #expect(planned != nil)
        #expect(planned?.boltCaption(at: 0) == "Forgot")
    }
}
