import Testing
@testable import ZeusCore

@Suite("Next socket close readout")
struct NextSocketCloseReadoutTests {
    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(NextSocketCloseReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(NextSocketCloseReadout.blankScalars.count == 5)
        #expect(NextSocketCloseReadout.blankScalars.contains(" "))
        #expect(NextSocketCloseReadout.blankScalars.contains("\t"))
        #expect(NextSocketCloseReadout.blankScalars.contains("\n"))
        #expect(NextSocketCloseReadout.blankScalars.contains("\r"))
        #expect(NextSocketCloseReadout.blankScalars.contains("\u{00A0}"))
        #expect(!NextSocketCloseReadout.blankScalars.contains("\u{200B}"))
        #expect(!NextSocketCloseReadout.blankScalars.contains("\u{000B}"))
        #expect(!NextSocketCloseReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(NextSocketCloseReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(NextSocketCloseReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(NextSocketCloseReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(NextSocketCloseReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(NextSocketCloseReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(NextSocketCloseReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(NextSocketCloseReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(NextSocketCloseReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(NextSocketCloseReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(NextSocketCloseReadout.trimmedNote("a\nb") == "a\nb")
        #expect(NextSocketCloseReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(NextSocketCloseReadout.trimmedNote("") == "")
        #expect(NextSocketCloseReadout.trimmedNote(" lid ") == "lid")
        #expect(NextSocketCloseReadout.trimmedNote("\u{00A0}lid\u{00A0}") == "lid")
    }

    @Test func anAlreadyClosedDescriptorStaysQuietAndThePathIsNotRead() {
        #expect(NextSocketCloseReadout.title(alreadyClosed: true, watched: true, onWatchThread: false, note: "/tmp/zeus.sock") == "")
        #expect(NextSocketCloseReadout.title(alreadyClosed: true, watched: false, onWatchThread: true, note: "pid 4242") == "")
        #expect(NextSocketCloseReadout.title(alreadyClosed: true, watched: true, onWatchThread: true, note: "\u{200B}") == "")
        #expect(PeerSigning.nextSocketCloseReadout(alreadyClosed: true, watched: true, onWatchThread: true, note: "/tmp/zeus.sock") == "")
        let quiet = PeerSigning.nextSocketCloseReadout(alreadyClosed: true, watched: false, onWatchThread: false, note: "/tmp/zeus.sock pid 4242")
        #expect(quiet.isEmpty)
        #expect(!quiet.contains("zeus"))
        #expect(!quiet.contains("4242"))
        #expect(!quiet.contains("tmp"))
    }

    @Test func aWatchStillInPollSpeaksWatch() {
        #expect(NextSocketCloseReadout.title(alreadyClosed: false, watched: true, onWatchThread: false, note: "") == "Watch")
        #expect(NextSocketCloseReadout.title(alreadyClosed: false, watched: true, onWatchThread: false, note: " \t\n\r\u{00A0}") == "Watch")
        #expect(NextSocketCloseReadout.title(alreadyClosed: false, watched: true, onWatchThread: false, note: "\u{200B}") == "Watch \u{200B}")
        #expect(NextSocketCloseReadout.title(alreadyClosed: false, watched: true, onWatchThread: false, note: " \u{200B} ") == "Watch \u{200B}")
        #expect(PeerSigning.nextSocketCloseReadout(alreadyClosed: false, watched: true, onWatchThread: false, note: "\t\u{200B}\n") == "Watch \u{200B}")
        let spoken = PeerSigning.nextSocketCloseReadout(alreadyClosed: false, watched: true, onWatchThread: false, note: "")
        #expect(spoken == "Watch")
        #expect(!spoken.contains("/"))
        #expect(!spoken.contains("pid"))
    }

    @Test func noWatchClosesNow() {
        #expect(NextSocketCloseReadout.title(alreadyClosed: false, watched: false, onWatchThread: false, note: "") == "Now")
        #expect(NextSocketCloseReadout.title(alreadyClosed: false, watched: false, onWatchThread: false, note: " lid ") == "Now lid")
        #expect(NextSocketCloseReadout.title(alreadyClosed: false, watched: false, onWatchThread: false, note: "\u{000B}") == "Now \u{000B}")
        #expect(NextSocketCloseReadout.title(alreadyClosed: false, watched: false, onWatchThread: false, note: "\n\u{200B}\r") == "Now \u{200B}")
        #expect(PeerSigning.nextSocketCloseReadout(alreadyClosed: false, watched: false, onWatchThread: false, note: "\u{000B}lid") == "Now \u{000B}lid")
        let spoken = PeerSigning.nextSocketCloseReadout(alreadyClosed: false, watched: false, onWatchThread: false, note: "")
        #expect(spoken == "Now")
        #expect(!spoken.contains("/tmp"))
        #expect(!spoken.contains("pid"))
    }

    @Test func theWatchThreadClosesNowAfterPoll() {
        #expect(NextSocketCloseReadout.title(alreadyClosed: false, watched: true, onWatchThread: true, note: "") == "Now")
        #expect(NextSocketCloseReadout.title(alreadyClosed: false, watched: true, onWatchThread: true, note: " \t\n\r\u{00A0}") == "Now")
        #expect(NextSocketCloseReadout.title(alreadyClosed: false, watched: true, onWatchThread: true, note: "\u{3000}") == "Now \u{3000}")
        #expect(NextSocketCloseReadout.title(alreadyClosed: false, watched: true, onWatchThread: true, note: "\u{00A0}\u{3000}\u{00A0}") == "Now \u{3000}")
        #expect(PeerSigning.nextSocketCloseReadout(alreadyClosed: false, watched: true, onWatchThread: true, note: "\u{3000}lid") == "Now \u{3000}lid")
        let spoken = PeerSigning.nextSocketCloseReadout(alreadyClosed: false, watched: true, onWatchThread: true, note: "")
        #expect(spoken == "Now")
        #expect(!spoken.contains("sock"))
        #expect(!spoken.contains("4242"))
    }
}
