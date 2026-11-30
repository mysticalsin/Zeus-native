import Testing
@testable import ZeusCore

@Suite("Voice key hold readout")
struct VoiceKeyHoldReadoutTests {
    private func title(_ chord: Shortcut, talk: Shortcut = .controlOption, dictation: Shortcut? = .rightCommand,
                       pointing: Shortcut = .controlOption, pointingOn: Bool = true, voiceOver: Bool = false,
                       screen: Bool = true, secondTalk: Shortcut? = nil, note: String = "") -> String {
        VoiceKeyHoldReadout.title(chord: chord, talk: talk, dictation: dictation, pointing: pointing,
                                  pointingEnabled: pointingOn, voiceOverOn: voiceOver, screenRecording: screen,
                                  secondTalk: secondTalk, note: note)
    }

    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(VoiceKeyHoldReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(VoiceKeyHoldReadout.blankScalars.count == 5)
        #expect(VoiceKeyHoldReadout.blankScalars.contains(" "))
        #expect(VoiceKeyHoldReadout.blankScalars.contains("\t"))
        #expect(VoiceKeyHoldReadout.blankScalars.contains("\n"))
        #expect(VoiceKeyHoldReadout.blankScalars.contains("\r"))
        #expect(VoiceKeyHoldReadout.blankScalars.contains("\u{00A0}"))
        #expect(!VoiceKeyHoldReadout.blankScalars.contains("\u{200B}"))
        #expect(!VoiceKeyHoldReadout.blankScalars.contains("\u{000B}"))
        #expect(!VoiceKeyHoldReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(VoiceKeyHoldReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(VoiceKeyHoldReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(VoiceKeyHoldReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(VoiceKeyHoldReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(VoiceKeyHoldReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(VoiceKeyHoldReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(VoiceKeyHoldReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(VoiceKeyHoldReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(VoiceKeyHoldReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(VoiceKeyHoldReadout.trimmedNote("a\nb") == "a\nb")
        #expect(VoiceKeyHoldReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(VoiceKeyHoldReadout.trimmedNote("") == "")
        #expect(VoiceKeyHoldReadout.trimmedNote(" lid ") == "lid")
        #expect(VoiceKeyHoldReadout.trimmedNote("\u{00A0}lid\u{00A0}") == "lid")
    }

    @Test func aScreenAwareTalkSpeaksScreenAndTheKeyNameIsNotRead() {
        let screen = title(.controlOption, note: "")
        #expect(screen == "Screen")
        #expect(!screen.contains("Control"))
        #expect(!screen.contains("Option"))
        #expect(!screen.contains("Secret"))
        #expect(title(.controlOption, pointingOn: false, note: "Secret Buds") == "Screen Secret Buds")
        #expect(title(.controlOption, note: " \t\n\r\u{00A0}") == "Screen")
        #expect(title(.controlOption, note: "\u{200B}") == "Screen \u{200B}")
        #expect(title(.controlOption, note: " \u{200B} ") == "Screen \u{200B}")
        #expect(VoiceKey.holdReadout(chord: .controlOption, talk: .controlOption, dictation: .rightCommand,
                                     pointing: .rightOption, pointingEnabled: true, voiceOverOn: false,
                                     screenRecording: true, note: "\t\u{200B}\n") == "Screen \u{200B}")
    }

    @Test func aPlainTalkSpeaksTalk() {
        #expect(title(.controlOption, screen: false, note: "") == "Talk")
        #expect(title(.controlOption, screen: false, note: " lid ") == "Talk lid")
        #expect(title(.controlOption, screen: false, note: "\u{00A0}lid\u{00A0}") == "Talk lid")
        #expect(title(.controlOption, screen: false, note: "\n\u{200B}\r") == "Talk \u{200B}")
        #expect(title(.function, pointing: .rightOption, screen: false, secondTalk: .function, note: "") == "Talk")
        #expect(title(.rightOption, pointing: .rightOption, screen: false, secondTalk: .rightOption, note: "\u{000B}lid") == "Talk \u{000B}lid")
        #expect(VoiceKey.holdReadout(chord: .controlOption, talk: .controlOption, dictation: nil,
                                     pointing: .controlOption, pointingEnabled: true, voiceOverOn: false,
                                     screenRecording: false, note: "\t\u{200B}\n") == "Talk \u{200B}")
    }

    @Test func aSeparatePointingKeySpeaksPointing() {
        let pointing = title(.rightOption, pointing: .rightOption, note: "")
        #expect(pointing == "Pointing")
        #expect(!pointing.contains("Right"))
        #expect(!pointing.contains("Option"))
        #expect(title(.rightOption, pointing: .rightOption, screen: false, note: "") == "Pointing")
        #expect(title(.rightOption, pointing: .rightOption, note: "\u{3000}") == "Pointing \u{3000}")
        #expect(title(.rightOption, pointing: .rightOption, note: "\u{00A0}\u{3000}\u{00A0}") == "Pointing \u{3000}")
        #expect(title(.controlOption, pointing: .rightOption, note: "") == "Screen")
        #expect(VoiceKey.holdReadout(chord: .rightOption, talk: .controlOption, dictation: .rightCommand,
                                     pointing: .rightOption, pointingEnabled: true, voiceOverOn: false,
                                     screenRecording: true, note: "\u{3000}lid") == "Pointing \u{3000}lid")
    }

    @Test func anyOtherHoldSpeaksQuiet() {
        #expect(title(.function, pointing: .rightOption, note: "") == "Quiet")
        #expect(title(.rightOption, pointing: .rightOption, pointingOn: false, note: "") == "Quiet")
        #expect(title(.controlOption, voiceOver: true, note: "") == "Quiet")
        #expect(title(.controlOption, talk: .optionCommand, voiceOver: true, note: "") == "Quiet")
        #expect(title(.optionCommand, voiceOver: true, note: "") == "Screen")
        let quiet = title(.function, pointing: .rightOption, note: "")
        #expect(!quiet.contains("Function"))
        #expect(!quiet.contains("Fn"))
        #expect(title(.function, pointing: .rightOption, note: "\u{000B}") == "Quiet \u{000B}")
        #expect(title(.controlOption, voiceOver: true, note: "\n\u{200B}\n") == "Quiet \u{200B}")
        #expect(VoiceKey.holdReadout(chord: .controlOption, talk: .controlOption, dictation: .rightCommand,
                                     pointing: .controlOption, pointingEnabled: true, voiceOverOn: true,
                                     screenRecording: true, note: "\u{000B}lid") == "Quiet \u{000B}lid")
    }
}
