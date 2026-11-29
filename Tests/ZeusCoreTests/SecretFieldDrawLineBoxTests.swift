import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the line trim inside `SecretFieldDraw.from`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Secret field line box")
struct SecretFieldDrawLineBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(SecretFieldDrawLineBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(SecretFieldDrawLineBox.blankScalars.count == 5)
        #expect(SecretFieldDrawLineBox.blankScalars.contains(" "))
        #expect(SecretFieldDrawLineBox.blankScalars.contains("\t"))
        #expect(SecretFieldDrawLineBox.blankScalars.contains("\n"))
        #expect(SecretFieldDrawLineBox.blankScalars.contains("\r"))
        #expect(SecretFieldDrawLineBox.blankScalars.contains("\u{00A0}"))
        #expect(!SecretFieldDrawLineBox.blankScalars.contains("\u{200B}"))
        #expect(!SecretFieldDrawLineBox.blankScalars.contains("\u{000B}"))
        #expect(!SecretFieldDrawLineBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedLine() {
        #expect(SecretFieldDrawLineBox.trimmedLine("\u{200B}") == "\u{200B}")
        #expect(SecretFieldDrawLineBox.trimmedLine(" \u{200B} ") == "\u{200B}")
        #expect(SecretFieldDrawLineBox.trimmedLine("\t\u{200B}\n") == "\u{200B}")
        #expect(SecretFieldDrawLineBox.trimmedLine("\u{200B}Secret") == "\u{200B}Secret")
        #expect(SecretFieldDrawLineBox.trimmedLine("Secret\u{200B}") == "Secret\u{200B}")
        #expect(SecretFieldDrawLineBox.trimmedLine("S\u{200B}ecret") == "S\u{200B}ecret")
        #expect(SecretFieldDrawLineBox.trimmedLine(" \t\n\r\u{00A0}") == "")
        #expect(SecretFieldDrawLineBox.trimmedLine("") == "")
        #expect(SecretFieldDrawLineBox.trimmedLine("\u{000B}Secret") == "\u{000B}Secret")
        #expect(SecretFieldDrawLineBox.trimmedLine("\u{3000}Secret") == "\u{3000}Secret")
        #expect(SecretFieldDrawLineBox.trimmedLine(" \tSecret\r\n") == "Secret")
        #expect(SecretFieldDrawLineBox.trimmedLine("\u{00A0}Secret\u{00A0}") == "Secret")
        #expect(SecretFieldDrawLineBox.trimmedLine("Secret") == "Secret")
        #expect(SecretFieldDrawLineBox.trimmedLine("\n") == "")
        #expect(SecretFieldDrawLineBox.trimmedLine("\r") == "")
        #expect(SecretFieldDrawLineBox.trimmedLine("\n\u{200B}\r") == "\u{200B}")
        #expect(SecretFieldDrawLineBox.trimmedLine("\n\u{200B}\n") == "\u{200B}")
        #expect(SecretFieldDrawLineBox.trimmedLine("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(SecretFieldDrawLineBox.trimmedLine("a\nb") == "a\nb")
    }

    @Test func aZeroWidthSpaceStaysOffTheSecretLine() {
        let line = SecretFieldDraw.lines[0]
        #expect(SecretFieldDraw.from(line: "\u{200B}" + line) == nil)
        #expect(SecretFieldDraw.from(line: line + "\u{200B}") == nil)
        #expect(SecretFieldDraw.from(line: " \u{200B}" + line) == nil)
        #expect(SecretFieldDraw.from(line: "\u{000B}" + line) == nil)
        #expect(SecretFieldDraw.from(line: "\u{3000}" + line) == nil)
        #expect(SecretFieldDraw.from(line: "\u{200B}") == nil)
        #expect(SecretFieldDraw.from(line: "\u{000B}") == nil)
        #expect(SecretFieldDraw.from(line: "\u{3000}") == nil)
        #expect(SecretFieldDraw.from(line: " " + line + " ") != nil)
        #expect(SecretFieldDraw.from(line: "\t" + line + "\r") != nil)
        #expect(SecretFieldDraw.from(line: "\u{00A0}" + line + "\u{00A0}") != nil)
        #expect(SecretFieldDraw.from(line: "\n" + line) != nil)
        #expect(SecretFieldDraw.from(line: line) != nil)
        let planned = SecretFieldDraw.from(line: " \t" + line + "\r\n")
        #expect(planned != nil)
        #expect(planned?.boltCaption(at: 0) == "Secret")
    }
}
