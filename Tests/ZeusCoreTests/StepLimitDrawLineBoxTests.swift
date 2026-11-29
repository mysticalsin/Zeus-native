import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the line trim inside `StepLimitDraw.from`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Step limit line box")
struct StepLimitDrawLineBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(StepLimitDrawLineBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(StepLimitDrawLineBox.blankScalars.count == 5)
        #expect(StepLimitDrawLineBox.blankScalars.contains(" "))
        #expect(StepLimitDrawLineBox.blankScalars.contains("\t"))
        #expect(StepLimitDrawLineBox.blankScalars.contains("\n"))
        #expect(StepLimitDrawLineBox.blankScalars.contains("\r"))
        #expect(StepLimitDrawLineBox.blankScalars.contains("\u{00A0}"))
        #expect(!StepLimitDrawLineBox.blankScalars.contains("\u{200B}"))
        #expect(!StepLimitDrawLineBox.blankScalars.contains("\u{000B}"))
        #expect(!StepLimitDrawLineBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedLine() {
        #expect(StepLimitDrawLineBox.trimmedLine("\u{200B}") == "\u{200B}")
        #expect(StepLimitDrawLineBox.trimmedLine(" \u{200B} ") == "\u{200B}")
        #expect(StepLimitDrawLineBox.trimmedLine("\t\u{200B}\n") == "\u{200B}")
        #expect(StepLimitDrawLineBox.trimmedLine("\u{200B}I stopped after 8 steps") == "\u{200B}I stopped after 8 steps")
        #expect(StepLimitDrawLineBox.trimmedLine("I stopped after 8 steps\u{200B}") == "I stopped after 8 steps\u{200B}")
        #expect(StepLimitDrawLineBox.trimmedLine("8\u{200B}steps") == "8\u{200B}steps")
        #expect(StepLimitDrawLineBox.trimmedLine(" \t\n\r\u{00A0}") == "")
        #expect(StepLimitDrawLineBox.trimmedLine("") == "")
        #expect(StepLimitDrawLineBox.trimmedLine("\u{000B}I stopped after 8 steps") == "\u{000B}I stopped after 8 steps")
        #expect(StepLimitDrawLineBox.trimmedLine("\u{3000}I stopped after 8 steps") == "\u{3000}I stopped after 8 steps")
        #expect(StepLimitDrawLineBox.trimmedLine(" \tI stopped after 8 steps\r\n") == "I stopped after 8 steps")
        #expect(StepLimitDrawLineBox.trimmedLine("\u{00A0}I stopped after 8 steps\u{00A0}") == "I stopped after 8 steps")
        #expect(StepLimitDrawLineBox.trimmedLine("I stopped after 8 steps") == "I stopped after 8 steps")
        #expect(StepLimitDrawLineBox.trimmedLine("\n") == "")
        #expect(StepLimitDrawLineBox.trimmedLine("\r") == "")
        #expect(StepLimitDrawLineBox.trimmedLine("\n\u{200B}\r") == "\u{200B}")
        #expect(StepLimitDrawLineBox.trimmedLine("\n\u{200B}\n") == "\u{200B}")
        #expect(StepLimitDrawLineBox.trimmedLine("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(StepLimitDrawLineBox.trimmedLine("a\nb") == "a\nb")
    }

    @Test func aZeroWidthSpaceStaysOffTheStepLimitLine() {
        let line = "I stopped after 8 steps without finishing. Tell me how to go on."
        #expect(StepLimitDraw.from(line: "\u{200B}" + line) == nil)
        #expect(StepLimitDraw.from(line: line + "\u{200B}") == nil)
        #expect(StepLimitDraw.from(line: " \u{200B}" + line) == nil)
        #expect(StepLimitDraw.from(line: "\u{000B}" + line) == nil)
        #expect(StepLimitDraw.from(line: "\u{3000}" + line) == nil)
        #expect(StepLimitDraw.from(line: "\u{200B}") == nil)
        #expect(StepLimitDraw.from(line: "\u{000B}") == nil)
        #expect(StepLimitDraw.from(line: "\u{3000}") == nil)
        #expect(StepLimitDraw.from(line: " " + line + " ") != nil)
        #expect(StepLimitDraw.from(line: "\t" + line + "\r") != nil)
        #expect(StepLimitDraw.from(line: "\u{00A0}" + line + "\u{00A0}") != nil)
        #expect(StepLimitDraw.from(line: "\n" + line) != nil)
        #expect(StepLimitDraw.from(line: line) != nil)
        let planned = StepLimitDraw.from(line: " \t" + line + "\r\n")
        #expect(planned != nil)
        #expect(planned?.boltCaption(at: 0) == "Steps")
    }
}
