import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the caption trim inside `TimerDraw.shortLine`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Timer line box")
struct TimerDrawLineBoxTests {
    private func caption(_ length: String) throws -> String {
        var plan = try #require(TimerDraw.plan(seconds: 300))
        plan.length = length
        return plan.boltCaption(at: ExplainBeatSchedule.gap)
    }

    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(TimerDrawLineBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(TimerDrawLineBox.blankScalars.count == 5)
        #expect(TimerDrawLineBox.blankScalars.contains(" "))
        #expect(TimerDrawLineBox.blankScalars.contains("\t"))
        #expect(TimerDrawLineBox.blankScalars.contains("\n"))
        #expect(TimerDrawLineBox.blankScalars.contains("\r"))
        #expect(TimerDrawLineBox.blankScalars.contains("\u{00A0}"))
        #expect(!TimerDrawLineBox.blankScalars.contains("\u{200B}"))
        #expect(!TimerDrawLineBox.blankScalars.contains("\u{000B}"))
        #expect(!TimerDrawLineBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedLine() {
        let length = "5 minutes"
        #expect(TimerDrawLineBox.trimmedLine("\u{200B}") == "\u{200B}")
        #expect(TimerDrawLineBox.trimmedLine(" \u{200B} ") == "\u{200B}")
        #expect(TimerDrawLineBox.trimmedLine("\t\u{200B}\n") == "\u{200B}")
        #expect(TimerDrawLineBox.trimmedLine("\u{200B}" + length) == "\u{200B}" + length)
        #expect(TimerDrawLineBox.trimmedLine(length + "\u{200B}") == length + "\u{200B}")
        #expect(TimerDrawLineBox.trimmedLine("5\u{200B} minutes") == "5\u{200B} minutes")
        #expect(TimerDrawLineBox.trimmedLine(" \t\n\r\u{00A0}") == "")
        #expect(TimerDrawLineBox.trimmedLine("") == "")
        #expect(TimerDrawLineBox.trimmedLine("\u{000B}" + length) == "\u{000B}" + length)
        #expect(TimerDrawLineBox.trimmedLine("\u{3000}" + length) == "\u{3000}" + length)
        #expect(TimerDrawLineBox.trimmedLine(" \t" + length + "\r\n") == length)
        #expect(TimerDrawLineBox.trimmedLine("\u{00A0}" + length + "\u{00A0}") == length)
        #expect(TimerDrawLineBox.trimmedLine(length) == length)
        #expect(TimerDrawLineBox.trimmedLine("\n") == "")
        #expect(TimerDrawLineBox.trimmedLine("\r") == "")
        #expect(TimerDrawLineBox.trimmedLine("\n\u{200B}\r") == "\u{200B}")
        #expect(TimerDrawLineBox.trimmedLine("\n\u{200B}\n") == "\u{200B}")
        #expect(TimerDrawLineBox.trimmedLine("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(TimerDrawLineBox.trimmedLine("\u{3000}") == "\u{3000}")
        #expect(TimerDrawLineBox.trimmedLine("\u{000B}") == "\u{000B}")
        #expect(TimerDrawLineBox.trimmedLine("a\nb") == "a\nb")
    }

    @Test func aZeroWidthSpaceStaysOnTheTimerCaption() throws {
        let length = "5 minutes"
        var leading = try #require(TimerDraw.plan(seconds: 300))
        leading.length = "\u{200B}" + length
        #expect(leading.boltCaption(at: 0) == "Timer")
        #expect(leading.guideBolt(at: 0) == TalkDraw.Point(x: 320, y: 320))
        let lengthBeat = ExplainBeatSchedule.gap
        #expect(leading.boltCaption(at: lengthBeat) == "\u{200B}" + length)
        #expect(try caption(length + "\u{200B}") == length + "\u{200B}")
        #expect(try caption(" \u{200B}" + length) == "\u{200B}" + length)
        #expect(try caption("\u{200B}") == "\u{200B}")
        #expect(try caption(" " + length + " ") == length)
        #expect(try caption("\t" + length + "\r") == length)
        #expect(try caption("\u{00A0}" + length + "\u{00A0}") == length)
        #expect(try caption("\n" + length) == length)
        #expect(try caption(length) == length)
        #expect(try caption("\u{000B}" + length) == length)
        #expect(try caption("\u{3000}" + length) == length)
        #expect(try caption(length + "\u{000B}") == length)
        #expect(try caption(length + "\u{3000}") == length)
        #expect(try caption("\u{00A0}") == "Timer")
        #expect(try caption("\u{000B}") == "Timer")
        #expect(try caption("\u{3000}") == "Timer")
        #expect(leading.boltCaption(at: 0) == "Timer")
        let planned = try #require(TimerDraw.plan(seconds: 300))
        #expect(planned.boltCaption(at: 0) == "Timer")
        #expect(planned.boltCaption(at: lengthBeat) == length)
        #expect(planned.length == length)
        #expect(TimerDraw.cancelled().boltCaption(at: lengthBeat) == "Cancelled")
    }
}
