import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the line trim inside `VoiceOverDraw.from`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("VoiceOver line box")
struct VoiceOverDrawLineBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(VoiceOverDrawLineBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(VoiceOverDrawLineBox.blankScalars.count == 5)
        #expect(VoiceOverDrawLineBox.blankScalars.contains(" "))
        #expect(VoiceOverDrawLineBox.blankScalars.contains("\t"))
        #expect(VoiceOverDrawLineBox.blankScalars.contains("\n"))
        #expect(VoiceOverDrawLineBox.blankScalars.contains("\r"))
        #expect(VoiceOverDrawLineBox.blankScalars.contains("\u{00A0}"))
        #expect(!VoiceOverDrawLineBox.blankScalars.contains("\u{200B}"))
        #expect(!VoiceOverDrawLineBox.blankScalars.contains("\u{000B}"))
        #expect(!VoiceOverDrawLineBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedLine() {
        let line = VoiceOverDraw.line
        #expect(VoiceOverDrawLineBox.trimmedLine("\u{200B}") == "\u{200B}")
        #expect(VoiceOverDrawLineBox.trimmedLine(" \u{200B} ") == "\u{200B}")
        #expect(VoiceOverDrawLineBox.trimmedLine("\t\u{200B}\n") == "\u{200B}")
        #expect(VoiceOverDrawLineBox.trimmedLine("\u{200B}" + line) == "\u{200B}" + line)
        #expect(VoiceOverDrawLineBox.trimmedLine(line + "\u{200B}") == line + "\u{200B}")
        #expect(VoiceOverDrawLineBox.trimmedLine("VoiceOver is using\u{200B} Control and Option. Record another shortcut in ZEUS Settings.") == "VoiceOver is using\u{200B} Control and Option. Record another shortcut in ZEUS Settings.")
        #expect(VoiceOverDrawLineBox.trimmedLine(" \t\n\r\u{00A0}") == "")
        #expect(VoiceOverDrawLineBox.trimmedLine("") == "")
        #expect(VoiceOverDrawLineBox.trimmedLine("\u{000B}" + line) == "\u{000B}" + line)
        #expect(VoiceOverDrawLineBox.trimmedLine("\u{3000}" + line) == "\u{3000}" + line)
        #expect(VoiceOverDrawLineBox.trimmedLine(" \t" + line + "\r\n") == line)
        #expect(VoiceOverDrawLineBox.trimmedLine("\u{00A0}" + line + "\u{00A0}") == line)
        #expect(VoiceOverDrawLineBox.trimmedLine(line) == line)
        #expect(VoiceOverDrawLineBox.trimmedLine("\n") == "")
        #expect(VoiceOverDrawLineBox.trimmedLine("\r") == "")
        #expect(VoiceOverDrawLineBox.trimmedLine("\n\u{200B}\r") == "\u{200B}")
        #expect(VoiceOverDrawLineBox.trimmedLine("\n\u{200B}\n") == "\u{200B}")
        #expect(VoiceOverDrawLineBox.trimmedLine("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(VoiceOverDrawLineBox.trimmedLine("\u{3000}") == "\u{3000}")
        #expect(VoiceOverDrawLineBox.trimmedLine("\u{000B}") == "\u{000B}")
        #expect(VoiceOverDrawLineBox.trimmedLine("a\nb") == "a\nb")
    }

    @Test func aZeroWidthSpaceStaysOffTheVoiceOverLine() {
        let line = VoiceOverDraw.line
        #expect(VoiceOverDraw.from(line: "\u{200B}" + line) == nil)
        #expect(VoiceOverDraw.from(line: line + "\u{200B}") == nil)
        #expect(VoiceOverDraw.from(line: " \u{200B}" + line) == nil)
        #expect(VoiceOverDraw.from(line: "\u{000B}" + line) == nil)
        #expect(VoiceOverDraw.from(line: line + "\u{000B}") == nil)
        #expect(VoiceOverDraw.from(line: "\u{3000}" + line) == nil)
        #expect(VoiceOverDraw.from(line: line + "\u{3000}") == nil)
        #expect(VoiceOverDraw.from(line: "\u{200B}") == nil)
        #expect(VoiceOverDraw.from(line: " " + line + " ") != nil)
        #expect(VoiceOverDraw.from(line: "\t" + line + "\r") != nil)
        #expect(VoiceOverDraw.from(line: "\u{00A0}" + line + "\u{00A0}") != nil)
        #expect(VoiceOverDraw.from(line: "\n" + line) != nil)
        #expect(VoiceOverDraw.from(line: line) != nil)
        let planned = VoiceOverDraw.from(line: " \t" + line + "\r\n")
        #expect(planned != nil)
        #expect(planned?.boltCaption(at: 0) == "VoiceOver")
        #expect(planned?.boltCaption(at: ExplainBeatSchedule.gap) == "Shortcut")
    }
}
