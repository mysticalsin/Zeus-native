import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the line trim inside `ControlOffDraw.from`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Control off line box")
struct ControlOffDrawLineBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(ControlOffDrawLineBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(ControlOffDrawLineBox.blankScalars.count == 5)
        #expect(ControlOffDrawLineBox.blankScalars.contains(" "))
        #expect(ControlOffDrawLineBox.blankScalars.contains("\t"))
        #expect(ControlOffDrawLineBox.blankScalars.contains("\n"))
        #expect(ControlOffDrawLineBox.blankScalars.contains("\r"))
        #expect(ControlOffDrawLineBox.blankScalars.contains("\u{00A0}"))
        #expect(!ControlOffDrawLineBox.blankScalars.contains("\u{200B}"))
        #expect(!ControlOffDrawLineBox.blankScalars.contains("\u{000B}"))
        #expect(!ControlOffDrawLineBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedLine() {
        #expect(ControlOffDrawLineBox.trimmedLine("\u{200B}") == "\u{200B}")
        #expect(ControlOffDrawLineBox.trimmedLine(" \u{200B} ") == "\u{200B}")
        #expect(ControlOffDrawLineBox.trimmedLine("\t\u{200B}\n") == "\u{200B}")
        #expect(ControlOffDrawLineBox.trimmedLine("\u{200B}Off") == "\u{200B}Off")
        #expect(ControlOffDrawLineBox.trimmedLine("Off\u{200B}") == "Off\u{200B}")
        #expect(ControlOffDrawLineBox.trimmedLine("H\u{200B}i") == "H\u{200B}i")
        #expect(ControlOffDrawLineBox.trimmedLine(" \t\n\r\u{00A0}") == "")
        #expect(ControlOffDrawLineBox.trimmedLine("") == "")
        #expect(ControlOffDrawLineBox.trimmedLine("\u{000B}Off") == "\u{000B}Off")
        #expect(ControlOffDrawLineBox.trimmedLine("\u{3000}Off") == "\u{3000}Off")
        #expect(ControlOffDrawLineBox.trimmedLine(" \tOff\r\n") == "Off")
        #expect(ControlOffDrawLineBox.trimmedLine("\u{00A0}Off\u{00A0}") == "Off")
        #expect(ControlOffDrawLineBox.trimmedLine("Off") == "Off")
        #expect(ControlOffDrawLineBox.trimmedLine("\n") == "")
        #expect(ControlOffDrawLineBox.trimmedLine("\r") == "")
        #expect(ControlOffDrawLineBox.trimmedLine("\n\u{200B}\r") == "\u{200B}")
        #expect(ControlOffDrawLineBox.trimmedLine("\n\u{200B}\n") == "\u{200B}")
        #expect(ControlOffDrawLineBox.trimmedLine("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
    }

    @Test func aZeroWidthSpaceStaysOnAControlOffLine() {
        let line = "I didn't run that action. Command-line control is off. Turn on 'Allow command-line control' in Settings."
        #expect(ControlOffDraw.from(line: "\u{200B}") == nil)
        #expect(ControlOffDraw.from(line: "\u{000B}") == nil)
        #expect(ControlOffDraw.from(line: "\u{3000}") == nil)
        #expect(ControlOffDraw.from(line: "\u{200B}" + line) != nil)
        #expect(ControlOffDraw.from(line: line + "\u{200B}") != nil)
        #expect(ControlOffDraw.from(line: " \u{200B}" + line) != nil)
        #expect(ControlOffDraw.from(line: "\u{000B}" + line) != nil)
        #expect(ControlOffDraw.from(line: "\u{3000}" + line) != nil)
        #expect(ControlOffDraw.from(line: " " + line + " ") != nil)
        #expect(ControlOffDraw.from(line: "\t" + line + "\r") != nil)
        #expect(ControlOffDraw.from(line: "\u{00A0}" + line + "\u{00A0}") != nil)
        #expect(ControlOffDraw.from(line: "\n" + line) != nil)
        #expect(ControlOffDraw.from(line: line) != nil)
        let planned = ControlOffDraw.from(line: " \t" + line + "\r\n")
        #expect(planned != nil)
        #expect(planned?.boltCaption(at: 0) == "Control")
    }
}
