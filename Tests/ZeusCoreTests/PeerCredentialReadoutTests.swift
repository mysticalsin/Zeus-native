import Testing
@testable import ZeusCore

@Suite("Peer credential readout")
struct PeerCredentialReadoutTests {
    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(PeerCredentialReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(PeerCredentialReadout.blankScalars.count == 5)
        #expect(PeerCredentialReadout.blankScalars.contains(" "))
        #expect(PeerCredentialReadout.blankScalars.contains("\t"))
        #expect(PeerCredentialReadout.blankScalars.contains("\n"))
        #expect(PeerCredentialReadout.blankScalars.contains("\r"))
        #expect(PeerCredentialReadout.blankScalars.contains("\u{00A0}"))
        #expect(!PeerCredentialReadout.blankScalars.contains("\u{200B}"))
        #expect(!PeerCredentialReadout.blankScalars.contains("\u{000B}"))
        #expect(!PeerCredentialReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(PeerCredentialReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(PeerCredentialReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(PeerCredentialReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(PeerCredentialReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(PeerCredentialReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(PeerCredentialReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(PeerCredentialReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(PeerCredentialReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(PeerCredentialReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(PeerCredentialReadout.trimmedNote("a\nb") == "a\nb")
        #expect(PeerCredentialReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(PeerCredentialReadout.trimmedNote("") == "")
        #expect(PeerCredentialReadout.trimmedNote(" lid ") == "lid")
        #expect(PeerCredentialReadout.trimmedNote("\u{00A0}lid\u{00A0}") == "lid")
    }

    @Test func aMissingPeerSaysUnavailableAndTheUidIsNotSpoken() {
        let spoken = PeerCredentialReadout.title(policy: .sameUser, ownUID: 501, peer: nil, note: "")
        #expect(spoken == "Unavailable")
        #expect(!spoken.contains("501"))
        #expect(PeerCheck.credentialReadout(.sameUser, ownUID: 501, peer: nil) == "Unavailable")
        #expect(PeerCheck.decide(.sameUser, ownUID: 501, peer: nil) == .deny("peer credentials unavailable"))
        #expect(PeerCredentialReadout.title(policy: .sameUserExecutable(["Zeus"]), ownUID: 501, peer: nil, note: " lid ") == "Unavailable lid")
        #expect(PeerCredentialReadout.title(policy: .sameUser, ownUID: 501, peer: nil, note: " \u{200B} ") == "Unavailable \u{200B}")
    }

    @Test func aDifferentUserSaysOwnerAndTheUidIsNotSpoken() {
        let peer = PeerIdentity(uid: 999, executablePath: "/usr/local/bin/Zeus")
        let spoken = PeerCredentialReadout.title(policy: .sameUser, ownUID: 501, peer: peer, note: "")
        #expect(spoken == "Owner")
        #expect(!spoken.contains("999"))
        #expect(!spoken.contains("501"))
        #expect(!spoken.contains("Zeus"))
        #expect(!spoken.contains("usr"))
        #expect(PeerCheck.credentialReadout(.sameUserExecutable(["Zeus"]), ownUID: 501, peer: peer, note: "\u{00A0}lid\u{00A0}") == "Owner lid")
        if case .deny(let reason) = PeerCheck.decide(.sameUser, ownUID: 501, peer: peer) {
            #expect(reason.contains("999"))
        } else {
            Issue.record("the uid check still refuses")
        }
        #expect(PeerCredentialReadout.title(policy: .sameUser, ownUID: 501, peer: peer, note: "\t\u{200B}\n") == "Owner \u{200B}")
    }

    @Test func anUnlistedProgramSaysTheReasonAndTheNameIsNotSpoken() {
        let missing = PeerIdentity(uid: 501, executablePath: nil)
        let empty = PeerIdentity(uid: 501, executablePath: "")
        #expect(PeerCredentialReadout.title(policy: .sameUserExecutable(["Zeus"]), ownUID: 501, peer: missing, note: "") == "Unknown")
        #expect(PeerCredentialReadout.title(policy: .sameUserExecutable(["Zeus"]), ownUID: 501, peer: empty, note: " lid ") == "Unknown lid")
        let other = PeerIdentity(uid: 501, executablePath: "/opt/bin/OtherApp")
        let named = PeerCredentialReadout.title(policy: .sameUserExecutable(["Zeus"]), ownUID: 501, peer: other, note: "")
        #expect(named == "Name")
        #expect(!named.contains("OtherApp"))
        #expect(!named.contains("Zeus"))
        #expect(!named.contains("opt"))
        #expect(!named.contains("501"))
        #expect(PeerCheck.credentialReadout(.sameUserExecutable(["Zeus"]), ownUID: 501, peer: other, note: "\n\u{200B}\r") == "Name \u{200B}")
        if case .deny(let reason) = PeerCheck.decide(.sameUserExecutable(["Zeus"]), ownUID: 501, peer: other) {
            #expect(reason.contains("OtherApp"))
        } else {
            Issue.record("the name check still refuses")
        }
        let allowed = PeerIdentity(uid: 501, executablePath: "/Applications/Zeus.app/Contents/MacOS/Zeus")
        let quiet = PeerCredentialReadout.title(policy: .sameUserExecutable(["Zeus"]), ownUID: 501, peer: allowed, note: "Secret Buds")
        #expect(quiet == "")
        #expect(!quiet.contains("Secret"))
        #expect(!quiet.contains("Zeus"))
        #expect(PeerCheck.decide(.sameUserExecutable(["Zeus"]), ownUID: 501, peer: allowed) == .allow)
        let sameUser = PeerCredentialReadout.title(policy: .sameUser, ownUID: 501, peer: other, note: "\u{3000}lid")
        #expect(sameUser == "")
        #expect(!sameUser.contains("OtherApp"))
        #expect(!sameUser.contains("\u{3000}"))
    }
}
