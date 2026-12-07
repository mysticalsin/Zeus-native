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
}
