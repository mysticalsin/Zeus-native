import Testing
@testable import ZeusCore

@Suite("Recording phase readout")
struct RecordingPhaseReadoutTests {
    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(RecordingPhaseReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(RecordingPhaseReadout.blankScalars.count == 5)
        #expect(RecordingPhaseReadout.blankScalars.contains(" "))
        #expect(RecordingPhaseReadout.blankScalars.contains("\t"))
        #expect(RecordingPhaseReadout.blankScalars.contains("\n"))
        #expect(RecordingPhaseReadout.blankScalars.contains("\r"))
        #expect(RecordingPhaseReadout.blankScalars.contains("\u{00A0}"))
        #expect(!RecordingPhaseReadout.blankScalars.contains("\u{200B}"))
        #expect(!RecordingPhaseReadout.blankScalars.contains("\u{000B}"))
        #expect(!RecordingPhaseReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(RecordingPhaseReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(RecordingPhaseReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(RecordingPhaseReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(RecordingPhaseReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(RecordingPhaseReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(RecordingPhaseReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(RecordingPhaseReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(RecordingPhaseReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(RecordingPhaseReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(RecordingPhaseReadout.trimmedNote("a\nb") == "a\nb")
        #expect(RecordingPhaseReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(RecordingPhaseReadout.trimmedNote("") == "")
        #expect(RecordingPhaseReadout.trimmedNote(" lid ") == "lid")
        #expect(RecordingPhaseReadout.trimmedNote("\u{00A0}lid\u{00A0}") == "lid")
    }

    @Test func aDifferentSessionStaysQuietAndTheProjectNameIsNotRead() {
        #expect(RecordingPhaseReadout.title(phase: .completed, sessionKey: "old", currentSessionKey: "new", note: "Secret Project") == "")
        #expect(RecordingPhaseReadout.title(phase: .failed, sessionKey: "old", currentSessionKey: "new", note: "\u{200B}") == "")
        #expect(RecordingPhaseReadout.title(phase: .starting, sessionKey: "", currentSessionKey: "live", note: "Secret Project") == "")
        #expect(RecordingFeedback.phaseReadout(phase: .completed, sessionKey: "old", currentSessionKey: "new", note: "Secret Project") == "")
        let saved = RecordingPhaseReadout.title(phase: .completed, sessionKey: "live", currentSessionKey: "live", note: "")
        #expect(saved == "Saved")
        #expect(!saved.contains("Secret"))
    }

    @Test func aFailedPhaseSpeaksFailed() {
        #expect(RecordingPhaseReadout.title(phase: .failed, sessionKey: "live", currentSessionKey: "live", note: " \t\n\r\u{00A0}") == "Failed")
        #expect(RecordingPhaseReadout.title(phase: .failed, sessionKey: "live", currentSessionKey: "live", note: " lid ") == "Failed lid")
        #expect(RecordingPhaseReadout.title(phase: .failed, sessionKey: "live", currentSessionKey: "live", note: "\u{200B}") == "Failed \u{200B}")
        #expect(RecordingPhaseReadout.title(phase: .failed, sessionKey: "", currentSessionKey: "", note: " \u{200B} ") == "Failed \u{200B}")
        #expect(RecordingFeedback.phaseReadout(phase: .failed, sessionKey: "live", currentSessionKey: "live", note: "\t\u{200B}\n") == "Failed \u{200B}")
    }

    @Test func aCompletedPhaseSpeaksSaved() {
        #expect(RecordingPhaseReadout.title(phase: .completed, sessionKey: "live", currentSessionKey: "live", note: "") == "Saved")
        #expect(RecordingPhaseReadout.title(phase: .completed, sessionKey: "live", currentSessionKey: "live", note: "lid") == "Saved lid")
        #expect(RecordingPhaseReadout.title(phase: .completed, sessionKey: "live", currentSessionKey: "live", note: "\u{000B}") == "Saved \u{000B}")
        #expect(RecordingPhaseReadout.title(phase: .completed, sessionKey: "live", currentSessionKey: "live", note: "\n\u{200B}\r") == "Saved \u{200B}")
        #expect(RecordingFeedback.phaseReadout(phase: .completed, sessionKey: "live", currentSessionKey: "live", note: "\u{000B}lid") == "Saved \u{000B}lid")
    }

    @Test func aPhaseStillInProgressSpeaksWorking() {
        #expect(RecordingPhaseReadout.title(phase: .starting, sessionKey: "live", currentSessionKey: "live", note: "") == "Working")
        #expect(RecordingPhaseReadout.title(phase: .writing, sessionKey: "live", currentSessionKey: "live", note: " \t\n\r\u{00A0}") == "Working")
        #expect(RecordingPhaseReadout.title(phase: .exporting, sessionKey: "live", currentSessionKey: "live", note: "\u{3000}") == "Working \u{3000}")
        #expect(RecordingPhaseReadout.title(phase: .finishing, sessionKey: "live", currentSessionKey: "live", note: "\u{00A0}\u{3000}\u{00A0}") == "Working \u{3000}")
        #expect(RecordingFeedback.phaseReadout(phase: .starting, sessionKey: "live", currentSessionKey: "live", note: "\u{3000}lid") == "Working \u{3000}lid")
        #expect(RecordingFeedback.phaseReadout(phase: .finishing, sessionKey: "live", currentSessionKey: "live") == "Working")
        #expect(RecordingFeedback.phaseReadout(phase: .exporting, sessionKey: "live", currentSessionKey: "live") == "Working")
    }
}
