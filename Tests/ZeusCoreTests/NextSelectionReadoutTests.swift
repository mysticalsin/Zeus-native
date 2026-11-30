import Testing
@testable import ZeusCore

@Suite("Next selection readout")
struct NextSelectionReadoutTests {
    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(NextSelectionReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(NextSelectionReadout.blankScalars.count == 5)
        #expect(NextSelectionReadout.blankScalars.contains(" "))
        #expect(NextSelectionReadout.blankScalars.contains("\t"))
        #expect(NextSelectionReadout.blankScalars.contains("\n"))
        #expect(NextSelectionReadout.blankScalars.contains("\r"))
        #expect(NextSelectionReadout.blankScalars.contains("\u{00A0}"))
        #expect(!NextSelectionReadout.blankScalars.contains("\u{200B}"))
        #expect(!NextSelectionReadout.blankScalars.contains("\u{000B}"))
        #expect(!NextSelectionReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(NextSelectionReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(NextSelectionReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(NextSelectionReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(NextSelectionReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(NextSelectionReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(NextSelectionReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(NextSelectionReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(NextSelectionReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(NextSelectionReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(NextSelectionReadout.trimmedNote("a\nb") == "a\nb")
        #expect(NextSelectionReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(NextSelectionReadout.trimmedNote("") == "")
        #expect(NextSelectionReadout.trimmedNote(" lid ") == "lid")
        #expect(NextSelectionReadout.trimmedNote("\u{00A0}lid\u{00A0}") == "lid")
    }

    @Test func aLeavingCloseStaysQuietAndThePathIsNotRead() {
        let path = "/tmp/Quiet Hook.sock"
        let pid = "4412"
        #expect(NextSelectionReadout.title(peerClosed: true, leaving: true, note: path) == "")
        #expect(NextSelectionReadout.title(peerClosed: false, leaving: true, note: "\u{200B}") == "")
        #expect(UnixSocket.nextSelectionReadout(peerClosed: true, leaving: true, note: "Quiet Hook") == "")
        let spoken = UnixSocket.nextSelectionReadout(peerClosed: false, leaving: true, note: pid)
        #expect(spoken.isEmpty)
        #expect(!spoken.contains("Quiet"))
        #expect(!spoken.contains(path))
        #expect(!spoken.contains(pid))
        #expect(!spoken.contains("Peer"))
    }

    @Test func aPeerCloseSpeaksPeer() {
        #expect(NextSelectionReadout.title(peerClosed: true, leaving: false, note: " \t\n\r\u{00A0}") == "Peer")
        #expect(NextSelectionReadout.title(peerClosed: true, leaving: false, note: " lid ") == "Peer lid")
        #expect(NextSelectionReadout.title(peerClosed: true, leaving: false, note: "\u{200B}") == "Peer \u{200B}")
        #expect(NextSelectionReadout.title(peerClosed: true, leaving: false, note: " \u{200B} ") == "Peer \u{200B}")
        #expect(UnixSocket.nextSelectionReadout(peerClosed: true, leaving: false, note: "\t\u{200B}\n") == "Peer \u{200B}")
        let spoken = UnixSocket.nextSelectionReadout(peerClosed: true, leaving: false, note: "")
        #expect(spoken == "Peer")
        #expect(!spoken.contains("Quiet"))
        #expect(!spoken.contains("/tmp"))
        #expect(!spoken.contains("4412"))
    }

    @Test func theNextCloseWhileLeavingStaysQuiet() {
        let path = "/tmp/Quiet Hook.sock"
        #expect(NextSelectionReadout.title(peerClosed: true, leaving: true, note: "\u{200B}") == "")
        #expect(NextSelectionReadout.title(peerClosed: true, leaving: true, note: " \u{200B} ") == "")
        #expect(NextSelectionReadout.title(peerClosed: true, leaving: true, note: "\u{3000}") == "")
        #expect(UnixSocket.nextSelectionReadout(peerClosed: true, leaving: true, note: "\n\u{200B}\r") == "")
        let spoken = UnixSocket.nextSelectionReadout(peerClosed: true, leaving: true, note: path)
        #expect(spoken.isEmpty)
        #expect(!spoken.contains("Quiet"))
        #expect(!spoken.contains("Hook"))
        #expect(!spoken.contains("Peer"))
    }

    @Test func aMissedConnectStaysQuietAndAPeerCloseKeepsTheMarks() {
        #expect(NextSelectionReadout.title(peerClosed: false, leaving: false, note: "") == "")
        #expect(NextSelectionReadout.title(peerClosed: false, leaving: false, note: "\u{3000}") == "")
        #expect(UnixSocket.nextSelectionReadout(peerClosed: false, leaving: false, note: "Quiet Hook") == "")
        #expect(NextSelectionReadout.title(peerClosed: true, leaving: false, note: "\u{3000}") == "Peer \u{3000}")
        #expect(NextSelectionReadout.title(peerClosed: true, leaving: false, note: "\u{00A0}\u{3000}\u{00A0}") == "Peer \u{3000}")
        #expect(UnixSocket.nextSelectionReadout(peerClosed: true, leaving: false, note: "\u{3000}lid") == "Peer \u{3000}lid")
        #expect(NextSelectionReadout.title(peerClosed: true, leaving: false, note: "\u{000B}") == "Peer \u{000B}")
        #expect(NextSelectionReadout.title(peerClosed: true, leaving: false, note: "\n\u{200B}\r") == "Peer \u{200B}")
        #expect(UnixSocket.nextSelectionReadout(peerClosed: true, leaving: false, note: "\u{000B}lid") == "Peer \u{000B}lid")
        let spoken = UnixSocket.nextSelectionReadout(peerClosed: false, leaving: false, note: "")
        #expect(spoken.isEmpty)
        #expect(!spoken.contains("Quiet"))
    }
}
