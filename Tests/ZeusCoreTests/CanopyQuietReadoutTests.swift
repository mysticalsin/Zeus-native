import Testing
@testable import ZeusCore

@Suite("Canopy quiet readout")
struct CanopyQuietReadoutTests {
    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(CanopyQuietReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(CanopyQuietReadout.blankScalars.count == 5)
        #expect(CanopyQuietReadout.blankScalars.contains(" "))
        #expect(CanopyQuietReadout.blankScalars.contains("\t"))
        #expect(CanopyQuietReadout.blankScalars.contains("\n"))
        #expect(CanopyQuietReadout.blankScalars.contains("\r"))
        #expect(CanopyQuietReadout.blankScalars.contains("\u{00A0}"))
        #expect(!CanopyQuietReadout.blankScalars.contains("\u{200B}"))
        #expect(!CanopyQuietReadout.blankScalars.contains("\u{000B}"))
        #expect(!CanopyQuietReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(CanopyQuietReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(CanopyQuietReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(CanopyQuietReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(CanopyQuietReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(CanopyQuietReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(CanopyQuietReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(CanopyQuietReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(CanopyQuietReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(CanopyQuietReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(CanopyQuietReadout.trimmedNote("a\nb") == "a\nb")
        #expect(CanopyQuietReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(CanopyQuietReadout.trimmedNote("") == "")
        #expect(CanopyQuietReadout.trimmedNote(" lid ") == "lid")
        #expect(CanopyQuietReadout.trimmedNote("\u{00A0}lid\u{00A0}") == "lid")
    }

    @Test func aFreeMomentStaysQuietAndTheDeviceNameIsNotRead() {
        #expect(CanopyQuietReadout.title(asleep: false, locked: false, quietUntil: 2, now: 2, note: "Secret Buds") == "")
        #expect(CanopyQuietReadout.title(asleep: false, locked: false, quietUntil: 2, now: 3, note: "\u{200B}") == "")
        #expect(CanopyQuietReadout.title(asleep: false, locked: false, quietUntil: 0, now: 0, note: "Secret Buds") == "")
        #expect(EarbudsWords.canopyQuietReadout(asleep: false, locked: false, quietUntil: 2, now: 2, note: "Secret Buds") == "")
        let asleep = CanopyQuietReadout.title(asleep: true, locked: true, quietUntil: 9, now: 0, note: "")
        #expect(asleep == "Asleep")
        #expect(!asleep.contains("Secret"))
    }

    @Test func asleepWinsAndANoteKeepsTheThreeScalars() {
        #expect(CanopyQuietReadout.title(asleep: true, locked: true, quietUntil: 9, now: 0, note: " \t\n\r\u{00A0}") == "Asleep")
        #expect(CanopyQuietReadout.title(asleep: true, locked: false, quietUntil: 2, now: 5, note: " lid ") == "Asleep lid")
        #expect(CanopyQuietReadout.title(asleep: true, locked: false, quietUntil: 2, now: 0, note: "\u{200B}") == "Asleep \u{200B}")
        #expect(CanopyQuietReadout.title(asleep: true, locked: true, quietUntil: 4, now: 1, note: " \u{200B} ") == "Asleep \u{200B}")
        #expect(EarbudsWords.canopyQuietReadout(asleep: true, locked: true, quietUntil: 4, now: 1, note: "\t\u{200B}\n") == "Asleep \u{200B}")
    }

    @Test func lockedWinsOverTheQuietWindow() {
        #expect(CanopyQuietReadout.title(asleep: false, locked: true, quietUntil: 9, now: 0, note: "") == "Locked")
        #expect(CanopyQuietReadout.title(asleep: false, locked: true, quietUntil: 2, now: 8, note: "lid") == "Locked lid")
        #expect(CanopyQuietReadout.title(asleep: false, locked: true, quietUntil: 2, now: 0, note: "\u{000B}") == "Locked \u{000B}")
        #expect(CanopyQuietReadout.title(asleep: false, locked: true, quietUntil: 2, now: 0, note: "\n\u{200B}\r") == "Locked \u{200B}")
        #expect(EarbudsWords.canopyQuietReadout(asleep: false, locked: true, quietUntil: 2, now: 0, note: "\u{000B}lid") == "Locked \u{000B}lid")
    }

    @Test func theWindowSpeaksQuietUntilTheClockReachesIt() {
        #expect(CanopyQuietReadout.title(asleep: false, locked: false, quietUntil: 2, now: 0, note: "") == "Quiet")
        #expect(CanopyQuietReadout.title(asleep: false, locked: false, quietUntil: 2, now: 1.999, note: "") == "Quiet")
        #expect(CanopyQuietReadout.title(asleep: false, locked: false, quietUntil: 2, now: 2, note: "lid") == "")
        #expect(CanopyQuietReadout.title(asleep: false, locked: false, quietUntil: 2, now: 0, note: "\u{3000}") == "Quiet \u{3000}")
        #expect(CanopyQuietReadout.title(asleep: false, locked: false, quietUntil: 2, now: 0, note: "\u{00A0}\u{3000}\u{00A0}") == "Quiet \u{3000}")
        #expect(EarbudsWords.canopyQuietReadout(asleep: false, locked: false, quietUntil: 2, now: 0, note: "\u{3000}lid") == "Quiet \u{3000}lid")
    }
}
