import Testing
@testable import ZeusCore

@Suite("Recording pulse readout")
struct RecordingPulseReadoutTests {
    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(RecordingPulseReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(RecordingPulseReadout.blankScalars.count == 5)
        #expect(RecordingPulseReadout.blankScalars.contains(" "))
        #expect(RecordingPulseReadout.blankScalars.contains("\t"))
        #expect(RecordingPulseReadout.blankScalars.contains("\n"))
        #expect(RecordingPulseReadout.blankScalars.contains("\r"))
        #expect(RecordingPulseReadout.blankScalars.contains("\u{00A0}"))
        #expect(!RecordingPulseReadout.blankScalars.contains("\u{200B}"))
        #expect(!RecordingPulseReadout.blankScalars.contains("\u{000B}"))
        #expect(!RecordingPulseReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(RecordingPulseReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(RecordingPulseReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(RecordingPulseReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(RecordingPulseReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(RecordingPulseReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(RecordingPulseReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(RecordingPulseReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(RecordingPulseReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(RecordingPulseReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(RecordingPulseReadout.trimmedNote("a\nb") == "a\nb")
        #expect(RecordingPulseReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(RecordingPulseReadout.trimmedNote("") == "")
        #expect(RecordingPulseReadout.trimmedNote(" lid ") == "lid")
        #expect(RecordingPulseReadout.trimmedNote("\u{00A0}lid\u{00A0}") == "lid")
    }

    @Test func aSilentWingStaysQuietAndTheProducerNameIsNotRead() {
        let quiet = RecordingMotion.Input(
            producer: .meetingFixture, isRecording: false, elapsed: 12, stopAvailable: true)
        #expect(RecordingPulseReadout.title(recording: false, clocked: true, breathing: true, note: "Meeting") == "")
        #expect(RecordingPulseReadout.title(recording: false, clocked: false, breathing: false, note: "\u{200B}") == "")
        #expect(RecordingMotion.pulseReadout(quiet, reduceMotion: false, note: "Meeting preview") == "")
        let spoken = RecordingMotion.pulseReadout(quiet, reduceMotion: false, note: "Screen")
        #expect(spoken.isEmpty)
        #expect(!spoken.contains("Meeting"))
        #expect(!spoken.contains("preview"))
        #expect(!spoken.contains("Screen"))
    }

    @Test func aRecordingWithoutAClockSpeaksUnavailable() {
        let missing = RecordingMotion.Input(
            producer: .recordly, isRecording: true, elapsed: nil, stopAvailable: true)
        let nan = RecordingMotion.Input(
            producer: .recordly, isRecording: true, elapsed: .nan, stopAvailable: false)
        #expect(RecordingPulseReadout.title(recording: true, clocked: false, breathing: false, note: " \t\n\r\u{00A0}") == "Unavailable")
        #expect(RecordingPulseReadout.title(recording: true, clocked: false, breathing: false, note: "\u{200B}") == "Unavailable \u{200B}")
        #expect(RecordingPulseReadout.title(recording: true, clocked: false, breathing: false, note: " \u{200B} ") == "Unavailable \u{200B}")
        #expect(RecordingMotion.pulseReadout(missing, reduceMotion: false, note: "\t\u{200B}\n") == "Unavailable \u{200B}")
        #expect(RecordingMotion.pulseReadout(nan, reduceMotion: false, note: "") == "Unavailable")
        let spoken = RecordingMotion.pulseReadout(missing, reduceMotion: true, note: "")
        #expect(spoken == "Unavailable")
        #expect(!spoken.contains("Screen"))
        #expect(!spoken.contains("second"))
    }

    @Test func reduceMotionSpeaksSteadyAndTheClockIsNotRead() {
        let held = RecordingMotion.Input(
            producer: .recordly, isRecording: true, elapsed: 125, stopAvailable: false)
        #expect(RecordingPulseReadout.title(recording: true, clocked: true, breathing: false, note: "") == "Steady")
        #expect(RecordingPulseReadout.title(recording: true, clocked: true, breathing: false, note: "\u{000B}") == "Steady \u{000B}")
        #expect(RecordingPulseReadout.title(recording: true, clocked: true, breathing: false, note: "\n\u{200B}\r") == "Steady \u{200B}")
        #expect(RecordingMotion.pulseReadout(held, reduceMotion: true, note: "\u{000B}lid") == "Steady \u{000B}lid")
        let spoken = RecordingMotion.pulseReadout(held, reduceMotion: true, note: "")
        #expect(spoken == "Steady")
        #expect(!spoken.contains("minute"))
        #expect(!spoken.contains("second"))
        #expect(!spoken.contains("Screen"))
        #expect(!spoken.contains("125"))
    }

    @Test func aClockedRecordingSpeaksBreathing() {
        let live = RecordingMotion.Input(
            producer: .meetingFixture, isRecording: true, elapsed: 3, stopAvailable: true)
        let infinite = RecordingMotion.Input(
            producer: .recordly, isRecording: true, elapsed: .infinity, stopAvailable: true)
        let zero = RecordingMotion.Input(
            producer: .recordly, isRecording: true, elapsed: 0, stopAvailable: true)
        #expect(RecordingPulseReadout.title(recording: true, clocked: true, breathing: true, note: "\u{3000}") == "Breathing \u{3000}")
        #expect(RecordingPulseReadout.title(recording: true, clocked: true, breathing: true, note: "\u{00A0}\u{3000}\u{00A0}") == "Breathing \u{3000}")
        #expect(RecordingMotion.pulseReadout(live, reduceMotion: false, note: "\u{3000}lid") == "Breathing \u{3000}lid")
        #expect(RecordingMotion.pulseReadout(infinite, reduceMotion: false, note: "") == "Unavailable")
        #expect(RecordingMotion.pulseReadout(zero, reduceMotion: false, note: "") == "Breathing")
        let spoken = RecordingMotion.pulseReadout(live, reduceMotion: false, note: " lid ")
        #expect(spoken == "Breathing lid")
        #expect(!spoken.contains("Meeting"))
        #expect(!spoken.contains("preview"))
        #expect(!spoken.contains("second"))
    }
}
