import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the line trim inside `BrowserSetupDraw.from`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Browser setup line box")
struct BrowserSetupDrawLineBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(BrowserSetupDrawLineBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(BrowserSetupDrawLineBox.blankScalars.count == 5)
        #expect(BrowserSetupDrawLineBox.blankScalars.contains(" "))
        #expect(BrowserSetupDrawLineBox.blankScalars.contains("\t"))
        #expect(BrowserSetupDrawLineBox.blankScalars.contains("\n"))
        #expect(BrowserSetupDrawLineBox.blankScalars.contains("\r"))
        #expect(BrowserSetupDrawLineBox.blankScalars.contains("\u{00A0}"))
        #expect(!BrowserSetupDrawLineBox.blankScalars.contains("\u{200B}"))
        #expect(!BrowserSetupDrawLineBox.blankScalars.contains("\u{000B}"))
        #expect(!BrowserSetupDrawLineBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedLine() {
        #expect(BrowserSetupDrawLineBox.trimmedLine("\u{200B}") == "\u{200B}")
        #expect(BrowserSetupDrawLineBox.trimmedLine(" \u{200B} ") == "\u{200B}")
        #expect(BrowserSetupDrawLineBox.trimmedLine("\t\u{200B}\n") == "\u{200B}")
        #expect(BrowserSetupDrawLineBox.trimmedLine("\u{200B}Setup") == "\u{200B}Setup")
        #expect(BrowserSetupDrawLineBox.trimmedLine("Setup\u{200B}") == "Setup\u{200B}")
        #expect(BrowserSetupDrawLineBox.trimmedLine("H\u{200B}i") == "H\u{200B}i")
        #expect(BrowserSetupDrawLineBox.trimmedLine(" \t\n\r\u{00A0}") == "")
        #expect(BrowserSetupDrawLineBox.trimmedLine("") == "")
        #expect(BrowserSetupDrawLineBox.trimmedLine("\u{000B}Setup") == "\u{000B}Setup")
        #expect(BrowserSetupDrawLineBox.trimmedLine("\u{3000}Setup") == "\u{3000}Setup")
        #expect(BrowserSetupDrawLineBox.trimmedLine(" \tSetup\r\n") == "Setup")
        #expect(BrowserSetupDrawLineBox.trimmedLine("\u{00A0}Setup\u{00A0}") == "Setup")
        #expect(BrowserSetupDrawLineBox.trimmedLine("Setup") == "Setup")
        #expect(BrowserSetupDrawLineBox.trimmedLine("\n") == "")
        #expect(BrowserSetupDrawLineBox.trimmedLine("\r") == "")
        #expect(BrowserSetupDrawLineBox.trimmedLine("\n\u{200B}\r") == "\u{200B}")
        #expect(BrowserSetupDrawLineBox.trimmedLine("\n\u{200B}\n") == "\u{200B}")
        #expect(BrowserSetupDrawLineBox.trimmedLine("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
    }

    @Test func aZeroWidthSpaceStaysOffTheSetupLine() {
        let line = BrowserSetupDraw.line
        #expect(BrowserSetupDraw.from(line: "\u{200B}" + line) == nil)
        #expect(BrowserSetupDraw.from(line: line + "\u{200B}") == nil)
        #expect(BrowserSetupDraw.from(line: " \u{200B}" + line) == nil)
        #expect(BrowserSetupDraw.from(line: "\u{000B}" + line) == nil)
        #expect(BrowserSetupDraw.from(line: "\u{3000}" + line) == nil)
        #expect(BrowserSetupDraw.from(line: "\u{200B}") == nil)
        #expect(BrowserSetupDraw.from(line: " " + line + " ") != nil)
        #expect(BrowserSetupDraw.from(line: "\t" + line + "\r") != nil)
        #expect(BrowserSetupDraw.from(line: "\u{00A0}" + line + "\u{00A0}") != nil)
        #expect(BrowserSetupDraw.from(line: "\n" + line) != nil)
        #expect(BrowserSetupDraw.from(line: line) != nil)
        let planned = BrowserSetupDraw.from(line: " \t" + line + "\r\n")
        #expect(planned != nil)
        #expect(planned?.boltCaption(at: 0) == "Browser")
    }
}
