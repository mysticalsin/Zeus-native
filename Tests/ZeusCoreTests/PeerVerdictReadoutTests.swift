import Testing
@testable import ZeusCore

@Suite("Peer verdict readout")
struct PeerVerdictReadoutTests {
    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(PeerVerdictReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(PeerVerdictReadout.blankScalars.count == 5)
        #expect(PeerVerdictReadout.blankScalars.contains(" "))
        #expect(PeerVerdictReadout.blankScalars.contains("\t"))
        #expect(PeerVerdictReadout.blankScalars.contains("\n"))
        #expect(PeerVerdictReadout.blankScalars.contains("\r"))
        #expect(PeerVerdictReadout.blankScalars.contains("\u{00A0}"))
        #expect(!PeerVerdictReadout.blankScalars.contains("\u{200B}"))
        #expect(!PeerVerdictReadout.blankScalars.contains("\u{000B}"))
        #expect(!PeerVerdictReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(PeerVerdictReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(PeerVerdictReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(PeerVerdictReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(PeerVerdictReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(PeerVerdictReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(PeerVerdictReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(PeerVerdictReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(PeerVerdictReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(PeerVerdictReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(PeerVerdictReadout.trimmedNote("a\nb") == "a\nb")
        #expect(PeerVerdictReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(PeerVerdictReadout.trimmedNote("") == "")
        #expect(PeerVerdictReadout.trimmedNote(" lid ") == "lid")
        #expect(PeerVerdictReadout.trimmedNote("\u{00A0}lid\u{00A0}") == "lid")
    }

    @Test func anAllowanceSaysThisAppAndThePathIsNotRead() {
        #expect(PeerVerdictReadout.title(.allow, note: "") == "This app")
        #expect(PeerBinaryRule.verdictReadout(.allow) == "This app")
        #expect(PeerBinaryRule.verdictReadout(.allow, note: " \t\n\r\u{00A0}") == "This app")
        let allowed = PeerVerdictReadout.title(.allow, note: "")
        #expect(!allowed.contains("/tmp"))
        #expect(!allowed.contains("secret"))
        #expect(PeerVerdictReadout.title(.allow, note: "\u{200B}") == "This app \u{200B}")
        #expect(PeerBinaryRule.verdictReadout(.allow, note: " \u{200B} ") == "This app \u{200B}")
        #expect(PeerVerdictReadout.title(.allow, note: "\t\u{200B}\n") == "This app \u{200B}")
        #expect(PeerVerdictReadout.title(.allow, note: "\u{000B}") == "This app \u{000B}")
        #expect(PeerBinaryRule.verdictReadout(.allow, note: "\u{000B}lid") == "This app \u{000B}lid")
    }

    @Test func aRefusalDoesNotSpeakThePathOrTheReason() {
        let path = "/tmp/secret-peer-binary"
        let reason = "peer executable \(path) is not this app's program"
        let refused = PeerVerdict.deny(reason)
        #expect(PeerVerdictReadout.title(refused, note: "") == "Not this app")
        #expect(PeerBinaryRule.verdictReadout(refused) == "Not this app")
        #expect(PeerVerdictReadout.title(refused, note: " \t\n\r\u{00A0}") == "Not this app")
        #expect(!PeerVerdictReadout.title(refused, note: "").contains(path))
        #expect(!PeerVerdictReadout.title(refused, note: "").contains("secret"))
        #expect(!PeerVerdictReadout.title(refused, note: "lid").contains("secret"))
        #expect(PeerVerdictReadout.title(refused, note: "lid") == "Not this app lid")
        #expect(PeerBinaryRule.verdictReadout(refused, note: " \tlid\n") == "Not this app lid")
    }

    @Test func aRefusalKeepsTheThreeScalars() {
        let path = "/tmp/secret-peer-binary"
        let refused = PeerVerdict.deny("peer executable \(path)")
        #expect(PeerVerdictReadout.title(refused, note: "\u{200B}") == "Not this app \u{200B}")
        #expect(PeerBinaryRule.verdictReadout(refused, note: " \u{200B} ") == "Not this app \u{200B}")
        #expect(PeerVerdictReadout.title(refused, note: "\n\u{200B}\r") == "Not this app \u{200B}")
        #expect(PeerVerdictReadout.title(refused, note: "\u{3000}") == "Not this app \u{3000}")
        #expect(PeerBinaryRule.verdictReadout(refused, note: "\u{00A0}\u{3000}\u{00A0}") == "Not this app \u{3000}")
        #expect(PeerVerdictReadout.title(refused, note: "\u{3000}lid") == "Not this app \u{3000}lid")
        #expect(PeerBinaryRule.verdictReadout(refused, note: "\n\u{200B}\n") == "Not this app \u{200B}")
        let spoken = PeerVerdictReadout.title(refused, note: "\u{200B}")
        #expect(!spoken.contains(path))
        #expect(!spoken.contains("secret"))
    }
}
