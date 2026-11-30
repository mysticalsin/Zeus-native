import Testing
@testable import ZeusCore

@Suite("Explanation clock readout")
struct ExplanationClockReadoutTests {
    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(ExplanationClockReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(ExplanationClockReadout.blankScalars.count == 5)
        #expect(ExplanationClockReadout.blankScalars.contains(" "))
        #expect(ExplanationClockReadout.blankScalars.contains("\t"))
        #expect(ExplanationClockReadout.blankScalars.contains("\n"))
        #expect(ExplanationClockReadout.blankScalars.contains("\r"))
        #expect(ExplanationClockReadout.blankScalars.contains("\u{00A0}"))
        #expect(!ExplanationClockReadout.blankScalars.contains("\u{200B}"))
        #expect(!ExplanationClockReadout.blankScalars.contains("\u{000B}"))
        #expect(!ExplanationClockReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(ExplanationClockReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(ExplanationClockReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(ExplanationClockReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(ExplanationClockReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(ExplanationClockReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(ExplanationClockReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(ExplanationClockReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(ExplanationClockReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(ExplanationClockReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(ExplanationClockReadout.trimmedNote("a\nb") == "a\nb")
        #expect(ExplanationClockReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(ExplanationClockReadout.trimmedNote("") == "")
        #expect(ExplanationClockReadout.trimmedNote(" lid ") == "lid")
        #expect(ExplanationClockReadout.trimmedNote("\u{00A0}lid\u{00A0}") == "lid")
    }

    @Test func anUnarmedClockStaysQuietAndTheProviderTextIsNotRead() {
        let leaked = "correct horse"
        #expect(ExplanationClockReadout.title(armed: false, state: .playing, note: leaked) == "")
        #expect(ExplanationClockReadout.title(armed: false, state: .failed(leaked), note: leaked) == "")
        #expect(ExplanationClockReadout.title(armed: false, state: .cancelled, note: "\u{200B}") == "")
        let quiet = ExplanationPlayback.clockReadout(armed: false, state: .failed(leaked), note: leaked)
        #expect(quiet == "")
        #expect(!quiet.contains(leaked))
    }

    @Test func aFailureSaysFailedAndDropsTheNote() {
        let leaked = "correct horse"
        #expect(ExplanationClockReadout.title(armed: true, state: .failed(leaked), note: leaked) == "Failed")
        #expect(ExplanationClockReadout.title(armed: true, state: .failed(""), note: " \t\n\r\u{00A0}") == "Failed")
        #expect(ExplanationClockReadout.title(armed: true, state: .failed("\u{200B}"), note: "\u{200B}") == "Failed")
        let line = ExplanationPlayback.clockReadout(armed: true, state: .failed(leaked), note: leaked)
        #expect(line == "Failed")
        #expect(!line.contains(leaked))
        #expect(!line.contains("\u{200B}"))
    }

    @Test func armedStatesKeepTheThreeScalars() {
        #expect(ExplanationClockReadout.title(armed: true, state: .playing, note: "") == "Playing")
        #expect(ExplanationClockReadout.title(armed: true, state: .buffering, note: " lid ") == "Playing lid")
        #expect(ExplanationClockReadout.title(armed: true, state: .awaitingStart, note: "\u{200B}") == "Playing \u{200B}")
        #expect(ExplanationClockReadout.title(armed: true, state: .paused, note: " \u{200B} ") == "Paused \u{200B}")
        #expect(ExplanationClockReadout.title(armed: true, state: .cancelled, note: "\u{000B}") == "Cancelled \u{000B}")
        #expect(ExplanationClockReadout.title(armed: true, state: .completed, note: "\u{3000}") == "Finished \u{3000}")
        #expect(ExplanationClockReadout.title(armed: true, state: .awaitingCaptionAdvance, note: "\n\u{200B}\r") == "Captions \u{200B}")
        #expect(ExplanationClockReadout.title(armed: true, state: .playing, note: "\u{00A0}\u{3000}\u{00A0}") == "Playing \u{3000}")
        #expect(ExplanationPlayback.clockReadout(armed: true, state: .paused, note: "\t\u{200B}\n") == "Paused \u{200B}")
        #expect(ExplanationPlayback.clockReadout(armed: true, state: .completed, note: "\u{000B}beat") == "Finished \u{000B}beat")
    }
}
