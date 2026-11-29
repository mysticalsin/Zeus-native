import Testing
@testable import ZeusCore

@Suite("Drive typing readout")
struct DriveTypingReadoutTests {
    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(DriveTypingReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(DriveTypingReadout.blankScalars.count == 5)
        #expect(DriveTypingReadout.blankScalars.contains(" "))
        #expect(DriveTypingReadout.blankScalars.contains("\t"))
        #expect(DriveTypingReadout.blankScalars.contains("\n"))
        #expect(DriveTypingReadout.blankScalars.contains("\r"))
        #expect(DriveTypingReadout.blankScalars.contains("\u{00A0}"))
        #expect(!DriveTypingReadout.blankScalars.contains("\u{200B}"))
        #expect(!DriveTypingReadout.blankScalars.contains("\u{000B}"))
        #expect(!DriveTypingReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(DriveTypingReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(DriveTypingReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(DriveTypingReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(DriveTypingReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(DriveTypingReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(DriveTypingReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(DriveTypingReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(DriveTypingReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(DriveTypingReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(DriveTypingReadout.trimmedNote("a\nb") == "a\nb")
        #expect(DriveTypingReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(DriveTypingReadout.trimmedNote("") == "")
        #expect(DriveTypingReadout.trimmedNote(" lid ") == "lid")
        #expect(DriveTypingReadout.trimmedNote("\u{00A0}lid\u{00A0}") == "lid")
    }

    @Test func anUnstartedRunStaysQuietAndTheFieldTextIsNotRead() {
        #expect(DriveTypingReadout.title(started: false, outcome: .typed, note: "Secret Buds") == "")
        #expect(DriveTypingReadout.title(started: false, outcome: .interrupted(piecesTyped: 0), note: "\u{200B}") == "")
        #expect(DriveTypingReadout.title(started: false, outcome: .interrupted(piecesTyped: 2), note: "Secret Buds") == "")
        #expect(DriveTypingFlow.typingReadout(started: false, outcome: .typed, note: "Secret Buds") == "")
        let stopped = DriveTypingReadout.title(started: true, outcome: .interrupted(piecesTyped: 0), note: "")
        #expect(stopped == "Stopped")
        #expect(!stopped.contains("Secret"))
    }

    @Test func aStopBeforeAnyPieceSpeaksStopped() {
        #expect(DriveTypingReadout.title(started: true, outcome: .interrupted(piecesTyped: 0), note: " \t\n\r\u{00A0}") == "Stopped")
        #expect(DriveTypingReadout.title(started: true, outcome: .interrupted(piecesTyped: 0), note: " lid ") == "Stopped lid")
        #expect(DriveTypingReadout.title(started: true, outcome: .interrupted(piecesTyped: 0), note: "\u{200B}") == "Stopped \u{200B}")
        #expect(DriveTypingReadout.title(started: true, outcome: .interrupted(piecesTyped: 0), note: " \u{200B} ") == "Stopped \u{200B}")
        #expect(DriveTypingFlow.typingReadout(started: true, outcome: .interrupted(piecesTyped: 0), note: "\t\u{200B}\n") == "Stopped \u{200B}")
    }

    @Test func aPartialRunSpeaksInterrupted() {
        #expect(DriveTypingReadout.title(started: true, outcome: .interrupted(piecesTyped: 1), note: "") == "Interrupted")
        #expect(DriveTypingReadout.title(started: true, outcome: .interrupted(piecesTyped: 3), note: "lid") == "Interrupted lid")
        #expect(DriveTypingReadout.title(started: true, outcome: .interrupted(piecesTyped: 1), note: "\u{000B}") == "Interrupted \u{000B}")
        #expect(DriveTypingReadout.title(started: true, outcome: .interrupted(piecesTyped: 2), note: "\n\u{200B}\r") == "Interrupted \u{200B}")
        #expect(DriveTypingFlow.typingReadout(started: true, outcome: .interrupted(piecesTyped: 1), note: "\u{000B}lid") == "Interrupted \u{000B}lid")
    }

    @Test func aFinishedRunSpeaksTyped() {
        #expect(DriveTypingReadout.title(started: true, outcome: .typed, note: "") == "Typed")
        #expect(DriveTypingReadout.title(started: true, outcome: .typed, note: " \t\n\r\u{00A0}") == "Typed")
        #expect(DriveTypingReadout.title(started: true, outcome: .typed, note: "\u{3000}") == "Typed \u{3000}")
        #expect(DriveTypingReadout.title(started: true, outcome: .typed, note: "\u{00A0}\u{3000}\u{00A0}") == "Typed \u{3000}")
        #expect(DriveTypingFlow.typingReadout(started: true, outcome: .typed, note: "\u{3000}lid") == "Typed \u{3000}lid")
    }
}
