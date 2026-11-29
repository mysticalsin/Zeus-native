import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the line trim inside `VolumeBlockDraw.from`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Volume block line box")
struct VolumeBlockDrawLineBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(VolumeBlockDrawLineBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(VolumeBlockDrawLineBox.blankScalars.count == 5)
        #expect(VolumeBlockDrawLineBox.blankScalars.contains(" "))
        #expect(VolumeBlockDrawLineBox.blankScalars.contains("\t"))
        #expect(VolumeBlockDrawLineBox.blankScalars.contains("\n"))
        #expect(VolumeBlockDrawLineBox.blankScalars.contains("\r"))
        #expect(VolumeBlockDrawLineBox.blankScalars.contains("\u{00A0}"))
        #expect(!VolumeBlockDrawLineBox.blankScalars.contains("\u{200B}"))
        #expect(!VolumeBlockDrawLineBox.blankScalars.contains("\u{000B}"))
        #expect(!VolumeBlockDrawLineBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedLine() {
        let line = VolumeBlockDraw.line
        #expect(VolumeBlockDrawLineBox.trimmedLine("\u{200B}") == "\u{200B}")
        #expect(VolumeBlockDrawLineBox.trimmedLine(" \u{200B} ") == "\u{200B}")
        #expect(VolumeBlockDrawLineBox.trimmedLine("\t\u{200B}\n") == "\u{200B}")
        #expect(VolumeBlockDrawLineBox.trimmedLine("\u{200B}" + line) == "\u{200B}" + line)
        #expect(VolumeBlockDrawLineBox.trimmedLine(line + "\u{200B}") == line + "\u{200B}")
        #expect(VolumeBlockDrawLineBox.trimmedLine("This output doesn't let me\u{200B}change its volume.") == "This output doesn't let me\u{200B}change its volume.")
        #expect(VolumeBlockDrawLineBox.trimmedLine(" \t\n\r\u{00A0}") == "")
        #expect(VolumeBlockDrawLineBox.trimmedLine("") == "")
        #expect(VolumeBlockDrawLineBox.trimmedLine("\u{000B}" + line) == "\u{000B}" + line)
        #expect(VolumeBlockDrawLineBox.trimmedLine("\u{3000}" + line) == "\u{3000}" + line)
        #expect(VolumeBlockDrawLineBox.trimmedLine(" \t" + line + "\r\n") == line)
        #expect(VolumeBlockDrawLineBox.trimmedLine("\u{00A0}" + line + "\u{00A0}") == line)
        #expect(VolumeBlockDrawLineBox.trimmedLine(line) == line)
        #expect(VolumeBlockDrawLineBox.trimmedLine("\n") == "")
        #expect(VolumeBlockDrawLineBox.trimmedLine("\r") == "")
        #expect(VolumeBlockDrawLineBox.trimmedLine("\n\u{200B}\r") == "\u{200B}")
        #expect(VolumeBlockDrawLineBox.trimmedLine("\n\u{200B}\n") == "\u{200B}")
        #expect(VolumeBlockDrawLineBox.trimmedLine("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(VolumeBlockDrawLineBox.trimmedLine("\u{3000}") == "\u{3000}")
        #expect(VolumeBlockDrawLineBox.trimmedLine("\u{000B}") == "\u{000B}")
        #expect(VolumeBlockDrawLineBox.trimmedLine("a\nb") == "a\nb")
    }

    @Test func aZeroWidthSpaceStaysOffTheVolumeBlockLine() {
        let line = VolumeBlockDraw.line
        #expect(VolumeBlockDraw.from(line: "\u{200B}" + line) == nil)
        #expect(VolumeBlockDraw.from(line: line + "\u{200B}") == nil)
        #expect(VolumeBlockDraw.from(line: " \u{200B}" + line) == nil)
        #expect(VolumeBlockDraw.from(line: "\u{000B}" + line) == nil)
        #expect(VolumeBlockDraw.from(line: line + "\u{000B}") == nil)
        #expect(VolumeBlockDraw.from(line: "\u{3000}" + line) == nil)
        #expect(VolumeBlockDraw.from(line: line + "\u{3000}") == nil)
        #expect(VolumeBlockDraw.from(line: "\u{200B}") == nil)
        #expect(VolumeBlockDraw.from(line: " " + line + " ") != nil)
        #expect(VolumeBlockDraw.from(line: "\t" + line + "\r") != nil)
        #expect(VolumeBlockDraw.from(line: "\u{00A0}" + line + "\u{00A0}") != nil)
        #expect(VolumeBlockDraw.from(line: "\n" + line) != nil)
        #expect(VolumeBlockDraw.from(line: line) != nil)
        let planned = VolumeBlockDraw.from(line: " \t" + line + "\r\n")
        #expect(planned != nil)
        #expect(planned?.boltCaption(at: 0) == "Volume")
        #expect(planned?.boltCaption(at: ExplainBeatSchedule.gap) == "Can't change")
    }
}
