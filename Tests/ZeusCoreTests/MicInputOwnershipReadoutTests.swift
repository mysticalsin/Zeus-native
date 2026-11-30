import Foundation
import Testing
@testable import ZeusCore

@Suite("Mic ownership readout")
struct MicInputOwnershipReadoutTests {
    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(MicInputOwnershipReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(MicInputOwnershipReadout.blankScalars.count == 5)
        #expect(MicInputOwnershipReadout.blankScalars.contains(" "))
        #expect(MicInputOwnershipReadout.blankScalars.contains("\t"))
        #expect(MicInputOwnershipReadout.blankScalars.contains("\n"))
        #expect(MicInputOwnershipReadout.blankScalars.contains("\r"))
        #expect(MicInputOwnershipReadout.blankScalars.contains("\u{00A0}"))
        #expect(!MicInputOwnershipReadout.blankScalars.contains("\u{200B}"))
        #expect(!MicInputOwnershipReadout.blankScalars.contains("\u{000B}"))
        #expect(!MicInputOwnershipReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(MicInputOwnershipReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(MicInputOwnershipReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(MicInputOwnershipReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(MicInputOwnershipReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(MicInputOwnershipReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(MicInputOwnershipReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(MicInputOwnershipReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(MicInputOwnershipReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(MicInputOwnershipReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(MicInputOwnershipReadout.trimmedNote("a\nb") == "a\nb")
        #expect(MicInputOwnershipReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(MicInputOwnershipReadout.trimmedNote("") == "")
        #expect(MicInputOwnershipReadout.trimmedNote(" room ") == "room")
        #expect(MicInputOwnershipReadout.trimmedNote("\u{00A0}room\u{00A0}") == "room")
    }

    @Test func aReleasedMicStaysQuietAndTheAppNameIsNotRead() {
        #expect(MicInputOwnershipReadout.title(listening: false, shared: false, note: "Secret App") == "")
        #expect(MicInputOwnershipReadout.title(listening: false, shared: true, note: "\u{200B}") == "")
        var mic = MicInputOwnership()
        #expect(mic.ownershipReadout(note: "Secret App") == "")
        #expect(mic.recordsMicrophone == false)
        _ = mic.apply(.otherApp(active: true))
        #expect(mic.ownershipReadout(note: "Secret App") == "")
        #expect(mic.shared == false)
        let shown = MicInputOwnershipReadout.title(listening: true, shared: false, note: "")
        #expect(shown == "Listening")
        #expect(!shown.contains("Secret"))
        _ = mic.apply(.otherApp(active: false))
        _ = mic.apply(.zeusStarted)
        #expect(mic.recordsMicrophone == true)
        #expect(mic.shared == false)
        #expect(mic.ownershipReadout(note: "") == "Listening")
    }

    @Test func listeningSpeaksListeningAndANoteKeepsTheThreeScalars() {
        #expect(MicInputOwnershipReadout.title(listening: true, shared: false, note: " \t\n\r\u{00A0}") == "Listening")
        #expect(MicInputOwnershipReadout.title(listening: true, shared: false, note: " room ") == "Listening room")
        #expect(MicInputOwnershipReadout.title(listening: true, shared: false, note: "\u{200B}") == "Listening \u{200B}")
        #expect(MicInputOwnershipReadout.title(listening: true, shared: false, note: " \u{200B} ") == "Listening \u{200B}")
        var mic = MicInputOwnership()
        _ = mic.apply(.zeusStarted)
        #expect(mic.ownershipReadout(note: "\t\u{200B}\n") == "Listening \u{200B}")
        #expect(mic.recordsMicrophone == true)
        #expect(mic.shared == false)
    }

    @Test func aSharedMicSpeaksShared() {
        #expect(MicInputOwnershipReadout.title(listening: true, shared: true, note: "") == "Shared")
        #expect(MicInputOwnershipReadout.title(listening: true, shared: true, note: "room") == "Shared room")
        #expect(MicInputOwnershipReadout.title(listening: true, shared: true, note: "\u{000B}") == "Shared \u{000B}")
        #expect(MicInputOwnershipReadout.title(listening: true, shared: true, note: "\n\u{200B}\r") == "Shared \u{200B}")
        var mic = MicInputOwnership()
        _ = mic.apply(.zeusStarted)
        _ = mic.apply(.otherApp(active: true))
        #expect(mic.ownershipReadout(note: "\u{000B}room") == "Shared \u{000B}room")
        #expect(mic.shared == true)
        #expect(mic.recordsMicrophone == true)
    }

    @Test func stoppingReleasesTheMicAndAnIdeographicSpaceStays() {
        #expect(MicInputOwnershipReadout.title(listening: true, shared: true, note: " \t\n\r\u{00A0}") == "Shared")
        #expect(MicInputOwnershipReadout.title(listening: true, shared: true, note: "\u{3000}") == "Shared \u{3000}")
        #expect(MicInputOwnershipReadout.title(listening: true, shared: true, note: "\u{00A0}\u{3000}\u{00A0}") == "Shared \u{3000}")
        var mic = MicInputOwnership()
        _ = mic.apply(.zeusStarted)
        _ = mic.apply(.otherApp(active: true))
        #expect(mic.ownershipReadout(note: "\u{3000}room") == "Shared \u{3000}room")
        #expect(mic.shared == true)
        _ = mic.apply(.zeusStopped)
        #expect(mic.ownershipReadout(note: "\u{200B}") == "")
        #expect(mic.recordsMicrophone == false)
        #expect(mic.shared == false)
        _ = mic.apply(.otherApp(active: true))
        #expect(mic.ownershipReadout(note: "Secret App") == "")
    }
}
