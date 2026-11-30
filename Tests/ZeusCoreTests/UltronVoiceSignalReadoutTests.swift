import Testing
@testable import ZeusCore

@Suite("Ultron voice signal readout")
struct UltronVoiceSignalReadoutTests {
    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(UltronVoiceSignalReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(UltronVoiceSignalReadout.blankScalars.count == 5)
        #expect(UltronVoiceSignalReadout.blankScalars.contains(" "))
        #expect(UltronVoiceSignalReadout.blankScalars.contains("\t"))
        #expect(UltronVoiceSignalReadout.blankScalars.contains("\n"))
        #expect(UltronVoiceSignalReadout.blankScalars.contains("\r"))
        #expect(UltronVoiceSignalReadout.blankScalars.contains("\u{00A0}"))
        #expect(!UltronVoiceSignalReadout.blankScalars.contains("\u{200B}"))
        #expect(!UltronVoiceSignalReadout.blankScalars.contains("\u{000B}"))
        #expect(!UltronVoiceSignalReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(UltronVoiceSignalReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(UltronVoiceSignalReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(UltronVoiceSignalReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(UltronVoiceSignalReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(UltronVoiceSignalReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(UltronVoiceSignalReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(UltronVoiceSignalReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(UltronVoiceSignalReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(UltronVoiceSignalReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(UltronVoiceSignalReadout.trimmedNote("a\nb") == "a\nb")
        #expect(UltronVoiceSignalReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(UltronVoiceSignalReadout.trimmedNote("") == "")
        #expect(UltronVoiceSignalReadout.trimmedNote(" lid ") == "lid")
        #expect(UltronVoiceSignalReadout.trimmedNote("\u{00A0}lid\u{00A0}") == "lid")
    }

    @Test func aNonFiniteReadingStaysQuietAndTheSamplesAreNotRead() {
        #expect(UltronVoiceSignalReadout.title(intensity: .nan, sampleRate: 24_000, sampleOffset: 0, note: "Secret") == "")
        #expect(UltronVoiceSignalReadout.title(intensity: 1, sampleRate: .nan, sampleOffset: 0, note: "\u{200B}") == "")
        #expect(UltronVoiceSignalReadout.title(intensity: .infinity, sampleRate: 24_000, sampleOffset: 0, note: "Secret") == "")
        #expect(UltronVoiceSignal.signalReadout(intensity: .nan, sampleRate: 24_000, sampleOffset: 0, note: "Secret") == "")
        let off = UltronVoiceSignalReadout.title(intensity: 0, sampleRate: 24_000, sampleOffset: 0, note: "")
        #expect(off == "Off")
        #expect(!off.contains("Secret"))
    }

    @Test func aWeakIntensitySpeaksOffAndANoteKeepsTheThreeScalars() {
        #expect(UltronVoiceSignalReadout.title(intensity: 0, sampleRate: 24_000, sampleOffset: 0, note: " \t\n\r\u{00A0}") == "Off")
        #expect(UltronVoiceSignalReadout.title(intensity: -1, sampleRate: 24_000, sampleOffset: 0, note: " lid ") == "Off lid")
        #expect(UltronVoiceSignalReadout.title(intensity: 0.01, sampleRate: 24_000, sampleOffset: 0, note: "\u{200B}") == "Off \u{200B}")
        #expect(UltronVoiceSignalReadout.title(intensity: 0, sampleRate: 24_000, sampleOffset: 0, note: " \u{200B} ") == "Off \u{200B}")
        #expect(UltronVoiceSignal.signalReadout(intensity: 0, sampleRate: 24_000, note: "\t\u{200B}\n") == "Off \u{200B}")
    }

    @Test func aDeadRateOrBadOffsetSpeaksPlain() {
        #expect(UltronVoiceSignalReadout.title(intensity: 1, sampleRate: 0, sampleOffset: 0, note: "") == "Plain")
        #expect(UltronVoiceSignalReadout.title(intensity: 1, sampleRate: 24_000, sampleOffset: -1, note: "lid") == "Plain lid")
        #expect(UltronVoiceSignalReadout.title(intensity: 1, sampleRate: 0, sampleOffset: 0, note: "\u{000B}") == "Plain \u{000B}")
        #expect(UltronVoiceSignalReadout.title(intensity: 1, sampleRate: 24_000, sampleOffset: .nan, note: "\n\u{200B}\r") == "Plain \u{200B}")
        #expect(UltronVoiceSignal.signalReadout(intensity: 1, sampleRate: 0, note: "\u{000B}lid") == "Plain \u{000B}lid")
    }

    @Test func aReadingThatWillModulateSpeaksTextured() {
        #expect(UltronVoiceSignalReadout.title(intensity: 1, sampleRate: 24_000, sampleOffset: 0, note: "") == "Textured")
        #expect(UltronVoiceSignalReadout.title(intensity: 0.02, sampleRate: 48_000, sampleOffset: 4, note: " \t\n\r\u{00A0}") == "Textured")
        #expect(UltronVoiceSignalReadout.title(intensity: 1, sampleRate: 24_000, sampleOffset: 0, note: "\u{3000}") == "Textured \u{3000}")
        #expect(UltronVoiceSignalReadout.title(intensity: 1, sampleRate: 24_000, sampleOffset: 0, note: "\u{00A0}\u{3000}\u{00A0}") == "Textured \u{3000}")
        #expect(UltronVoiceSignal.signalReadout(intensity: 0.8, sampleRate: 48_000, sampleOffset: 113, note: "\u{3000}lid") == "Textured \u{3000}lid")
    }
}
