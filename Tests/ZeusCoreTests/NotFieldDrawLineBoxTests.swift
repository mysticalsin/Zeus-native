import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the line trim inside `NotFieldDraw.from`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Not field line box")
struct NotFieldDrawLineBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(NotFieldDrawLineBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(NotFieldDrawLineBox.blankScalars.count == 5)
        #expect(NotFieldDrawLineBox.blankScalars.contains(" "))
        #expect(NotFieldDrawLineBox.blankScalars.contains("\t"))
        #expect(NotFieldDrawLineBox.blankScalars.contains("\n"))
        #expect(NotFieldDrawLineBox.blankScalars.contains("\r"))
        #expect(NotFieldDrawLineBox.blankScalars.contains("\u{00A0}"))
        #expect(!NotFieldDrawLineBox.blankScalars.contains("\u{200B}"))
        #expect(!NotFieldDrawLineBox.blankScalars.contains("\u{000B}"))
        #expect(!NotFieldDrawLineBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedLine() {
        #expect(NotFieldDrawLineBox.trimmedLine("\u{200B}") == "\u{200B}")
        #expect(NotFieldDrawLineBox.trimmedLine(" \u{200B} ") == "\u{200B}")
        #expect(NotFieldDrawLineBox.trimmedLine("\t\u{200B}\n") == "\u{200B}")
        #expect(NotFieldDrawLineBox.trimmedLine("\u{200B}Field") == "\u{200B}Field")
        #expect(NotFieldDrawLineBox.trimmedLine("Field\u{200B}") == "Field\u{200B}")
        #expect(NotFieldDrawLineBox.trimmedLine("H\u{200B}i") == "H\u{200B}i")
        #expect(NotFieldDrawLineBox.trimmedLine(" \t\n\r\u{00A0}") == "")
        #expect(NotFieldDrawLineBox.trimmedLine("") == "")
        #expect(NotFieldDrawLineBox.trimmedLine("\u{000B}Field") == "\u{000B}Field")
        #expect(NotFieldDrawLineBox.trimmedLine("\u{3000}Field") == "\u{3000}Field")
        #expect(NotFieldDrawLineBox.trimmedLine(" \tField\r\n") == "Field")
        #expect(NotFieldDrawLineBox.trimmedLine("\u{00A0}Field\u{00A0}") == "Field")
        #expect(NotFieldDrawLineBox.trimmedLine("Field") == "Field")
        #expect(NotFieldDrawLineBox.trimmedLine("\n") == "")
        #expect(NotFieldDrawLineBox.trimmedLine("\r") == "")
        #expect(NotFieldDrawLineBox.trimmedLine("\n\u{200B}\r") == "\u{200B}")
        #expect(NotFieldDrawLineBox.trimmedLine("\n\u{200B}\n") == "\u{200B}")
        #expect(NotFieldDrawLineBox.trimmedLine("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(NotFieldDrawLineBox.trimmedLine("a\nb") == "a\nb")
    }

    @Test func aZeroWidthSpaceStaysOffTheNotFieldLine() {
        let line = NotFieldDraw.lead + "3" + NotFieldDraw.tail
        #expect(NotFieldDraw.from(line: "\u{200B}" + line) == nil)
        #expect(NotFieldDraw.from(line: line + "\u{200B}") == nil)
        #expect(NotFieldDraw.from(line: " \u{200B}" + line) == nil)
        #expect(NotFieldDraw.from(line: "\u{000B}" + line) == nil)
        #expect(NotFieldDraw.from(line: "\u{3000}" + line) == nil)
        #expect(NotFieldDraw.from(line: "\u{200B}") == nil)
        #expect(NotFieldDraw.from(line: " " + line + " ") != nil)
        #expect(NotFieldDraw.from(line: "\t" + line + "\r") != nil)
        #expect(NotFieldDraw.from(line: "\u{00A0}" + line + "\u{00A0}") != nil)
        #expect(NotFieldDraw.from(line: "\n" + line) != nil)
        #expect(NotFieldDraw.from(line: line) != nil)
        let planned = NotFieldDraw.from(line: " \t" + line + "\r\n")
        #expect(planned != nil)
        #expect(planned?.boltCaption(at: 0) == "Field")
    }
}
