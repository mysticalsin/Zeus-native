import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the fixture trim in `MeetingCopilotEngine.transcribeFixture`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Meeting fixture box")
struct MeetingFixtureBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(MeetingFixtureBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(MeetingFixtureBox.blankScalars.count == 5)
        #expect(MeetingFixtureBox.blankScalars.contains(" "))
        #expect(MeetingFixtureBox.blankScalars.contains("\t"))
        #expect(MeetingFixtureBox.blankScalars.contains("\n"))
        #expect(MeetingFixtureBox.blankScalars.contains("\r"))
        #expect(MeetingFixtureBox.blankScalars.contains("\u{00A0}"))
        #expect(!MeetingFixtureBox.blankScalars.contains("\u{200B}"))
        #expect(!MeetingFixtureBox.blankScalars.contains("\u{000B}"))
        #expect(!MeetingFixtureBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedFixture() {
        #expect(MeetingFixtureBox.trimmedFixture("\u{200B}") == "\u{200B}")
        #expect(MeetingFixtureBox.trimmedFixture(" \u{200B} ") == "\u{200B}")
        #expect(MeetingFixtureBox.trimmedFixture("\t\u{200B}\n") == "\u{200B}")
        #expect(MeetingFixtureBox.trimmedFixture("\u{200B}[") == "\u{200B}[")
        #expect(MeetingFixtureBox.trimmedFixture("[\u{200B}") == "[\u{200B}")
        #expect(MeetingFixtureBox.trimmedFixture("[\u{200B}]") == "[\u{200B}]")
        #expect(MeetingFixtureBox.trimmedFixture(" \t\n\r\u{00A0}") == "")
        #expect(MeetingFixtureBox.trimmedFixture("") == "")
        #expect(MeetingFixtureBox.trimmedFixture("\u{000B}[") == "\u{000B}[")
        #expect(MeetingFixtureBox.trimmedFixture("\u{3000}[") == "\u{3000}[")
        #expect(MeetingFixtureBox.trimmedFixture(" \t[\r\n") == "[")
        #expect(MeetingFixtureBox.trimmedFixture("\u{00A0}[\u{00A0}") == "[")
        #expect(MeetingFixtureBox.trimmedFixture("[]") == "[]")
        #expect(MeetingFixtureBox.trimmedFixture(" \t[]\r\n") == "[]")
        #expect(MeetingFixtureBox.trimmedFixture("\n") == "")
        #expect(MeetingFixtureBox.trimmedFixture("\r") == "")
        #expect(MeetingFixtureBox.trimmedFixture("\n\u{200B}\r") == "\u{200B}")
        #expect(MeetingFixtureBox.trimmedFixture("\n\u{200B}[\r") == "\u{200B}[")
        #expect(MeetingFixtureBox.trimmedFixture("\u{3000}") == "\u{3000}")
        #expect(MeetingFixtureBox.trimmedFixture("\u{000B}") == "\u{000B}")
        #expect(MeetingFixtureBox.trimmedFixture("\u{200B}hello") == "\u{200B}hello")
        #expect(MeetingFixtureBox.trimmedFixture("hello\u{200B}") == "hello\u{200B}")
    }

    @Test func aFixtureKeepsJsonAfterOrdinaryBlanksAndKeepsAZeroWidthSpace() throws {
        let decoded = try transcribe(" \t[{\"start\":0,\"speaker\":\"Them\",\"text\":\"The budget is 12\"}]\r\n")
        #expect(decoded.lines.count == 1)
        #expect(decoded.lines[0].start == 0)
        #expect(decoded.lines[0].speaker == "Them")
        #expect(decoded.lines[0].text == "The budget is 12")

        let spaced = try transcribe(" \t[]\r\n")
        #expect(spaced.lines.isEmpty)

        let wrapped = try transcribe("\u{00A0}[]")
        #expect(wrapped.lines.count == 1)
        #expect(wrapped.lines[0].text == "\u{00A0}[]")
        #expect(wrapped.lines[0].speaker == "Them")
        #expect(wrapped.lines[0].start == 0)

        let zeroWidth = try transcribe("\u{200B}[]")
        #expect(zeroWidth.lines.count == 1)
        #expect(zeroWidth.lines[0].text == "\u{200B}[]")
        #expect(zeroWidth.lines[0].speaker == "Them")
        #expect(zeroWidth.lines[0].start == 0)

        let ideographic = try transcribe("\u{3000}[]")
        #expect(ideographic.lines.count == 1)
        #expect(ideographic.lines[0].text == "\u{3000}[]")

        let vertical = try transcribe("\u{000B}[]")
        #expect(vertical.lines.count == 1)
        #expect(vertical.lines[0].text == "\u{000B}[]")

        let between = try transcribe("\n\u{200B}[]\r")
        #expect(between.lines.count == 1)
        #expect(between.lines[0].text == "\u{200B}[]\r")

        let spoken = try transcribe("\u{200B}hello\nThe budget moved")
        #expect(spoken.lines.count == 2)
        #expect(spoken.lines[0].text == "\u{200B}hello")
        #expect(spoken.lines[0].speaker == "Them")
        #expect(spoken.lines[0].start == 0)
        #expect(spoken.lines[1].text == "The budget moved")
        #expect(spoken.lines[1].speaker == "You")
        #expect(spoken.lines[1].start == 5)

        let blanks = try transcribe(" \t\n\r\u{00A0}")
        #expect(blanks.lines.count == 2)
        #expect(blanks.lines[0].text == " \t")
        #expect(blanks.lines[1].text == "\r\u{00A0}")

        let inner = try transcribe("[{\"start\":1,\"speaker\":\"You\",\"text\":\"a\u{200B}b\"}]")
        #expect(inner.lines.count == 1)
        #expect(inner.lines[0].speaker == "You")
        #expect(inner.lines[0].text == "a\u{200B}b")
        #expect(inner.lines[0].start == 1)
    }

    private func transcribe(_ raw: String) throws -> MeetingTranscript {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("zeus-meeting-fixture-\(UUID().uuidString).txt")
        try raw.write(to: url, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: url) }
        return try MeetingCopilotEngine.transcribeFixture(at: url)
    }
}
