import Testing
@testable import ZeusCore

@Suite("Voice key readout")
struct VoiceKeyReadoutTests {
    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(VoiceKeyReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(VoiceKeyReadout.blankScalars.count == 5)
        #expect(VoiceKeyReadout.blankScalars.contains(" "))
        #expect(VoiceKeyReadout.blankScalars.contains("\t"))
        #expect(VoiceKeyReadout.blankScalars.contains("\n"))
        #expect(VoiceKeyReadout.blankScalars.contains("\r"))
        #expect(VoiceKeyReadout.blankScalars.contains("\u{00A0}"))
        #expect(!VoiceKeyReadout.blankScalars.contains("\u{200B}"))
        #expect(!VoiceKeyReadout.blankScalars.contains("\u{000B}"))
        #expect(!VoiceKeyReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(VoiceKeyReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(VoiceKeyReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(VoiceKeyReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(VoiceKeyReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(VoiceKeyReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(VoiceKeyReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(VoiceKeyReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(VoiceKeyReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(VoiceKeyReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(VoiceKeyReadout.trimmedNote("a\nb") == "a\nb")
        #expect(VoiceKeyReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(VoiceKeyReadout.trimmedNote("") == "")
        #expect(VoiceKeyReadout.trimmedNote(" lid ") == "lid")
        #expect(VoiceKeyReadout.trimmedNote("\u{00A0}lid\u{00A0}") == "lid")
    }

    @Test func aClosedRowStaysQuietAndTheKeyIsNotRead() {
        #expect(VoiceKeyReadout.title(armed: false, needsKey: true, present: true, paused: false, note: "sk-live") == "")
        #expect(VoiceKeyReadout.title(armed: true, needsKey: false, present: true, paused: false, note: "\u{200B}") == "")
        #expect(VoiceKeyReadout.title(armed: false, needsKey: true, present: false, paused: true, note: "sk-live") == "")
        #expect(VoiceProviderKeychain.keyReadout(provider: .kokoro, armed: true, present: true, paused: false, note: "sk-live") == "")
        let quiet = VoiceKeyReadout.title(armed: false, needsKey: true, present: true, paused: false, note: "sk-live")
        #expect(quiet == "")
        #expect(!quiet.contains("sk-"))
    }

    @Test func aLocalEngineDoesNotAskForAKey() {
        #expect(VoiceProviderKeychain.keyReadout(provider: .chatterbox, armed: true, present: false, paused: false, note: "sk-live") == "")
        #expect(!VoiceTTSProvider.kokoro.needsKey)
        #expect(VoiceTTSProvider.elevenLabs.needsKey)
    }

    @Test func aPauseWinsAndANoteKeepsTheThreeScalars() {
        #expect(VoiceKeyReadout.title(armed: true, needsKey: true, present: true, paused: true, note: " \t\n\r\u{00A0}") == "Paused")
        #expect(VoiceKeyReadout.title(armed: true, needsKey: true, present: false, paused: true, note: " lid ") == "Paused lid")
        #expect(VoiceKeyReadout.title(armed: true, needsKey: true, present: true, paused: true, note: "\u{200B}") == "Paused \u{200B}")
        #expect(VoiceKeyReadout.title(armed: true, needsKey: true, present: false, paused: true, note: " \u{200B} ") == "Paused \u{200B}")
        #expect(VoiceProviderKeychain.keyReadout(provider: .elevenLabs, armed: true, present: true, paused: true, note: "\t\u{200B}\n") == "Paused \u{200B}")
    }

    @Test func aSavedKeySpeaksReady() {
        #expect(VoiceKeyReadout.title(armed: true, needsKey: true, present: true, paused: false, note: "") == "Ready")
        #expect(VoiceKeyReadout.title(armed: true, needsKey: true, present: true, paused: false, note: "lid") == "Ready lid")
        #expect(VoiceKeyReadout.title(armed: true, needsKey: true, present: true, paused: false, note: "\u{000B}") == "Ready \u{000B}")
        #expect(VoiceKeyReadout.title(armed: true, needsKey: true, present: true, paused: false, note: "\n\u{200B}\r") == "Ready \u{200B}")
        #expect(VoiceProviderKeychain.keyReadout(provider: .gemini, armed: true, present: true, paused: false, note: "\u{000B}lid") == "Ready \u{000B}lid")
    }

    @Test func aMissingKeySpeaksNeedsKey() {
        #expect(VoiceKeyReadout.title(armed: true, needsKey: true, present: false, paused: false, note: "") == "Needs key")
        #expect(VoiceKeyReadout.title(armed: true, needsKey: true, present: false, paused: false, note: " \t\n\r\u{00A0}") == "Needs key")
        #expect(VoiceKeyReadout.title(armed: true, needsKey: true, present: false, paused: false, note: "\u{3000}") == "Needs key \u{3000}")
        #expect(VoiceKeyReadout.title(armed: true, needsKey: true, present: false, paused: false, note: "\u{00A0}\u{3000}\u{00A0}") == "Needs key \u{3000}")
        #expect(VoiceProviderKeychain.keyReadout(provider: .googleCloud, armed: true, present: false, paused: false, note: "\u{3000}lid") == "Needs key \u{3000}lid")
    }
}
