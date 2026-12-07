import Testing
@testable import ZeusCore

@Suite struct WalkthroughAXVerifiedAdvanceTests {
    private func ground(displayID: Int = 1, revision: Int = 4) -> WalkthroughAXVerifiedAdvance.Ground {
        WalkthroughAXVerifiedAdvance.Ground(
            label: "Share", role: "AXButton", windowID: "Notes", captureRevision: revision, displayID: displayID)
    }

    private func read(displayID: Int = 1, revision: Int = 5, label: String = "Share", role: String = "AXButton",
                      windowID: String = "Notes", enabled: Bool = true, secure: Bool = false,
                      exact: Bool = true) -> WalkthroughAXVerifiedAdvance.Read {
        WalkthroughAXVerifiedAdvance.Read(
            label: label, role: role, windowID: windowID, captureRevision: revision, displayID: displayID,
            enabled: enabled, secure: secure, exact: exact)
    }

    @Test func aFreshReadOnTheSameDisplayAdmitsTheStep() {
        let verdict = WalkthroughAXVerifiedAdvance.decide(
            ground: ground(), reads: [read()], clickDisplay: 1, displaysPresent: [1, 2])
        #expect(verdict == .advance)
    }

    @Test func aReadOnAnotherDisplayDoesNotAdmitTheStep() {
        let clickedThere = WalkthroughAXVerifiedAdvance.decide(
            ground: ground(), reads: [read()], clickDisplay: 2, displaysPresent: [1, 2])
        #expect(clickedThere == .stay(WalkthroughAXVerifiedAdvance.otherDisplay))
        let namedThere = WalkthroughAXVerifiedAdvance.decide(
            ground: ground(), reads: [read(displayID: 2)], clickDisplay: 1, displaysPresent: [1, 2])
        #expect(namedThere == .stay(WalkthroughAXVerifiedAdvance.controlElsewhere))
        let both = WalkthroughAXVerifiedAdvance.decide(
            ground: ground(displayID: 2), reads: [read(displayID: 1), read(displayID: 2)],
            clickDisplay: 2, displaysPresent: [1, 2])
        #expect(both == .advance)
    }

    @Test func aDwellPointerOrSpeechEstimateIsNotARead() {
        for kind in [WalkthroughAXVerifiedAdvance.NonRead.pointerOnly, .dwellElapsed, .speechEstimateElapsed] {
            let verdict = WalkthroughAXVerifiedAdvance.refuse(kind)
            #expect(verdict == .stay(WalkthroughAXVerifiedAdvance.noRead))
        }
    }

    @Test func aMissingDisplayDoesNotAdmitTheStep() {
        let gone = WalkthroughAXVerifiedAdvance.decide(
            ground: ground(displayID: 2), reads: [read(displayID: 2)], clickDisplay: 2, displaysPresent: [1])
        #expect(gone == .stay(WalkthroughAXVerifiedAdvance.displayGone))
        let offscreen = WalkthroughAXVerifiedAdvance.decide(
            ground: ground(), reads: [read()], clickDisplay: nil, displaysPresent: [1])
        #expect(offscreen == .stay(WalkthroughAXVerifiedAdvance.clickNotOnADisplay))
    }

    @Test func twoControlsOrAHiddenFieldOrAStaleReadDoNotAdmitTheStep() {
        let two = WalkthroughAXVerifiedAdvance.decide(
            ground: ground(), reads: [read(), read()], clickDisplay: 1, displaysPresent: [1])
        #expect(two == .stay(WalkthroughAXVerifiedAdvance.ambiguous))
        let hidden = WalkthroughAXVerifiedAdvance.decide(
            ground: ground(), reads: [read(secure: true)], clickDisplay: 1, displaysPresent: [1])
        #expect(hidden == .stay(WalkthroughAXVerifiedAdvance.hidden))
        let stale = WalkthroughAXVerifiedAdvance.decide(
            ground: ground(revision: 5), reads: [read(revision: 5)], clickDisplay: 1, displaysPresent: [1])
        #expect(stale == .stay(WalkthroughAXVerifiedAdvance.stale))
        let partial = WalkthroughAXVerifiedAdvance.decide(
            ground: ground(), reads: [read(exact: false)], clickDisplay: 1, displaysPresent: [1])
        #expect(partial == .stay(WalkthroughAXVerifiedAdvance.noRead))
        let moved = WalkthroughAXVerifiedAdvance.decide(
            ground: ground(), reads: [read(windowID: "Mail")], clickDisplay: 1, displaysPresent: [1])
        #expect(moved == .stay(WalkthroughAXVerifiedAdvance.windowChanged))
    }

    @Test func decideIsPermutationInvariantAndFailsClosedOnEveryMissingRequirement() {
        func permutations<T>(_ items: [T]) -> [[T]] {
            guard items.count > 1 else { return [items] }
            var out: [[T]] = []
            for i in items.indices {
                var rest = items
                let picked = rest.remove(at: i)
                for tail in permutations(rest) {
                    out.append([picked] + tail)
                }
            }
            return out
        }

        let targetGround = ground(displayID: 1, revision: 4)
        let valid = read(displayID: 1, revision: 5, label: "  share  ", role: "AXButton", windowID: "Notes", enabled: true, secure: false, exact: true)
        let otherDisplay = read(displayID: 2, revision: 6, label: "Share")
        let staleRead = read(displayID: 1, revision: 4, label: "Share")
        let wrongRole = read(displayID: 1, revision: 6, label: "Share", role: "AXStaticText")
        let secureRead = read(displayID: 1, revision: 6, label: "Share", secure: true)
        let disabledRead = read(displayID: 1, revision: 6, label: "Share", enabled: false)

        // All 24 permutations of mixed sets produce identical verdicts.
        let suites: [([WalkthroughAXVerifiedAdvance.Read], WalkthroughAXVerifiedAdvance.Verdict)] = [
            ([valid, otherDisplay, staleRead, wrongRole], .advance),
            ([valid, valid, otherDisplay, staleRead], .stay(WalkthroughAXVerifiedAdvance.ambiguous)),
            ([secureRead, staleRead, otherDisplay, disabledRead], .stay(WalkthroughAXVerifiedAdvance.hidden)),
            ([otherDisplay, disabledRead, wrongRole], .stay(WalkthroughAXVerifiedAdvance.controlElsewhere)),
        ]
        for (reads, expected) in suites {
            for perm in permutations(reads) {
                let got = WalkthroughAXVerifiedAdvance.decide(
                    ground: targetGround, reads: perm, clickDisplay: 1, displaysPresent: [1, 2])
                #expect(got == expected)
            }
        }

        // Single-predicate fail-closed check: violating ANY required predicate prevents .advance.
        let failingReads: [WalkthroughAXVerifiedAdvance.Read] = [
            read(displayID: 2),
            read(revision: 4),
            read(revision: 0),
            read(label: ""),
            read(label: "   "),
            read(label: "Share\nNow"),
            read(label: "Other"),
            read(role: "AXMenuItem"),
            read(windowID: "Safari"),
            read(enabled: false),
            read(secure: true),
            read(exact: false),
        ]
        for bad in failingReads {
            let verdict = WalkthroughAXVerifiedAdvance.decide(
                ground: targetGround, reads: [bad], clickDisplay: 1, displaysPresent: [1, 2])
            #expect(verdict != .advance, "failing read must not advance: \(bad)")
        }
        // Blank or multiline ground labels must fail closed even when matching a read.
        for badLabel in ["", "  ", "Share\nNow"] {
            let badGround = WalkthroughAXVerifiedAdvance.Ground(
                label: badLabel, role: "AXButton", windowID: "Notes", captureRevision: 4, displayID: 1)
            let matching = read(label: badLabel)
            #expect(WalkthroughAXVerifiedAdvance.decide(
                ground: badGround, reads: [matching], clickDisplay: 1, displaysPresent: [1]) != .advance)
        }
    }
}
