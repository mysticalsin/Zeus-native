import Testing
@testable import ZeusCore

@Suite("Chime tone readout")
struct ChimeToneReadoutTests {
    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(ChimeToneReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(ChimeToneReadout.blankScalars.count == 5)
        #expect(ChimeToneReadout.blankScalars.contains(" "))
        #expect(ChimeToneReadout.blankScalars.contains("\t"))
        #expect(ChimeToneReadout.blankScalars.contains("\n"))
        #expect(ChimeToneReadout.blankScalars.contains("\r"))
        #expect(ChimeToneReadout.blankScalars.contains("\u{00A0}"))
        #expect(!ChimeToneReadout.blankScalars.contains("\u{200B}"))
        #expect(!ChimeToneReadout.blankScalars.contains("\u{000B}"))
        #expect(!ChimeToneReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(ChimeToneReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(ChimeToneReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(ChimeToneReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(ChimeToneReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(ChimeToneReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(ChimeToneReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(ChimeToneReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(ChimeToneReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(ChimeToneReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(ChimeToneReadout.trimmedNote("a\nb") == "a\nb")
        #expect(ChimeToneReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(ChimeToneReadout.trimmedNote("") == "")
        #expect(ChimeToneReadout.trimmedNote(" lid ") == "lid")
        #expect(ChimeToneReadout.trimmedNote("\u{00A0}lid\u{00A0}") == "lid")
    }

    @Test func anUnshapedToneStaysQuietAndTheFrequencyIsNotRead() {
        #expect(ChimeToneReadout.title(event: .open, sampleCount: 0, note: "349.23") == "")
        #expect(ChimeToneReadout.title(event: .close, sampleCount: 0, note: "\u{200B}") == "")
        #expect(ChimeToneReadout.title(event: .open, sampleCount: 0, note: "493.88") == "")
        #expect(ChimeTone.toneReadout(event: .close, sampleCount: 0, note: "349.23") == "")
        let quiet = ChimeToneReadout.title(event: .open, sampleCount: 0, note: "349.23")
        #expect(quiet == "")
        #expect(!quiet.contains("349"))
    }

    @Test func aTonePastTheCapSpeaksLongAndANoteKeepsTheThreeScalars() {
        let over = Int((ChimeTone.maximumDuration * ChimeTone.sampleRate).rounded()) + 1
        #expect(ChimeToneReadout.title(event: .open, sampleCount: over, note: " \t\n\r\u{00A0}") == "Long")
        #expect(ChimeToneReadout.title(event: .close, sampleCount: over, note: " lid ") == "Long lid")
        #expect(ChimeToneReadout.title(event: .open, sampleCount: over, note: "\u{200B}") == "Long \u{200B}")
        #expect(ChimeToneReadout.title(event: .close, sampleCount: over, note: " \u{200B} ") == "Long \u{200B}")
        #expect(ChimeTone.toneReadout(event: .open, sampleCount: over, note: "\t\u{200B}\n") == "Long \u{200B}")
    }

    @Test func anOpenToneSpeaksRise() {
        #expect(ChimeToneReadout.title(event: .open, sampleCount: 2, note: "") == "Rise")
        #expect(ChimeToneReadout.title(event: .open, sampleCount: 2, note: "lid") == "Rise lid")
        #expect(ChimeToneReadout.title(event: .open, sampleCount: 2, note: "\u{000B}") == "Rise \u{000B}")
        #expect(ChimeToneReadout.title(event: .open, sampleCount: 2, note: "\n\u{200B}\r") == "Rise \u{200B}")
        #expect(ChimeTone.toneReadout(event: .open, sampleCount: 2, note: "\u{000B}lid") == "Rise \u{000B}lid")
    }

    @Test func aCloseToneSpeaksFall() {
        #expect(ChimeToneReadout.title(event: .close, sampleCount: 2, note: "") == "Fall")
        #expect(ChimeToneReadout.title(event: .close, sampleCount: 2, note: " \t\n\r\u{00A0}") == "Fall")
        #expect(ChimeToneReadout.title(event: .close, sampleCount: 2, note: "\u{3000}") == "Fall \u{3000}")
        #expect(ChimeToneReadout.title(event: .close, sampleCount: 2, note: "\u{00A0}\u{3000}\u{00A0}") == "Fall \u{3000}")
        #expect(ChimeTone.toneReadout(event: .close, sampleCount: 2, note: "\u{3000}lid") == "Fall \u{3000}lid")
    }

    @Test func synthesizedTonesSpeakRiseAndFall() {
        let openCount = ChimeTone.samples(for: .open).count
        let closeCount = ChimeTone.samples(for: .close).count
        let rise = ChimeTone.toneReadout(event: .open, sampleCount: openCount, note: "")
        let fall = ChimeTone.toneReadout(event: .close, sampleCount: closeCount, note: "")
        #expect(openCount > 1)
        #expect(closeCount > 1)
        #expect(rise == "Rise")
        #expect(fall == "Fall")
        #expect(!rise.contains("349"))
        #expect(!fall.contains("493"))
    }
}
