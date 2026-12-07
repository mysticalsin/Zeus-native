import Testing
@testable import ZeusCore

@Suite struct WalkthroughRevisionTests {
    private var tour: Walkthrough {
        Walkthrough(title: "Fixture", steps: [.init(say: "First"), .init(say: "Second"), .init(say: "Third")])
    }

    @Test func doubleClickOnlyAdvancesItsOriginalStepOnce() {
        var session = WalkthroughSession(tour)
        let click = session.revision
        let first = session.next(ifRevision: click)
        let duplicate = session.next(ifRevision: click)
        #expect(first)
        #expect(!duplicate)
        #expect(session.index == 1)
    }

    @Test func lateClickCannotAdvanceAReplacementTourAtTheSameIndex() {
        let old = WalkthroughSession(tour)
        var replacement = WalkthroughSession(tour)
        let advanced = replacement.next(ifRevision: old.revision)
        #expect(!advanced)
        #expect(replacement.index == 0)
    }

    @Test func goingBackDoesNotRevalidateAnOldTimer() {
        var session = WalkthroughSession(tour)
        let timer = session.revision
        session.next()
        session.back()
        #expect(session.index == 0)
        let advanced = session.next(ifRevision: timer)
        #expect(!advanced)
    }

    @Test func aMissingControlIsSpokenAndShown() {
        let step = Walkthrough.Step(say: "Click File", targetLabel: "File", waitForClick: true)
        let session = WalkthroughSession(Walkthrough(title: "Share", steps: [step]))
        let missing = step.cue(progress: session.progress, found: false)
        #expect(missing.bolt == "Not found")
        #expect(missing.spoken == "Step 1 of 1. Click File I couldn't find that on screen. Say next to continue, or press Escape to stop.")
        let found = step.cue(progress: session.progress, found: true)
        #expect(found.bolt == nil)
        #expect(found.spoken == "Step 1 of 1. Click File")
        let told = Walkthrough.Step(say: "Now look", waitForClick: false)
        #expect(told.cue(progress: session.progress, found: false).bolt == nil)
    }

    @Test func aMissingControlDoesNotHoldTheTour() {
        let named = Walkthrough.Step(say: "Click File", targetLabel: "File", waitForClick: true)
        let pointed = Walkthrough.Step(say: "Click here", target: PointTarget(x: 10, y: 20), waitForClick: true)
        let told = Walkthrough.Step(say: "Now look", waitForClick: false)
        #expect(!named.holdsForClick(found: false))
        #expect(named.holdsForClick(found: true))
        #expect(pointed.holdsForClick(found: true))
        #expect(!told.holdsForClick(found: true))
    }

    @Test func aClickOnTheOtherDisplayDoesNotAdvance() {
        let payload: [String: JSONValue] = [
            "title": .string("Share"),
            "steps": .array([
                .object([
                    "say": .string("Click Share"),
                    "target": .string("Share"),
                    "wait": .bool(true),
                    "screen": .number(2),
                ]),
                .object([
                    "say": .string("Then save"),
                    "x": .number(12),
                    "y": .number(8),
                    "screen": .number(1),
                ]),
            ]),
        ]
        guard let tour = Walkthrough.parse(payload) else {
            Issue.record("tour did not parse")
            return
        }
        #expect(tour.steps[0].screen == 2)
        #expect(tour.steps[0].target == nil)
        #expect(tour.steps[0].targetLabel == "Share")
        #expect(tour.steps[1].screen == 1)
        #expect(tour.steps[1].target?.screen == 1)
        #expect(!WalkthroughDisplayAdvance.admits(clickDisplay: 1, stepDisplay: tour.steps[0].screen))
        #expect(WalkthroughDisplayAdvance.admits(clickDisplay: 2, stepDisplay: tour.steps[0].screen))
        #expect(WalkthroughDisplayAdvance.admits(clickDisplay: nil, stepDisplay: nil))
        let main = WalkthroughDisplay(id: 1, minX: 0, minY: 0, width: 1440, height: 900)
        let side = WalkthroughDisplay(id: 2, minX: 1440, minY: 0, width: 1440, height: 900)
        let displays = [main, side]
        #expect(WalkthroughDisplayAdvance.displayID(x: 1600, y: 400, among: displays) == 2)
        #expect(WalkthroughDisplayAdvance.displayID(x: 1440, y: 10, among: displays) == 2)
        #expect(WalkthroughDisplayAdvance.displayID(x: 1439.9, y: 10, among: displays) == 1)
        #expect(!WalkthroughDisplayAdvance.admits(x: 160, y: 400, stepDisplay: 2, among: displays))
        #expect(WalkthroughDisplayAdvance.admits(x: 1600, y: 400, stepDisplay: 2, among: displays))
        #expect(WalkthroughDisplayAdvance.displayID(x: .nan, y: 10, among: displays) == nil)
        let matches = [
            WalkthroughLabelMatch(displayID: 1, exact: true),
            WalkthroughLabelMatch(displayID: 2, exact: false),
            WalkthroughLabelMatch(displayID: 2, exact: true),
        ]
        #expect(WalkthroughDisplayAdvance.chosenIndex(matches, namedDisplay: 2) == 2)
        #expect(WalkthroughDisplayAdvance.chosenIndex(matches, namedDisplay: 1) == 0)
        #expect(WalkthroughDisplayAdvance.chosenIndex([WalkthroughLabelMatch(displayID: 1, exact: true)], namedDisplay: 2) == nil)
        let twins = [
            WalkthroughLabelMatch(displayID: 1, exact: true),
            WalkthroughLabelMatch(displayID: 2, exact: true),
        ]
        #expect(WalkthroughDisplayAdvance.chosenIndex(twins, namedDisplay: nil) == nil)
        #expect(WalkthroughDisplayAdvance.chosenIndex(twins, namedDisplay: 2) == 1)
    }

    @Test func aStepStaysOnItsDisplayAndAccessibilityActivationAdvancesOnce() {
        let payload: [String: JSONValue] = [
            "title": .string("Share"),
            "steps": .array([
                .object([
                    "say": .string("Click Share"),
                    "target": .string("Share"),
                    "screen": .number(2),
                    "wait": .bool(true),
                ]),
            ]),
        ]
        let parsed = Walkthrough.parse(payload)
        #expect(parsed?.steps.first?.screen == 2)
        #expect(parsed?.steps.first?.target == nil)
        #expect(parsed?.steps.first?.targetLabel == "Share")
        #expect(WalkthroughStepDisplay.named(2, displayCount: 2) == 2)
        #expect(WalkthroughStepDisplay.named(3, displayCount: 2) == nil)
        #expect(WalkthroughStepDisplay.named(nil, displayCount: 2) == nil)
        let frames = [
            WalkthroughStepDisplay.Frame(id: 1, minX: 0, minY: 0, maxX: 1920, maxY: 1080),
            WalkthroughStepDisplay.Frame(id: 2, minX: 1920, minY: 0, maxX: 3840, maxY: 1080),
        ]
        #expect(WalkthroughStepDisplay.owner(x: 100, y: 100, among: frames) == 1)
        #expect(WalkthroughStepDisplay.owner(x: 2000, y: 100, among: frames) == 2)
        #expect(WalkthroughStepDisplay.owner(x: 1920, y: 100, among: frames) == 2)
        #expect(WalkthroughStepDisplay.owner(x: 3840, y: 100, among: frames) == 2)
        #expect(!WalkthroughStepDisplay.shows(
            windowMinX: 0, windowMinY: 0, windowMaxX: 1920, windowMaxY: 1080,
            stepMinX: 1920, stepMinY: 0, stepMaxX: 3840, stepMaxY: 1080))
        #expect(WalkthroughStepDisplay.shows(
            windowMinX: 1920, windowMinY: 0, windowMaxX: 3840, windowMaxY: 1080,
            stepMinX: 1920, stepMinY: 0, stepMaxX: 3840, stepMaxY: 1080))

        var session = WalkthroughSession(Walkthrough(title: "Share", steps: [
            .init(say: "Click Share", targetLabel: "Share", waitForClick: true, screen: 2),
            .init(say: "Send it"),
        ]))
        let revision = session.revision
        #expect(WalkthroughAccessibilityAdvance.accepts(
            display: 2, label: " share ", stepDisplay: 2, stepLabel: "Share",
            revision: revision, currentRevision: session.revision, alreadyAdvancing: false))
        #expect(!WalkthroughAccessibilityAdvance.accepts(
            display: 1, label: "Share", stepDisplay: 2, stepLabel: "Share",
            revision: revision, currentRevision: revision, alreadyAdvancing: false))
        #expect(!WalkthroughAccessibilityAdvance.accepts(
            display: 2, label: "Save", stepDisplay: 2, stepLabel: "Share",
            revision: revision, currentRevision: revision, alreadyAdvancing: false))
        #expect(!WalkthroughAccessibilityAdvance.accepts(
            display: 2, label: "Share", stepDisplay: 2, stepLabel: "Share",
            revision: revision, currentRevision: revision, alreadyAdvancing: true))
        let advanced = session.next(ifRevision: revision)
        #expect(advanced)
        #expect(session.index == 1)
        #expect(!WalkthroughAccessibilityAdvance.accepts(
            display: 2, label: "Share", stepDisplay: 2, stepLabel: "Share",
            revision: revision, currentRevision: session.revision, alreadyAdvancing: false))
        let again = session.next(ifRevision: revision)
        #expect(!again)
        #expect(session.index == 1)
    }

    @Test func stoppedAndEmptyToursCannotAdvance() {
        var session = WalkthroughSession(tour)
        let timer = session.revision
        session.cancel()
        let advanced = session.next(ifRevision: timer)
        #expect(!advanced)
        var empty = WalkthroughSession(Walkthrough(title: "Empty", steps: []))
        #expect(empty.current == nil)
        let emptyAdvanced = empty.next(ifRevision: empty.revision)
        #expect(!emptyAdvanced)
    }
}
