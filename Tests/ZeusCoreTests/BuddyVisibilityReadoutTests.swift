import Foundation
import Testing
@testable import ZeusCore

@Suite("Buddy visibility readout")
struct BuddyVisibilityReadoutTests {
    private let now = Date(timeIntervalSince1970: 1_700_000_000)

    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(BuddyVisibilityReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(BuddyVisibilityReadout.blankScalars.count == 5)
        #expect(BuddyVisibilityReadout.blankScalars.contains(" "))
        #expect(BuddyVisibilityReadout.blankScalars.contains("\t"))
        #expect(BuddyVisibilityReadout.blankScalars.contains("\n"))
        #expect(BuddyVisibilityReadout.blankScalars.contains("\r"))
        #expect(BuddyVisibilityReadout.blankScalars.contains("\u{00A0}"))
        #expect(!BuddyVisibilityReadout.blankScalars.contains("\u{200B}"))
        #expect(!BuddyVisibilityReadout.blankScalars.contains("\u{000B}"))
        #expect(!BuddyVisibilityReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(BuddyVisibilityReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(BuddyVisibilityReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(BuddyVisibilityReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(BuddyVisibilityReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(BuddyVisibilityReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(BuddyVisibilityReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(BuddyVisibilityReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(BuddyVisibilityReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(BuddyVisibilityReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(BuddyVisibilityReadout.trimmedNote("a\nb") == "a\nb")
        #expect(BuddyVisibilityReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(BuddyVisibilityReadout.trimmedNote("") == "")
        #expect(BuddyVisibilityReadout.trimmedNote(" room ") == "room")
        #expect(BuddyVisibilityReadout.trimmedNote("\u{00A0}room\u{00A0}") == "room")
    }

    @Test func aNeverPolicyStaysQuietAndTheAppNameIsNotRead() {
        #expect(BuddyVisibilityReadout.title(policy: .never, called: true, lingering: true, note: "Secret App") == "")
        #expect(BuddyVisibilityReadout.title(policy: .never, called: false, lingering: false, note: "\u{200B}") == "")
        var hidden = BuddyVisibility(policy: .never)
        #expect(hidden.visibilityReadout(at: now, note: "Secret App") == "")
        #expect(hidden.isVisible(at: now) == false)
        let shown = BuddyVisibilityReadout.title(policy: .always, called: false, lingering: false, note: "")
        #expect(shown == "Always")
        #expect(!shown.contains("Secret"))
        #expect(BuddyVisibility(policy: .always).isVisible(at: now) == true)
    }

    @Test func alwaysSpeaksAlwaysAndANoteKeepsTheThreeScalars() {
        #expect(BuddyVisibilityReadout.title(policy: .always, called: true, lingering: true, note: " \t\n\r\u{00A0}") == "Always")
        #expect(BuddyVisibilityReadout.title(policy: .always, called: false, lingering: false, note: " room ") == "Always room")
        #expect(BuddyVisibilityReadout.title(policy: .always, called: true, lingering: true, note: "\u{200B}") == "Always \u{200B}")
        #expect(BuddyVisibilityReadout.title(policy: .always, called: false, lingering: false, note: " \u{200B} ") == "Always \u{200B}")
        let always = BuddyVisibility(policy: .always)
        #expect(always.visibilityReadout(at: now, note: "\t\u{200B}\n") == "Always \u{200B}")
        #expect(always.isVisible(at: now) == true)
    }

    @Test func aCallSpeaksCall() {
        #expect(BuddyVisibilityReadout.title(policy: .onCall, called: true, lingering: true, note: "") == "Call")
        #expect(BuddyVisibilityReadout.title(policy: .onCall, called: true, lingering: false, note: "room") == "Call room")
        #expect(BuddyVisibilityReadout.title(policy: .onCall, called: true, lingering: false, note: "\u{000B}") == "Call \u{000B}")
        #expect(BuddyVisibilityReadout.title(policy: .onCall, called: true, lingering: true, note: "\n\u{200B}\r") == "Call \u{200B}")
        var buddy = BuddyVisibility(policy: .onCall)
        buddy.begin(.call)
        #expect(buddy.visibilityReadout(at: now, note: "\u{000B}room") == "Call \u{000B}room")
        #expect(buddy.isVisible(at: now) == true)
    }

    @Test func aLingerSpeaksLingerAndAnIdleCallSpeaksHidden() {
        #expect(BuddyVisibilityReadout.title(policy: .onCall, called: false, lingering: true, note: "") == "Linger")
        #expect(BuddyVisibilityReadout.title(policy: .onCall, called: false, lingering: true, note: " \t\n\r\u{00A0}") == "Linger")
        #expect(BuddyVisibilityReadout.title(policy: .onCall, called: false, lingering: true, note: "\u{3000}") == "Linger \u{3000}")
        #expect(BuddyVisibilityReadout.title(policy: .onCall, called: false, lingering: true, note: "\u{00A0}\u{3000}\u{00A0}") == "Linger \u{3000}")
        var buddy = BuddyVisibility(policy: .onCall)
        buddy.begin(.turn)
        buddy.end(.turn, at: now)
        let during = now.addingTimeInterval(1)
        #expect(buddy.visibilityReadout(at: during, note: "\u{3000}room") == "Linger \u{3000}room")
        #expect(buddy.isVisible(at: during) == true)
        #expect(BuddyVisibilityReadout.title(policy: .onCall, called: false, lingering: false, note: "") == "Hidden")
        #expect(BuddyVisibilityReadout.title(policy: .onCall, called: false, lingering: false, note: "\u{200B}") == "Hidden \u{200B}")
        let after = now.addingTimeInterval(BuddyVisibility.linger)
        #expect(buddy.visibilityReadout(at: after, note: "") == "Hidden")
        #expect(buddy.isVisible(at: after) == false)
    }
}
