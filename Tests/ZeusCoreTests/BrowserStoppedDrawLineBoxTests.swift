import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the line trim inside `BrowserStoppedDraw.from`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Browser stopped line box")
struct BrowserStoppedDrawLineBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(BrowserStoppedDrawLineBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(BrowserStoppedDrawLineBox.blankScalars.count == 5)
        #expect(BrowserStoppedDrawLineBox.blankScalars.contains(" "))
        #expect(BrowserStoppedDrawLineBox.blankScalars.contains("\t"))
        #expect(BrowserStoppedDrawLineBox.blankScalars.contains("\n"))
        #expect(BrowserStoppedDrawLineBox.blankScalars.contains("\r"))
        #expect(BrowserStoppedDrawLineBox.blankScalars.contains("\u{00A0}"))
        #expect(!BrowserStoppedDrawLineBox.blankScalars.contains("\u{200B}"))
        #expect(!BrowserStoppedDrawLineBox.blankScalars.contains("\u{000B}"))
        #expect(!BrowserStoppedDrawLineBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedLine() {
        #expect(BrowserStoppedDrawLineBox.trimmedLine("\u{200B}") == "\u{200B}")
        #expect(BrowserStoppedDrawLineBox.trimmedLine(" \u{200B} ") == "\u{200B}")
        #expect(BrowserStoppedDrawLineBox.trimmedLine("\t\u{200B}\n") == "\u{200B}")
        #expect(BrowserStoppedDrawLineBox.trimmedLine("\u{200B}Stopped") == "\u{200B}Stopped")
        #expect(BrowserStoppedDrawLineBox.trimmedLine("Stopped\u{200B}") == "Stopped\u{200B}")
        #expect(BrowserStoppedDrawLineBox.trimmedLine("H\u{200B}i") == "H\u{200B}i")
        #expect(BrowserStoppedDrawLineBox.trimmedLine(" \t\n\r\u{00A0}") == "")
        #expect(BrowserStoppedDrawLineBox.trimmedLine("") == "")
        #expect(BrowserStoppedDrawLineBox.trimmedLine("\u{000B}Stopped") == "\u{000B}Stopped")
        #expect(BrowserStoppedDrawLineBox.trimmedLine("\u{3000}Stopped") == "\u{3000}Stopped")
        #expect(BrowserStoppedDrawLineBox.trimmedLine(" \tStopped\r\n") == "Stopped")
        #expect(BrowserStoppedDrawLineBox.trimmedLine("\u{00A0}Stopped\u{00A0}") == "Stopped")
        #expect(BrowserStoppedDrawLineBox.trimmedLine("Stopped") == "Stopped")
        #expect(BrowserStoppedDrawLineBox.trimmedLine("\n") == "")
        #expect(BrowserStoppedDrawLineBox.trimmedLine("\r") == "")
        #expect(BrowserStoppedDrawLineBox.trimmedLine("\n\u{200B}\r") == "\u{200B}")
        #expect(BrowserStoppedDrawLineBox.trimmedLine("\n\u{200B}\n") == "\u{200B}")
        #expect(BrowserStoppedDrawLineBox.trimmedLine("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
    }

    @Test func aZeroWidthSpaceStaysOffTheStoppedLine() {
        let line = BrowserStoppedDraw.line
        #expect(BrowserStoppedDraw.from(line: "\u{200B}" + line) == nil)
        #expect(BrowserStoppedDraw.from(line: line + "\u{200B}") == nil)
        #expect(BrowserStoppedDraw.from(line: " \u{200B}" + line) == nil)
        #expect(BrowserStoppedDraw.from(line: "\u{000B}" + line) == nil)
        #expect(BrowserStoppedDraw.from(line: "\u{3000}" + line) == nil)
        #expect(BrowserStoppedDraw.from(line: "\u{200B}") == nil)
        #expect(BrowserStoppedDraw.from(line: " " + line + " ") != nil)
        #expect(BrowserStoppedDraw.from(line: "\t" + line + "\r") != nil)
        #expect(BrowserStoppedDraw.from(line: "\u{00A0}" + line + "\u{00A0}") != nil)
        #expect(BrowserStoppedDraw.from(line: "\n" + line) != nil)
        #expect(BrowserStoppedDraw.from(line: line) != nil)
        let planned = BrowserStoppedDraw.from(line: " \t" + line + "\r\n")
        #expect(planned != nil)
        #expect(planned?.boltCaption(at: 0) == "Browser")
    }
}
