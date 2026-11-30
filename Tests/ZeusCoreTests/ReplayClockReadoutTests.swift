import Testing
@testable import ZeusCore

@Suite("Replay clock readout")
struct ReplayClockReadoutTests {
    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(ReplayClockReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(ReplayClockReadout.blankScalars.count == 5)
        #expect(ReplayClockReadout.blankScalars.contains(" "))
        #expect(ReplayClockReadout.blankScalars.contains("\t"))
        #expect(ReplayClockReadout.blankScalars.contains("\n"))
        #expect(ReplayClockReadout.blankScalars.contains("\r"))
        #expect(ReplayClockReadout.blankScalars.contains("\u{00A0}"))
        #expect(!ReplayClockReadout.blankScalars.contains("\u{200B}"))
        #expect(!ReplayClockReadout.blankScalars.contains("\u{000B}"))
        #expect(!ReplayClockReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(ReplayClockReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(ReplayClockReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(ReplayClockReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(ReplayClockReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(ReplayClockReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(ReplayClockReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(ReplayClockReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(ReplayClockReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(ReplayClockReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(ReplayClockReadout.trimmedNote("a\nb") == "a\nb")
        #expect(ReplayClockReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(ReplayClockReadout.trimmedNote("") == "")
        #expect(ReplayClockReadout.trimmedNote(" lid ") == "lid")
        #expect(ReplayClockReadout.trimmedNote("\u{00A0}lid\u{00A0}") == "lid")
    }

    @Test func aRefusedClockStaysQuietAndTheTimeIsNotSpoken() {
        let eventLimit = ExplanationLimits.events
        let cueLimit = ExplanationLimits.events * ExplanationLimits.cuesPerEvent
        #expect(ReplayClockReadout.title(mediaTime: -1, eventCount: 1, cueCount: 1, note: "Secret") == "")
        #expect(ReplayClockReadout.title(mediaTime: .nan, eventCount: 0, cueCount: 0, note: "\u{200B}") == "")
        #expect(ReplayClockReadout.title(mediaTime: .infinity, eventCount: eventLimit, cueCount: cueLimit, note: "Secret") == "")
        #expect(ExplanationReplayRules.clockReadout(mediaTime: -0.1, eventCount: 1, cueCount: 0, note: "Secret") == "")
        let ready = ReplayClockReadout.title(mediaTime: 12.5, eventCount: 1, cueCount: 1, note: "")
        #expect(ready == "Ready")
        #expect(!ready.contains("12"))
        #expect(!ready.contains("Secret"))
    }

    @Test func tooManySpeaksFullAndANoteKeepsTheThreeScalars() {
        let eventLimit = ExplanationLimits.events
        let cueLimit = ExplanationLimits.events * ExplanationLimits.cuesPerEvent
        #expect(ReplayClockReadout.title(mediaTime: 1, eventCount: eventLimit + 1, cueCount: 0, note: " \t\n\r\u{00A0}") == "Full")
        #expect(ReplayClockReadout.title(mediaTime: -1, eventCount: eventLimit + 1, cueCount: 0, note: " lid ") == "Full lid")
        #expect(ReplayClockReadout.title(mediaTime: 1, eventCount: eventLimit, cueCount: cueLimit + 1, note: "\u{200B}") == "Full \u{200B}")
        #expect(ReplayClockReadout.title(mediaTime: .nan, eventCount: eventLimit + 1, cueCount: cueLimit + 1, note: " \u{200B} ") == "Full \u{200B}")
        #expect(ExplanationReplayRules.clockReadout(mediaTime: 1, eventCount: eventLimit + 1, cueCount: 0, note: "\t\u{200B}\n") == "Full \u{200B}")
    }

    @Test func anAdmittedClockSpeaksReady() {
        #expect(ReplayClockReadout.title(mediaTime: 0, eventCount: 0, cueCount: 0, note: "") == "Ready")
        #expect(ReplayClockReadout.title(mediaTime: 1, eventCount: 1, cueCount: 1, note: "lid") == "Ready lid")
        #expect(ReplayClockReadout.title(mediaTime: 1, eventCount: 1, cueCount: 1, note: "\u{000B}") == "Ready \u{000B}")
        #expect(ReplayClockReadout.title(mediaTime: 1, eventCount: 1, cueCount: 1, note: "\n\u{200B}\r") == "Ready \u{200B}")
        #expect(ExplanationReplayRules.clockReadout(mediaTime: 0, eventCount: 1, cueCount: 1, note: "\u{000B}lid") == "Ready \u{000B}lid")
    }

    @Test func aFullBudgetStillSpeaksReadyAndKeepsIdeographicSpace() {
        let eventLimit = ExplanationLimits.events
        let cueLimit = ExplanationLimits.events * ExplanationLimits.cuesPerEvent
        #expect(ReplayClockReadout.title(mediaTime: 1, eventCount: eventLimit, cueCount: cueLimit, note: "") == "Ready")
        #expect(ReplayClockReadout.title(mediaTime: 1, eventCount: eventLimit, cueCount: cueLimit, note: " \t\n\r\u{00A0}") == "Ready")
        #expect(ReplayClockReadout.title(mediaTime: 1, eventCount: eventLimit, cueCount: cueLimit, note: "\u{3000}") == "Ready \u{3000}")
        #expect(ReplayClockReadout.title(mediaTime: 1, eventCount: eventLimit, cueCount: cueLimit, note: "\u{00A0}\u{3000}\u{00A0}") == "Ready \u{3000}")
        #expect(ExplanationReplayRules.clockReadout(mediaTime: 1, eventCount: eventLimit, cueCount: cueLimit, note: "\u{3000}lid") == "Ready \u{3000}lid")
    }
}
