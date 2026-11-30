import Testing
@testable import ZeusCore

@Suite("Speech timeline readout")
struct SpeechTimelineReadoutTests {
    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(SpeechTimelineReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(SpeechTimelineReadout.blankScalars.count == 5)
        #expect(SpeechTimelineReadout.blankScalars.contains(" "))
        #expect(SpeechTimelineReadout.blankScalars.contains("\t"))
        #expect(SpeechTimelineReadout.blankScalars.contains("\n"))
        #expect(SpeechTimelineReadout.blankScalars.contains("\r"))
        #expect(SpeechTimelineReadout.blankScalars.contains("\u{00A0}"))
        #expect(!SpeechTimelineReadout.blankScalars.contains("\u{200B}"))
        #expect(!SpeechTimelineReadout.blankScalars.contains("\u{000B}"))
        #expect(!SpeechTimelineReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(SpeechTimelineReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(SpeechTimelineReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(SpeechTimelineReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(SpeechTimelineReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(SpeechTimelineReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(SpeechTimelineReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(SpeechTimelineReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(SpeechTimelineReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(SpeechTimelineReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(SpeechTimelineReadout.trimmedNote("a\nb") == "a\nb")
        #expect(SpeechTimelineReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(SpeechTimelineReadout.trimmedNote("") == "")
        #expect(SpeechTimelineReadout.trimmedNote(" lid ") == "lid")
        #expect(SpeechTimelineReadout.trimmedNote("\u{00A0}lid\u{00A0}") == "lid")
    }

    @Test func anUnscheduledTimelineStaysQuietAndThePathIsNotRead() {
        #expect(SpeechTimelineReadout.title(cueCount: 0, cancelled: false, usedEstimate: true, note: "Secret Buds") == "")
        #expect(SpeechTimelineReadout.title(cueCount: 0, cancelled: false, usedEstimate: false, note: "\u{200B}") == "")
        #expect(SpeechTimelineReadout.title(cueCount: 0, cancelled: false, usedEstimate: true, note: "/tmp/secret") == "")
        #expect(PresentTimeline.timelineReadout(cueCount: 0, cancelled: false, usedEstimate: true, note: "Secret Buds") == "")
        let stopped = SpeechTimelineReadout.title(cueCount: 1, cancelled: true, usedEstimate: true, note: "")
        #expect(stopped == "Stopped")
        #expect(!stopped.contains("Secret"))
        #expect(!stopped.contains("/tmp"))
    }

    @Test func aStopWinsAndANoteKeepsTheThreeScalars() {
        #expect(SpeechTimelineReadout.title(cueCount: 3, cancelled: true, usedEstimate: true, note: " \t\n\r\u{00A0}") == "Stopped")
        #expect(SpeechTimelineReadout.title(cueCount: 1, cancelled: true, usedEstimate: false, note: " lid ") == "Stopped lid")
        #expect(SpeechTimelineReadout.title(cueCount: 1, cancelled: true, usedEstimate: true, note: "\u{200B}") == "Stopped \u{200B}")
        #expect(SpeechTimelineReadout.title(cueCount: 2, cancelled: true, usedEstimate: false, note: " \u{200B} ") == "Stopped \u{200B}")
        #expect(PresentTimeline.timelineReadout(cueCount: 1, cancelled: true, usedEstimate: true, note: "\t\u{200B}\n") == "Stopped \u{200B}")
    }

    @Test func anEstimateSpeaksEstimate() {
        #expect(SpeechTimelineReadout.title(cueCount: 1, cancelled: false, usedEstimate: true, note: "") == "Estimate")
        #expect(SpeechTimelineReadout.title(cueCount: 4, cancelled: false, usedEstimate: true, note: "lid") == "Estimate lid")
        #expect(SpeechTimelineReadout.title(cueCount: 1, cancelled: false, usedEstimate: true, note: "\u{000B}") == "Estimate \u{000B}")
        #expect(SpeechTimelineReadout.title(cueCount: 1, cancelled: false, usedEstimate: true, note: "\n\u{200B}\r") == "Estimate \u{200B}")
        #expect(PresentTimeline.timelineReadout(cueCount: 1, cancelled: false, usedEstimate: true, note: "\u{000B}lid") == "Estimate \u{000B}lid")
    }

    @Test func aLockedTimelineSpeaksLocked() {
        #expect(SpeechTimelineReadout.title(cueCount: 1, cancelled: false, usedEstimate: false, note: "") == "Locked")
        #expect(SpeechTimelineReadout.title(cueCount: 1, cancelled: false, usedEstimate: false, note: " \t\n\r\u{00A0}") == "Locked")
        #expect(SpeechTimelineReadout.title(cueCount: 1, cancelled: false, usedEstimate: false, note: "\u{3000}") == "Locked \u{3000}")
        #expect(SpeechTimelineReadout.title(cueCount: 1, cancelled: false, usedEstimate: false, note: "\u{00A0}\u{3000}\u{00A0}") == "Locked \u{3000}")
        #expect(PresentTimeline.timelineReadout(cueCount: 1, cancelled: false, usedEstimate: false, note: "\u{3000}lid") == "Locked \u{3000}lid")
    }

    @Test func aStopWithNoCuesStillSpeaksAndAnEmptyNoteStaysOnTheWord() {
        #expect(SpeechTimelineReadout.title(cueCount: 0, cancelled: true, usedEstimate: false, note: "") == "Stopped")
        #expect(SpeechTimelineReadout.title(cueCount: 0, cancelled: true, usedEstimate: true, note: " \t") == "Stopped")
        #expect(PresentTimeline.timelineReadout(cueCount: 2, cancelled: false, usedEstimate: false, note: "lid") == "Locked lid")
    }
}
