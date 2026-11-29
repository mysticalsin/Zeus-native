import Testing
@testable import ZeusCore

struct BeamerMissDrawTests {
    @Test func aBeamerZeusCouldNotUseShowsWhy() throws {
        let stopped = try #require(BeamerMissDraw.from(line: "Beamer isn't running. Say start Beamer first."))
        let gone = try #require(BeamerMissDraw.from(line: "Beamer isn't installed. Settings › Beamer can install it."))
        let home = try #require(BeamerMissDraw.from(line: "Beamer has nothing to bring back."))
        let quiet = try #require(BeamerMissDraw.from(line: "Beamer didn't answer."))
        func cards(_ plan: BeamerMissDraw) -> [String] {
            plan.draw.marks.compactMap { mark in
                if case .card(_, let text) = mark.shape { return text }
                return nil
            }
        }
        #expect(cards(stopped) == ["Beamer", "Not running"])
        #expect(stopped.boltCaption(at: 0) == "Beamer")
        #expect(stopped.boltCaption(at: 100) == "Not running")
        #expect(stopped.guideBolt(at: 0) == TalkDraw.Point(x: 320, y: 320))
        #expect(stopped.guideBolt(at: ExplainBeatSchedule.gap) == TalkDraw.Point(x: 920, y: 180))
        #expect(cards(gone) == ["Beamer", "Missing"])
        #expect(cards(home) == ["Beamer", "Nothing"])
        #expect(cards(quiet) == ["Beamer", "No reply"])
    }

    @Test func aBeamerCommandThatRanIsNotThisMiss() {
        #expect(BeamerMissDraw.from(line: "") == nil)
        #expect(BeamerMissDraw.from(line: "Pausing Beamer.") == nil)
        #expect(BeamerMissDraw.from(line: "Beamer didn't open.") == nil)
        #expect(BeamerMissDraw.from(line: "Beamer doesn't pair iPads. Use Universal Control for the iPad.") == nil)
        #expect(BeamerMissDraw.from(line: "the AI kept giving steps I couldn't use.") == nil)
    }
}

/// A zero-width space stays on the line trim inside `BeamerMissDraw.from`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Beamer miss line box")
struct BeamerMissDrawLineBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(BeamerMissDrawLineBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(BeamerMissDrawLineBox.blankScalars.count == 5)
        #expect(BeamerMissDrawLineBox.blankScalars.contains(" "))
        #expect(BeamerMissDrawLineBox.blankScalars.contains("\t"))
        #expect(BeamerMissDrawLineBox.blankScalars.contains("\n"))
        #expect(BeamerMissDrawLineBox.blankScalars.contains("\r"))
        #expect(BeamerMissDrawLineBox.blankScalars.contains("\u{00A0}"))
        #expect(!BeamerMissDrawLineBox.blankScalars.contains("\u{200B}"))
        #expect(!BeamerMissDrawLineBox.blankScalars.contains("\u{000B}"))
        #expect(!BeamerMissDrawLineBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedLine() {
        let line = BeamerMissDraw.notRunning
        #expect(BeamerMissDrawLineBox.trimmedLine("\u{200B}") == "\u{200B}")
        #expect(BeamerMissDrawLineBox.trimmedLine(" \u{200B} ") == "\u{200B}")
        #expect(BeamerMissDrawLineBox.trimmedLine("\t\u{200B}\n") == "\u{200B}")
        #expect(BeamerMissDrawLineBox.trimmedLine("\u{200B}" + line) == "\u{200B}" + line)
        #expect(BeamerMissDrawLineBox.trimmedLine(line + "\u{200B}") == line + "\u{200B}")
        #expect(BeamerMissDrawLineBox.trimmedLine("Be\u{200B}amer") == "Be\u{200B}amer")
        #expect(BeamerMissDrawLineBox.trimmedLine(" \t\n\r\u{00A0}") == "")
        #expect(BeamerMissDrawLineBox.trimmedLine("") == "")
        #expect(BeamerMissDrawLineBox.trimmedLine("\u{000B}" + line) == "\u{000B}" + line)
        #expect(BeamerMissDrawLineBox.trimmedLine("\u{3000}" + line) == "\u{3000}" + line)
        #expect(BeamerMissDrawLineBox.trimmedLine(" \t" + line + "\r\n") == line)
        #expect(BeamerMissDrawLineBox.trimmedLine("\u{00A0}" + line + "\u{00A0}") == line)
        #expect(BeamerMissDrawLineBox.trimmedLine(line) == line)
        #expect(BeamerMissDrawLineBox.trimmedLine("\n") == "")
        #expect(BeamerMissDrawLineBox.trimmedLine("\r") == "")
        #expect(BeamerMissDrawLineBox.trimmedLine("\n\u{200B}\r") == "\u{200B}")
        #expect(BeamerMissDrawLineBox.trimmedLine("\n\u{200B}\n") == "\u{200B}")
        #expect(BeamerMissDrawLineBox.trimmedLine("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(BeamerMissDrawLineBox.trimmedLine("\u{3000}") == "\u{3000}")
        #expect(BeamerMissDrawLineBox.trimmedLine("\u{000B}") == "\u{000B}")
        #expect(BeamerMissDrawLineBox.trimmedLine("a\nb") == "a\nb")
    }

    @Test func aZeroWidthSpaceStaysOffTheBeamerMissLine() {
        let line = BeamerMissDraw.notRunning
        #expect(BeamerMissDraw.from(line: "\u{200B}" + line) == nil)
        #expect(BeamerMissDraw.from(line: line + "\u{200B}") == nil)
        #expect(BeamerMissDraw.from(line: " \u{200B}" + line) == nil)
        #expect(BeamerMissDraw.from(line: "\u{000B}" + line) == nil)
        #expect(BeamerMissDraw.from(line: line + "\u{000B}") == nil)
        #expect(BeamerMissDraw.from(line: "\u{3000}" + line) == nil)
        #expect(BeamerMissDraw.from(line: line + "\u{3000}") == nil)
        #expect(BeamerMissDraw.from(line: "\u{200B}") == nil)
        #expect(BeamerMissDraw.from(line: " " + line + " ") != nil)
        #expect(BeamerMissDraw.from(line: "\t" + line + "\r") != nil)
        #expect(BeamerMissDraw.from(line: "\u{00A0}" + line + "\u{00A0}") != nil)
        #expect(BeamerMissDraw.from(line: "\n" + line) != nil)
        #expect(BeamerMissDraw.from(line: line) != nil)
        let missed = BeamerMissDraw.from(line: " \t" + line + "\r\n")
        #expect(missed != nil)
        #expect(missed?.boltCaption(at: 0) == "Beamer")
        #expect(missed?.boltCaption(at: ExplainBeatSchedule.gap) == "Not running")
    }
}
