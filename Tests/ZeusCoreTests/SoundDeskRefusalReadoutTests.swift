import Testing
@testable import ZeusCore

@Suite("Sound desk refusal readout")
struct SoundDeskRefusalReadoutTests {
    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(SoundDeskRefusalReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(SoundDeskRefusalReadout.blankScalars.count == 5)
        #expect(SoundDeskRefusalReadout.blankScalars.contains(" "))
        #expect(SoundDeskRefusalReadout.blankScalars.contains("\t"))
        #expect(SoundDeskRefusalReadout.blankScalars.contains("\n"))
        #expect(SoundDeskRefusalReadout.blankScalars.contains("\r"))
        #expect(SoundDeskRefusalReadout.blankScalars.contains("\u{00A0}"))
        #expect(!SoundDeskRefusalReadout.blankScalars.contains("\u{200B}"))
        #expect(!SoundDeskRefusalReadout.blankScalars.contains("\u{000B}"))
        #expect(!SoundDeskRefusalReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(SoundDeskRefusalReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(SoundDeskRefusalReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(SoundDeskRefusalReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(SoundDeskRefusalReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(SoundDeskRefusalReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(SoundDeskRefusalReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(SoundDeskRefusalReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(SoundDeskRefusalReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(SoundDeskRefusalReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(SoundDeskRefusalReadout.trimmedNote("a\nb") == "a\nb")
        #expect(SoundDeskRefusalReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(SoundDeskRefusalReadout.trimmedNote("") == "")
        #expect(SoundDeskRefusalReadout.trimmedNote(" lid ") == "lid")
        #expect(SoundDeskRefusalReadout.trimmedNote("\u{00A0}lid\u{00A0}") == "lid")
    }

    @Test func aCarryThatRefusedNothingStaysQuietAndTheAppNameIsNotRead() {
        let accepted = SoundDeskWriteReport(
            accepted: [.applyGain(id: "com.secret.Player", unit: 0.4)],
            refused: [],
            microphone: nil
        )
        #expect(SoundDeskRefusalReadout.title(refusedLevel: false, refusedRoute: false, note: "Secret Player") == "")
        #expect(SoundDeskRefusalReadout.title(refusedLevel: false, refusedRoute: false, note: "\u{200B}") == "")
        #expect(SoundDeskWriter.refusalReadout(for: accepted, note: "Secret Player") == "")
        let spoken = SoundDeskWriter.refusalReadout(for: accepted, note: "Secret Player")
        #expect(spoken.isEmpty)
        #expect(!spoken.contains("Secret"))
        #expect(!spoken.contains("Player"))
        let mute = SoundDeskWriteReport(accepted: [], refused: [.writeInputMute(true)], microphone: nil)
        #expect(SoundDeskWriter.deviceNote(for: mute) == nil)
        #expect(SoundDeskWriter.refusalReadout(for: mute, note: "Secret Player") == "")
    }

    @Test func aRefusedLevelSpeaksFirstAndANoteKeepsTheThreeScalars() {
        let level = SoundDeskWriteReport(
            accepted: [],
            refused: [.applyGain(id: "com.secret.Player", unit: 1.5)],
            microphone: nil
        )
        let both = SoundDeskWriteReport(
            accepted: [],
            refused: [
                .routeApp(id: "com.secret.Player", uid: "speakers"),
                .applyGain(id: "com.secret.Player", unit: 1.5),
            ],
            microphone: nil
        )
        #expect(SoundDeskRefusalReadout.title(refusedLevel: true, refusedRoute: true, note: " \t\n\r\u{00A0}") == SoundDeskWriter.levelNotApplied)
        #expect(SoundDeskRefusalReadout.title(refusedLevel: true, refusedRoute: false, note: " lid ") == "\(SoundDeskWriter.levelNotApplied) lid")
        #expect(SoundDeskRefusalReadout.title(refusedLevel: true, refusedRoute: false, note: "\u{200B}") == "\(SoundDeskWriter.levelNotApplied) \u{200B}")
        #expect(SoundDeskRefusalReadout.title(refusedLevel: true, refusedRoute: false, note: " \u{200B} ") == "\(SoundDeskWriter.levelNotApplied) \u{200B}")
        #expect(SoundDeskWriter.refusalReadout(for: level, note: "\t\u{200B}\n") == "\(SoundDeskWriter.levelNotApplied) \u{200B}")
        #expect(SoundDeskWriter.refusalReadout(for: both, note: "") == SoundDeskWriter.levelNotApplied)
        let spoken = SoundDeskWriter.refusalReadout(for: level, note: "")
        #expect(spoken == SoundDeskWriter.levelNotApplied)
        #expect(!spoken.contains("Secret"))
        #expect(!spoken.contains("Player"))
    }

    @Test func aRefusedRouteSpeaksWhenNoLevelWasRefused() {
        let route = SoundDeskWriteReport(
            accepted: [],
            refused: [.routeApp(id: "com.secret.Player", uid: "speakers")],
            microphone: nil
        )
        #expect(SoundDeskRefusalReadout.title(refusedLevel: false, refusedRoute: true, note: "") == SoundDeskWriter.routeNotApplied)
        #expect(SoundDeskRefusalReadout.title(refusedLevel: false, refusedRoute: true, note: "\u{3000}") == "\(SoundDeskWriter.routeNotApplied) \u{3000}")
        #expect(SoundDeskRefusalReadout.title(refusedLevel: false, refusedRoute: true, note: "\u{00A0}\u{3000}\u{00A0}") == "\(SoundDeskWriter.routeNotApplied) \u{3000}")
        #expect(SoundDeskWriter.refusalReadout(for: route, note: "\u{3000}lid") == "\(SoundDeskWriter.routeNotApplied) \u{3000}lid")
        #expect(SoundDeskRefusalReadout.title(refusedLevel: false, refusedRoute: true, note: "\u{000B}") == "\(SoundDeskWriter.routeNotApplied) \u{000B}")
        #expect(SoundDeskRefusalReadout.title(refusedLevel: false, refusedRoute: true, note: "\n\u{200B}\r") == "\(SoundDeskWriter.routeNotApplied) \u{200B}")
        let gain = SoundDeskWriteReport(accepted: [], refused: [.writeInputGain(0)], microphone: nil)
        #expect(SoundDeskWriter.refusalReadout(for: gain, note: "Secret Player") == "")
        let spoken = SoundDeskWriter.refusalReadout(for: route, note: "")
        #expect(spoken == SoundDeskWriter.routeNotApplied)
        #expect(!spoken.contains("Secret"))
        #expect(!spoken.contains("speakers"))
    }
}
