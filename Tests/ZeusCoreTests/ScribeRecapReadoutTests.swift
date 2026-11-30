import Testing
@testable import ZeusCore

@Suite("Scribe recap readout")
struct ScribeRecapReadoutTests {
    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(ScribeRecapReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(ScribeRecapReadout.blankScalars.count == 5)
        #expect(ScribeRecapReadout.blankScalars.contains(" "))
        #expect(ScribeRecapReadout.blankScalars.contains("\t"))
        #expect(ScribeRecapReadout.blankScalars.contains("\n"))
        #expect(ScribeRecapReadout.blankScalars.contains("\r"))
        #expect(ScribeRecapReadout.blankScalars.contains("\u{00A0}"))
        #expect(!ScribeRecapReadout.blankScalars.contains("\u{200B}"))
        #expect(!ScribeRecapReadout.blankScalars.contains("\u{000B}"))
        #expect(!ScribeRecapReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(ScribeRecapReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(ScribeRecapReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(ScribeRecapReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(ScribeRecapReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(ScribeRecapReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(ScribeRecapReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(ScribeRecapReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(ScribeRecapReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(ScribeRecapReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(ScribeRecapReadout.trimmedNote("a\nb") == "a\nb")
        #expect(ScribeRecapReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(ScribeRecapReadout.trimmedNote("") == "")
        #expect(ScribeRecapReadout.trimmedNote(" lid ") == "lid")
        #expect(ScribeRecapReadout.trimmedNote("\u{00A0}lid\u{00A0}") == "lid")
    }

    @Test func aHiddenRecapStaysQuietAndTheSessionIsNotRead() {
        let id = ScribeSessionID()
        let secret = id.rawValue.uuidString
        #expect(ScribeRecapReadout.title(decision: .unavailable, note: secret) == "")
        #expect(ScribeRecapReadout.title(decision: .unavailable, note: "\u{200B}") == "")
        #expect(ScribeRecapNavigation.readout(phase: .idle, recapExists: false, isCancelled: false, note: secret) == "")
        #expect(ScribeRecapNavigation.readout(phase: .complete(id), recapExists: true, isCancelled: true, note: secret) == "")
        let quiet = ScribeRecapNavigation.readout(phase: .recording(id, since: 1), recapExists: false, isCancelled: false, note: secret)
        #expect(quiet == "")
        #expect(!quiet.contains(secret))
    }

    @Test func aLiveCaptureSaysBusyAndANoteKeepsTheThreeScalars() {
        let id = ScribeSessionID()
        #expect(ScribeRecapReadout.title(decision: .busy, note: " \t\n\r\u{00A0}") == "Busy")
        #expect(ScribeRecapReadout.title(decision: .busy, note: " lid ") == "Busy lid")
        #expect(ScribeRecapReadout.title(decision: .busy, note: "\u{200B}") == "Busy \u{200B}")
        #expect(ScribeRecapReadout.title(decision: .busy, note: " \u{200B} ") == "Busy \u{200B}")
        #expect(ScribeRecapNavigation.readout(phase: .recording(id, since: 1), recapExists: true, isCancelled: false, note: "\t\u{200B}\n") == "Busy \u{200B}")
        #expect(ScribeRecapNavigation.readout(phase: .starting(id), recapExists: true, isCancelled: false, note: "") == "Busy")
        let spoken = ScribeRecapNavigation.readout(phase: .processing(id), recapExists: true, isCancelled: false, note: "\u{000B}")
        #expect(spoken == "Busy \u{000B}")
        #expect(!spoken.contains(id.rawValue.uuidString))
    }

    @Test func idleNotesSayOpen() {
        #expect(ScribeRecapReadout.title(decision: .open, note: "") == "Open")
        #expect(ScribeRecapReadout.title(decision: .open, note: "lid") == "Open lid")
        #expect(ScribeRecapReadout.title(decision: .open, note: "\u{000B}") == "Open \u{000B}")
        #expect(ScribeRecapReadout.title(decision: .open, note: "\n\u{200B}\r") == "Open \u{200B}")
        #expect(ScribeRecapNavigation.readout(phase: .idle, recapExists: true, isCancelled: false, note: "\u{000B}lid") == "Open \u{000B}lid")
    }

    @Test func aFinishedSessionSaysCloseNotes() {
        let id = ScribeSessionID()
        #expect(ScribeRecapReadout.title(decision: .closeNotesAndOpen, note: "") == "Close notes")
        #expect(ScribeRecapReadout.title(decision: .closeNotesAndOpen, note: " \t\n\r\u{00A0}") == "Close notes")
        #expect(ScribeRecapReadout.title(decision: .closeNotesAndOpen, note: "\u{3000}") == "Close notes \u{3000}")
        #expect(ScribeRecapReadout.title(decision: .closeNotesAndOpen, note: "\u{00A0}\u{3000}\u{00A0}") == "Close notes \u{3000}")
        #expect(ScribeRecapNavigation.readout(phase: .complete(id), recapExists: true, isCancelled: false, note: "\u{3000}lid") == "Close notes \u{3000}lid")
        #expect(ScribeRecapNavigation.readout(phase: .failed(id, reason: "Fixture"), recapExists: true, isCancelled: false, note: "") == "Close notes")
    }
}
