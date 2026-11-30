import Testing
@testable import ZeusCore

@Suite("Pointing span readout")
struct PointingSpanReadoutTests {
    private func marked() -> PointingTraceSpans {
        var trace = PointingTraceSpans()
        trace.mark(.keyDown, at: 1)
        return trace
    }

    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(PointingSpanReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(PointingSpanReadout.blankScalars.count == 5)
        #expect(PointingSpanReadout.blankScalars.contains(" "))
        #expect(PointingSpanReadout.blankScalars.contains("\t"))
        #expect(PointingSpanReadout.blankScalars.contains("\n"))
        #expect(PointingSpanReadout.blankScalars.contains("\r"))
        #expect(PointingSpanReadout.blankScalars.contains("\u{00A0}"))
        #expect(!PointingSpanReadout.blankScalars.contains("\u{200B}"))
        #expect(!PointingSpanReadout.blankScalars.contains("\u{000B}"))
        #expect(!PointingSpanReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(PointingSpanReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(PointingSpanReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(PointingSpanReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(PointingSpanReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(PointingSpanReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(PointingSpanReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(PointingSpanReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(PointingSpanReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(PointingSpanReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(PointingSpanReadout.trimmedNote("a\nb") == "a\nb")
        #expect(PointingSpanReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(PointingSpanReadout.trimmedNote("") == "")
        #expect(PointingSpanReadout.trimmedNote(" lid ") == "lid")
        #expect(PointingSpanReadout.trimmedNote("\u{00A0}lid\u{00A0}") == "lid")
    }

    @Test func anEmptyTraceStaysQuietAndTheNameIsNotRead() {
        let quiet = PointingTraceSpans()
        #expect(quiet.isEmpty)
        #expect(PointingSpanReadout.title(empty: true, outcome: .completed, note: "Secret Trail") == "")
        #expect(PointingSpanReadout.title(empty: true, outcome: .failed, note: "\u{200B}") == "")
        #expect(quiet.spanReadout(outcome: .cancelled, note: "Secret Trail") == "")
        let spoken = marked().spanReadout(outcome: .completed, note: "")
        #expect(spoken == "Done")
        #expect(!spoken.contains("Secret"))
    }

    @Test func aMarkedTraceSpeaksDoneAndKeepsZeroWidthSpace() {
        let trace = marked()
        #expect(PointingSpanReadout.title(empty: false, outcome: .completed, note: " \t\n\r\u{00A0}") == "Done")
        #expect(PointingSpanReadout.title(empty: false, outcome: .completed, note: " lid ") == "Done lid")
        #expect(PointingSpanReadout.title(empty: false, outcome: .completed, note: "\u{200B}") == "Done \u{200B}")
        #expect(PointingSpanReadout.title(empty: false, outcome: .completed, note: " \u{200B} ") == "Done \u{200B}")
        #expect(trace.spanReadout(outcome: .completed, note: "\t\u{200B}\n") == "Done \u{200B}")
    }

    @Test func aCancelSpeaksCancelledAndKeepsVerticalTab() {
        let trace = marked()
        #expect(PointingSpanReadout.title(empty: false, outcome: .cancelled, note: "") == "Cancelled")
        #expect(PointingSpanReadout.title(empty: false, outcome: .cancelled, note: "\u{000B}") == "Cancelled \u{000B}")
        #expect(PointingSpanReadout.title(empty: false, outcome: .cancelled, note: "\n\u{200B}\r") == "Cancelled \u{200B}")
        #expect(trace.spanReadout(outcome: .cancelled, note: "\u{000B}lid") == "Cancelled \u{000B}lid")
        #expect(trace.spanReadout(outcome: .interrupted, note: "\n\u{200B}\n") == "Interrupted \u{200B}")
    }

    @Test func aFailedOrEmptyEndingKeepsIdeographicSpace() {
        let trace = marked()
        #expect(PointingSpanReadout.title(empty: false, outcome: .failed, note: "\u{3000}") == "Failed \u{3000}")
        #expect(PointingSpanReadout.title(empty: false, outcome: .failed, note: "\u{00A0}\u{3000}\u{00A0}") == "Failed \u{3000}")
        #expect(PointingSpanReadout.title(empty: false, outcome: .empty, note: "") == "Empty")
        #expect(trace.spanReadout(outcome: .empty, note: "\u{3000}lid") == "Empty \u{3000}lid")
        #expect(trace.spanReadout(outcome: .interrupted, note: " \t\n\r\u{00A0}") == "Interrupted")
    }
}
