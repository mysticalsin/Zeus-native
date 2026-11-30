import Testing
@testable import ZeusCore

@Suite("STT buffer tap readout")
struct STTBufferTapReadoutTests {
    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(STTBufferTapReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(STTBufferTapReadout.blankScalars.count == 5)
        #expect(STTBufferTapReadout.blankScalars.contains(" "))
        #expect(STTBufferTapReadout.blankScalars.contains("\t"))
        #expect(STTBufferTapReadout.blankScalars.contains("\n"))
        #expect(STTBufferTapReadout.blankScalars.contains("\r"))
        #expect(STTBufferTapReadout.blankScalars.contains("\u{00A0}"))
        #expect(!STTBufferTapReadout.blankScalars.contains("\u{200B}"))
        #expect(!STTBufferTapReadout.blankScalars.contains("\u{000B}"))
        #expect(!STTBufferTapReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(STTBufferTapReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(STTBufferTapReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(STTBufferTapReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(STTBufferTapReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(STTBufferTapReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(STTBufferTapReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(STTBufferTapReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(STTBufferTapReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(STTBufferTapReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(STTBufferTapReadout.trimmedNote("a\nb") == "a\nb")
        #expect(STTBufferTapReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(STTBufferTapReadout.trimmedNote("") == "")
        #expect(STTBufferTapReadout.trimmedNote(" lid ") == "lid")
        #expect(STTBufferTapReadout.trimmedNote("\u{00A0}lid\u{00A0}") == "lid")
    }

    @Test func aStaleTapStaysQuietAndTheClockIsNotRead() {
        #expect(STTBufferTapReadout.title(bufferSession: 3, currentSession: 4, rms: 0.05, hadSpeech: true, note: "Secret") == "")
        #expect(STTBufferTapReadout.title(bufferSession: 4, currentSession: 3, rms: .nan, hadSpeech: false, note: "\u{200B}") == "")
        #expect(STTBufferTapReadout.title(bufferSession: 1, currentSession: 2, rms: .infinity, hadSpeech: true, note: "Secret") == "")
        #expect(STTBufferGate.tapReadout(bufferSession: 3, currentSession: 4, rms: 0.05, hadSpeech: true, note: "Secret") == "")
        let held = STTBufferTapReadout.title(bufferSession: 4, currentSession: 4, rms: 0, hadSpeech: false, note: "")
        #expect(held == "Held")
        #expect(!held.contains("Secret"))
    }

    @Test func aLoudFrameSpeaksSpeechAndANoteKeepsTheThreeScalars() {
        #expect(STTBufferTapReadout.title(bufferSession: 4, currentSession: 4, rms: 0.05, hadSpeech: false, note: " \t\n\r\u{00A0}") == "Speech")
        #expect(STTBufferTapReadout.title(bufferSession: 4, currentSession: 4, rms: 0.008, hadSpeech: true, note: " lid ") == "Speech lid")
        #expect(STTBufferTapReadout.title(bufferSession: 4, currentSession: 4, rms: 0.05, hadSpeech: false, note: "\u{200B}") == "Speech \u{200B}")
        #expect(STTBufferTapReadout.title(bufferSession: 4, currentSession: 4, rms: 0.05, hadSpeech: false, note: " \u{200B} ") == "Speech \u{200B}")
        #expect(STTBufferGate.tapReadout(bufferSession: 4, currentSession: 4, rms: 0.05, hadSpeech: false, note: "\t\u{200B}\n") == "Speech \u{200B}")
    }

    @Test func aQuietFrameAfterSpeechSpeaksSilence() {
        #expect(STTBufferTapReadout.title(bufferSession: 4, currentSession: 4, rms: 0, hadSpeech: true, note: "") == "Silence")
        #expect(STTBufferTapReadout.title(bufferSession: 4, currentSession: 4, rms: 0.007, hadSpeech: true, note: "lid") == "Silence lid")
        #expect(STTBufferTapReadout.title(bufferSession: 4, currentSession: 4, rms: 0, hadSpeech: true, note: "\u{000B}") == "Silence \u{000B}")
        #expect(STTBufferTapReadout.title(bufferSession: 4, currentSession: 4, rms: .nan, hadSpeech: true, note: "\n\u{200B}\r") == "Silence \u{200B}")
        #expect(STTBufferGate.tapReadout(bufferSession: 4, currentSession: 4, rms: 0, hadSpeech: true, note: "\u{000B}lid") == "Silence \u{000B}lid")
    }

    @Test func aQuietFrameBeforeSpeechSpeaksHeld() {
        #expect(STTBufferTapReadout.title(bufferSession: 4, currentSession: 4, rms: 0, hadSpeech: false, note: "") == "Held")
        #expect(STTBufferTapReadout.title(bufferSession: 4, currentSession: 4, rms: 0.007, hadSpeech: false, note: " \t\n\r\u{00A0}") == "Held")
        #expect(STTBufferTapReadout.title(bufferSession: 4, currentSession: 4, rms: 0, hadSpeech: false, note: "\u{3000}") == "Held \u{3000}")
        #expect(STTBufferTapReadout.title(bufferSession: 4, currentSession: 4, rms: .nan, hadSpeech: false, note: "\u{00A0}\u{3000}\u{00A0}") == "Held \u{3000}")
        #expect(STTBufferGate.tapReadout(bufferSession: 4, currentSession: 4, rms: -1, hadSpeech: false, note: "\u{3000}lid") == "Held \u{3000}lid")
    }
}
