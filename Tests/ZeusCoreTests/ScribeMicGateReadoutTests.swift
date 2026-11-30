import Testing
@testable import ZeusCore

@Suite("Scribe mic gate readout")
struct ScribeMicGateReadoutTests {
    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(ScribeMicGateReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(ScribeMicGateReadout.blankScalars.count == 5)
        #expect(ScribeMicGateReadout.blankScalars.contains(" "))
        #expect(ScribeMicGateReadout.blankScalars.contains("\t"))
        #expect(ScribeMicGateReadout.blankScalars.contains("\n"))
        #expect(ScribeMicGateReadout.blankScalars.contains("\r"))
        #expect(ScribeMicGateReadout.blankScalars.contains("\u{00A0}"))
        #expect(!ScribeMicGateReadout.blankScalars.contains("\u{200B}"))
        #expect(!ScribeMicGateReadout.blankScalars.contains("\u{000B}"))
        #expect(!ScribeMicGateReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(ScribeMicGateReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(ScribeMicGateReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(ScribeMicGateReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(ScribeMicGateReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(ScribeMicGateReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(ScribeMicGateReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(ScribeMicGateReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(ScribeMicGateReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(ScribeMicGateReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(ScribeMicGateReadout.trimmedNote("a\nb") == "a\nb")
        #expect(ScribeMicGateReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(ScribeMicGateReadout.trimmedNote("") == "")
        #expect(ScribeMicGateReadout.trimmedNote(" lid ") == "lid")
        #expect(ScribeMicGateReadout.trimmedNote("\u{00A0}lid\u{00A0}") == "lid")
    }

    @Test func aSystemFrameStaysQuietAndTheAppNameIsNotRead() {
        #expect(ScribeMicGateReadout.title(source: .system, mute: .muted, note: "Secret Buds") == "")
        #expect(ScribeMicGateReadout.title(source: .system, mute: .unmuted, note: "\u{200B}") == "")
        #expect(ScribeMicGateReadout.title(source: .system, mute: .unknown, note: "Secret Buds") == "")
        #expect(ScribeMicGate.routeReadout(source: .system, mute: .muted, note: "Secret Buds") == "")
        let open = ScribeMicGateReadout.title(source: .microphone, mute: .unmuted, note: "")
        #expect(open == "Open")
        #expect(!open.contains("Secret"))
    }

    @Test func anUnmutedMicrophoneSpeaksOpen() {
        #expect(ScribeMicGateReadout.title(source: .microphone, mute: .unmuted, note: " \t\n\r\u{00A0}") == "Open")
        #expect(ScribeMicGateReadout.title(source: .microphone, mute: .unmuted, note: " lid ") == "Open lid")
        #expect(ScribeMicGateReadout.title(source: .microphone, mute: .unmuted, note: "\u{200B}") == "Open \u{200B}")
        #expect(ScribeMicGateReadout.title(source: .microphone, mute: .unmuted, note: " \u{200B} ") == "Open \u{200B}")
        #expect(ScribeMicGate.routeReadout(source: .microphone, mute: .unmuted, note: "\t\u{200B}\n") == "Open \u{200B}")
    }

    @Test func aMutedMicrophoneSpeaksMuted() {
        #expect(ScribeMicGateReadout.title(source: .microphone, mute: .muted, note: "") == "Muted")
        #expect(ScribeMicGateReadout.title(source: .microphone, mute: .muted, note: "lid") == "Muted lid")
        #expect(ScribeMicGateReadout.title(source: .microphone, mute: .muted, note: "\u{000B}") == "Muted \u{000B}")
        #expect(ScribeMicGateReadout.title(source: .microphone, mute: .muted, note: "\n\u{200B}\r") == "Muted \u{200B}")
        #expect(ScribeMicGate.routeReadout(source: .microphone, mute: .muted, note: "\u{000B}lid") == "Muted \u{000B}lid")
    }

    @Test func anUnknownMuteSpeaksUnknown() {
        #expect(ScribeMicGateReadout.title(source: .microphone, mute: .unknown, note: "") == "Unknown")
        #expect(ScribeMicGateReadout.title(source: .microphone, mute: .unknown, note: " \t\n\r\u{00A0}") == "Unknown")
        #expect(ScribeMicGateReadout.title(source: .microphone, mute: .unknown, note: "\u{3000}") == "Unknown \u{3000}")
        #expect(ScribeMicGateReadout.title(source: .microphone, mute: .unknown, note: "\u{00A0}\u{3000}\u{00A0}") == "Unknown \u{3000}")
        #expect(ScribeMicGate.routeReadout(source: .microphone, mute: .unknown, note: "\u{3000}lid") == "Unknown \u{3000}lid")
    }
}
