import Testing
@testable import ZeusCore

@Suite("Recordly capture readout")
struct RecordlyCaptureReadoutTests {
    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(RecordlyCaptureReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(RecordlyCaptureReadout.blankScalars.count == 5)
        #expect(RecordlyCaptureReadout.blankScalars.contains(" "))
        #expect(RecordlyCaptureReadout.blankScalars.contains("\t"))
        #expect(RecordlyCaptureReadout.blankScalars.contains("\n"))
        #expect(RecordlyCaptureReadout.blankScalars.contains("\r"))
        #expect(RecordlyCaptureReadout.blankScalars.contains("\u{00A0}"))
        #expect(!RecordlyCaptureReadout.blankScalars.contains("\u{200B}"))
        #expect(!RecordlyCaptureReadout.blankScalars.contains("\u{000B}"))
        #expect(!RecordlyCaptureReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(RecordlyCaptureReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(RecordlyCaptureReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(RecordlyCaptureReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(RecordlyCaptureReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(RecordlyCaptureReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(RecordlyCaptureReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(RecordlyCaptureReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(RecordlyCaptureReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(RecordlyCaptureReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(RecordlyCaptureReadout.trimmedNote("a\nb") == "a\nb")
        #expect(RecordlyCaptureReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(RecordlyCaptureReadout.trimmedNote("") == "")
        #expect(RecordlyCaptureReadout.trimmedNote(" lid ") == "lid")
        #expect(RecordlyCaptureReadout.trimmedNote("\u{00A0}lid\u{00A0}") == "lid")
    }

    @Test func aDropBeforeTheMovieStaysQuietAndTheHostTimeIsNotRead() {
        #expect(RecordlyCaptureReadout.title(hasOrigin: false, admission: .drop, note: "Secret Buds") == "")
        #expect(RecordlyCaptureReadout.title(hasOrigin: false, admission: .drop, note: "\u{200B}") == "")
        #expect(RecordlyCaptureReadout.title(hasOrigin: false, admission: .drop, note: "86400") == "")
        var timeline = RecordlyCaptureTimeline()
        #expect(timeline.captureReadout(admission: .drop, note: "Secret Buds") == "")
        let started = RecordlyCaptureReadout.title(hasOrigin: false, admission: .startSession, note: "")
        #expect(started == "Started")
        #expect(!started.contains("Secret"))
        #expect(!started.contains("86400"))
    }

    @Test func theFirstVideoFrameSpeaksStarted() {
        #expect(RecordlyCaptureReadout.title(hasOrigin: false, admission: .startSession, note: " \t\n\r\u{00A0}") == "Started")
        #expect(RecordlyCaptureReadout.title(hasOrigin: true, admission: .startSession, note: " lid ") == "Started lid")
        #expect(RecordlyCaptureReadout.title(hasOrigin: false, admission: .startSession, note: "\u{200B}") == "Started \u{200B}")
        #expect(RecordlyCaptureReadout.title(hasOrigin: false, admission: .startSession, note: " \u{200B} ") == "Started \u{200B}")
        var timeline = RecordlyCaptureTimeline()
        #expect(timeline.captureReadout(admission: .startSession, note: "\t\u{200B}\n") == "Started \u{200B}")
    }

    @Test func aLaterSampleSpeaksFrame() {
        #expect(RecordlyCaptureReadout.title(hasOrigin: true, admission: .append, note: "") == "Frame")
        #expect(RecordlyCaptureReadout.title(hasOrigin: true, admission: .append, note: "lid") == "Frame lid")
        #expect(RecordlyCaptureReadout.title(hasOrigin: true, admission: .append, note: "\u{000B}") == "Frame \u{000B}")
        #expect(RecordlyCaptureReadout.title(hasOrigin: true, admission: .append, note: "\n\u{200B}\r") == "Frame \u{200B}")
        var timeline = RecordlyCaptureTimeline()
        _ = timeline.admit(presentationTime: 100, isVideo: true)
        #expect(timeline.captureReadout(admission: .append, note: "\u{000B}lid") == "Frame \u{000B}lid")
    }

    @Test func aSampleBeforeTheOriginSpeaksDropped() {
        #expect(RecordlyCaptureReadout.title(hasOrigin: true, admission: .drop, note: "") == "Dropped")
        #expect(RecordlyCaptureReadout.title(hasOrigin: true, admission: .drop, note: " \t\n\r\u{00A0}") == "Dropped")
        #expect(RecordlyCaptureReadout.title(hasOrigin: true, admission: .drop, note: "\u{3000}") == "Dropped \u{3000}")
        #expect(RecordlyCaptureReadout.title(hasOrigin: true, admission: .drop, note: "\u{00A0}\u{3000}\u{00A0}") == "Dropped \u{3000}")
        var timeline = RecordlyCaptureTimeline()
        _ = timeline.admit(presentationTime: 100, isVideo: true)
        #expect(timeline.captureReadout(admission: .drop, note: "\u{3000}lid") == "Dropped \u{3000}lid")
    }
}
