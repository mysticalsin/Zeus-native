import Testing
@testable import ZeusCore

@Suite("Listening mode readout")
struct ListeningModeReadoutTests {
    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(ListeningModeReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(ListeningModeReadout.blankScalars.count == 5)
        #expect(ListeningModeReadout.blankScalars.contains(" "))
        #expect(ListeningModeReadout.blankScalars.contains("\t"))
        #expect(ListeningModeReadout.blankScalars.contains("\n"))
        #expect(ListeningModeReadout.blankScalars.contains("\r"))
        #expect(ListeningModeReadout.blankScalars.contains("\u{00A0}"))
        #expect(!ListeningModeReadout.blankScalars.contains("\u{200B}"))
        #expect(!ListeningModeReadout.blankScalars.contains("\u{000B}"))
        #expect(!ListeningModeReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(ListeningModeReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(ListeningModeReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(ListeningModeReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(ListeningModeReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(ListeningModeReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(ListeningModeReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(ListeningModeReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(ListeningModeReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(ListeningModeReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(ListeningModeReadout.trimmedNote("a\nb") == "a\nb")
        #expect(ListeningModeReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(ListeningModeReadout.trimmedNote("") == "")
        #expect(ListeningModeReadout.trimmedNote(" lid ") == "lid")
        #expect(ListeningModeReadout.trimmedNote("\u{00A0}lid\u{00A0}") == "lid")
    }

    @Test func aHiddenPanelStaysQuietAndTheDeviceNameIsNotRead() {
        let hidden = ListeningModeStatus.hidden
        #expect(ListeningModeReadout.title(shown: false, current: .noiseCancelling, note: "Quiet Bud") == "")
        #expect(ListeningModeReadout.title(shown: false, current: .off, note: "\u{200B}") == "")
        #expect(ListeningModeMachine.listeningModeReadout(hidden, note: "Quiet Bud") == "")
        let spoken = ListeningModeMachine.listeningModeReadout(hidden, note: "Quiet Bud")
        #expect(spoken.isEmpty)
        #expect(!spoken.contains("Quiet"))
        #expect(!spoken.contains("Bud"))
    }

    @Test func aShownModeSpeaksWhatWasRead() {
        let off = ListeningModeStatus.shown(
            deviceName: "Quiet Bud", outputUID: "uid-1", current: .off,
            choices: [ModeChoice(mode: .off, offer: .available)], pending: nil
        )
        #expect(ListeningModeReadout.title(shown: true, current: .off, note: " \t\n\r\u{00A0}") == "Off")
        #expect(ListeningModeReadout.title(shown: true, current: .off, note: " lid ") == "Off lid")
        #expect(ListeningModeReadout.title(shown: true, current: .off, note: "\u{200B}") == "Off \u{200B}")
        #expect(ListeningModeReadout.title(shown: true, current: .off, note: " \u{200B} ") == "Off \u{200B}")
        #expect(ListeningModeMachine.listeningModeReadout(off, note: "\t\u{200B}\n") == "Off \u{200B}")
        let spoken = ListeningModeMachine.listeningModeReadout(off, note: "")
        #expect(spoken == "Off")
        #expect(!spoken.contains("Quiet"))
        #expect(!spoken.contains("Bud"))
    }

    @Test func aPendingAskIsNotSpoken() {
        let pending = ListeningModeStatus.shown(
            deviceName: "Quiet Bud", outputUID: "uid-1", current: .transparency,
            choices: [
                ModeChoice(mode: .off, offer: .available),
                ModeChoice(mode: .transparency, offer: .available),
                ModeChoice(mode: .noiseCancelling, offer: .refused),
            ],
            pending: .noiseCancelling
        )
        #expect(ListeningModeReadout.title(shown: true, current: .transparency, note: "") == "Transparency")
        #expect(ListeningModeReadout.title(shown: true, current: .transparency, note: "\u{3000}") == "Transparency \u{3000}")
        #expect(ListeningModeReadout.title(shown: true, current: .transparency, note: "\u{00A0}\u{3000}\u{00A0}") == "Transparency \u{3000}")
        #expect(ListeningModeMachine.listeningModeReadout(pending, note: "\u{3000}lid") == "Transparency \u{3000}lid")
        let spoken = ListeningModeMachine.listeningModeReadout(pending, note: "")
        #expect(spoken == "Transparency")
        #expect(!spoken.contains("Noise"))
        #expect(!spoken.contains("Quiet"))
    }

    @Test func noiseCancellingKeepsAVerticalTabAndAdaptiveIsSpoken() {
        #expect(ListeningModeReadout.title(shown: true, current: .noiseCancelling, note: "") == "Noise cancelling")
        #expect(ListeningModeReadout.title(shown: true, current: .noiseCancelling, note: "\u{000B}") == "Noise cancelling \u{000B}")
        #expect(ListeningModeReadout.title(shown: true, current: .noiseCancelling, note: "\n\u{200B}\r") == "Noise cancelling \u{200B}")
        #expect(ListeningModeMachine.listeningModeReadout(
            .shown(
                deviceName: "Quiet Bud", outputUID: "uid-1", current: .noiseCancelling,
                choices: [ModeChoice(mode: .off, offer: .available)], pending: nil
            ),
            note: "\u{000B}lid"
        ) == "Noise cancelling \u{000B}lid")
        #expect(ListeningModeReadout.title(shown: true, current: .adaptive, note: "") == "Adaptive")
        #expect(ListeningModeReadout.title(shown: true, current: .adaptive, note: " \t\n\r\u{00A0}") == "Adaptive")
        let choices = ListeningModeMask.choices(raw: 7, current: .off)
        #expect(choices?.contains(where: { $0.mode == .adaptive }) == false)
    }
}
