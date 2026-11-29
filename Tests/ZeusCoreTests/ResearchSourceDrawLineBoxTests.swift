import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the caption trim inside `ResearchSourceDraw.shortLine`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Research source line box")
struct ResearchSourceDrawLineBoxTests {
    private func caption(_ host: String) throws -> String {
        var plan = try #require(ResearchSourceDraw.plan(sources: ["https://example.com/a"]))
        plan.hosts = [host]
        return plan.boltCaption(at: ExplainBeatSchedule.gap * 2)
    }

    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(ResearchSourceDrawLineBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(ResearchSourceDrawLineBox.blankScalars.count == 5)
        #expect(ResearchSourceDrawLineBox.blankScalars.contains(" "))
        #expect(ResearchSourceDrawLineBox.blankScalars.contains("\t"))
        #expect(ResearchSourceDrawLineBox.blankScalars.contains("\n"))
        #expect(ResearchSourceDrawLineBox.blankScalars.contains("\r"))
        #expect(ResearchSourceDrawLineBox.blankScalars.contains("\u{00A0}"))
        #expect(!ResearchSourceDrawLineBox.blankScalars.contains("\u{200B}"))
        #expect(!ResearchSourceDrawLineBox.blankScalars.contains("\u{000B}"))
        #expect(!ResearchSourceDrawLineBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedLine() {
        #expect(ResearchSourceDrawLineBox.trimmedLine("\u{200B}") == "\u{200B}")
        #expect(ResearchSourceDrawLineBox.trimmedLine(" \u{200B} ") == "\u{200B}")
        #expect(ResearchSourceDrawLineBox.trimmedLine("\t\u{200B}\n") == "\u{200B}")
        #expect(ResearchSourceDrawLineBox.trimmedLine("\u{200B}example.com") == "\u{200B}example.com")
        #expect(ResearchSourceDrawLineBox.trimmedLine("example.com\u{200B}") == "example.com\u{200B}")
        #expect(ResearchSourceDrawLineBox.trimmedLine("ex\u{200B}ample.com") == "ex\u{200B}ample.com")
        #expect(ResearchSourceDrawLineBox.trimmedLine(" \t\n\r\u{00A0}") == "")
        #expect(ResearchSourceDrawLineBox.trimmedLine("") == "")
        #expect(ResearchSourceDrawLineBox.trimmedLine("\u{000B}example.com") == "\u{000B}example.com")
        #expect(ResearchSourceDrawLineBox.trimmedLine("\u{3000}example.com") == "\u{3000}example.com")
        #expect(ResearchSourceDrawLineBox.trimmedLine(" \texample.com\r\n") == "example.com")
        #expect(ResearchSourceDrawLineBox.trimmedLine("\u{00A0}example.com\u{00A0}") == "example.com")
        #expect(ResearchSourceDrawLineBox.trimmedLine("example.com") == "example.com")
        #expect(ResearchSourceDrawLineBox.trimmedLine("\n") == "")
        #expect(ResearchSourceDrawLineBox.trimmedLine("\r") == "")
        #expect(ResearchSourceDrawLineBox.trimmedLine("\n\u{200B}\r") == "\u{200B}")
        #expect(ResearchSourceDrawLineBox.trimmedLine("\n\u{200B}\n") == "\u{200B}")
        #expect(ResearchSourceDrawLineBox.trimmedLine("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(ResearchSourceDrawLineBox.trimmedLine("\u{3000}") == "\u{3000}")
        #expect(ResearchSourceDrawLineBox.trimmedLine("\u{000B}") == "\u{000B}")
        #expect(ResearchSourceDrawLineBox.trimmedLine("a\nb") == "a\nb")
    }

    @Test func aZeroWidthSpaceStaysOnTheSourceCaption() throws {
        let host = "example.com"
        var leading = try #require(ResearchSourceDraw.plan(sources: ["https://example.com/a"]))
        leading.hosts = ["\u{200B}" + host]
        #expect(leading.boltCaption(at: 0) == "Sources")
        #expect(leading.guideBolt(at: 0) == TalkDraw.Point(x: 320, y: 320))
        let hostBeat = ExplainBeatSchedule.gap * 2
        #expect(leading.boltCaption(at: hostBeat) == "\u{200B}" + host)
        let trailing = try caption(host + "\u{200B}")
        #expect(trailing == host + "\u{200B}")
        let spaced = try caption(" \u{200B}" + host)
        #expect(spaced == "\u{200B}" + host)
        let onlyMark = try caption("\u{200B}")
        #expect(onlyMark == "\u{200B}")
        #expect(try caption(" " + host + " ") == host)
        #expect(try caption("\t" + host + "\r") == host)
        #expect(try caption("\u{00A0}" + host + "\u{00A0}") == host)
        #expect(try caption("\n" + host) == host)
        #expect(try caption(host) == host)
        #expect(try caption("\u{000B}" + host) == host)
        #expect(try caption("\u{3000}" + host) == host)
        #expect(try caption(host + "\u{000B}") == host)
        #expect(try caption(host + "\u{3000}") == host)
        #expect(try caption("\u{00A0}") == "Sources")
        #expect(leading.boltCaption(at: 0) == "Sources")
        let planned = try #require(ResearchSourceDraw.plan(sources: ["https://example.com/a"]))
        #expect(planned.boltCaption(at: 0) == "Sources")
        #expect(planned.boltCaption(at: hostBeat) == host)
        #expect(planned.hosts == [host])
    }
}
