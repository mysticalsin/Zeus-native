import Testing
@testable import ZeusCore

@Suite("Command press readout")
struct CommandPressReadoutTests {
    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(CommandPressReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(CommandPressReadout.blankScalars.count == 5)
        #expect(CommandPressReadout.blankScalars.contains(" "))
        #expect(CommandPressReadout.blankScalars.contains("\t"))
        #expect(CommandPressReadout.blankScalars.contains("\n"))
        #expect(CommandPressReadout.blankScalars.contains("\r"))
        #expect(CommandPressReadout.blankScalars.contains("\u{00A0}"))
        #expect(!CommandPressReadout.blankScalars.contains("\u{200B}"))
        #expect(!CommandPressReadout.blankScalars.contains("\u{000B}"))
        #expect(!CommandPressReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(CommandPressReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(CommandPressReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(CommandPressReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(CommandPressReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(CommandPressReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(CommandPressReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(CommandPressReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(CommandPressReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(CommandPressReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(CommandPressReadout.trimmedNote("a\nb") == "a\nb")
        #expect(CommandPressReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(CommandPressReadout.trimmedNote("") == "")
        #expect(CommandPressReadout.trimmedNote(" lid ") == "lid")
        #expect(CommandPressReadout.trimmedNote("\u{00A0}lid\u{00A0}") == "lid")
    }

    @Test func aWaitingPressStaysQuietAndTheKeyNameIsNotRead() {
        #expect(CommandPressReadout.title(step: .wait, note: "Secret Key") == "")
        #expect(CommandPressReadout.title(step: .wait, note: "\u{200B}") == "")
        #expect(CommandHotkeyAccess.recoverReadout(voice: .ready, keyStillDown: false, note: "Secret Key") == "")
        #expect(CommandHotkeyAccess.recoverReadout(voice: .needsPrompt, keyStillDown: true, note: "Secret Key") == "")
        let listening = CommandPressReadout.title(step: .start, note: "")
        #expect(listening == "Listening")
        #expect(!listening.contains("Secret"))
    }

    @Test func anAskKeepsTheThreeScalars() {
        #expect(CommandPressReadout.title(step: .ask, note: " \t\n\r\u{00A0}") == "Ask")
        #expect(CommandPressReadout.title(step: .ask, note: " lid ") == "Ask lid")
        #expect(CommandPressReadout.title(step: .ask, note: "\u{200B}") == "Ask \u{200B}")
        #expect(CommandPressReadout.title(step: .ask, note: " \u{200B} ") == "Ask \u{200B}")
        #expect(CommandHotkeyAccess.pressReadout(voice: .needsPrompt, note: "\t\u{200B}\n") == "Ask \u{200B}")
    }

    @Test func aReadyPressSpeaksListening() {
        #expect(CommandPressReadout.title(step: .start, note: "") == "Listening")
        #expect(CommandPressReadout.title(step: .start, note: "lid") == "Listening lid")
        #expect(CommandPressReadout.title(step: .start, note: "\u{000B}") == "Listening \u{000B}")
        #expect(CommandPressReadout.title(step: .start, note: "\n\u{200B}\r") == "Listening \u{200B}")
        #expect(CommandHotkeyAccess.pressReadout(voice: .ready, note: "\u{000B}lid") == "Listening \u{000B}lid")
    }

    @Test func aDenialSpeaksVoiceOff() {
        #expect(CommandPressReadout.title(step: .degradeVoice, note: "") == "Voice off")
        #expect(CommandPressReadout.title(step: .degradeVoice, note: " \t\n\r\u{00A0}") == "Voice off")
        #expect(CommandPressReadout.title(step: .degradeVoice, note: "\u{3000}") == "Voice off \u{3000}")
        #expect(CommandPressReadout.title(step: .degradeVoice, note: "\u{00A0}\u{3000}\u{00A0}") == "Voice off \u{3000}")
        #expect(CommandHotkeyAccess.recoverReadout(voice: .denied, keyStillDown: true, note: "\u{3000}lid") == "Voice off \u{3000}lid")
        #expect(CommandHotkeyAccess.pressReadout(voice: .denied, note: "") == "Voice off")
    }
}
