import Foundation
import Testing
import ZeusCore

/// L3 (input seam and actions), the pure half: typing chunks, the drag action, the input policy, the
/// takeover classifier, the Escape tracker and the control-guard cases. Everything here is values in, values out.
@Suite("Desktop input seam, portable core")
struct DesktopInputSeamCoreTests {
    // MARK: Unicode chunking

    private func utf16Units(_ text: String) -> Int { text.utf16.count }

    private func expectWholeGraphemes(_ chunks: [String], of text: String, sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(chunks.joined() == text, "chunks must rejoin to the original", sourceLocation: sourceLocation)
        #expect(chunks.allSatisfy { utf16Units($0) <= DesktopTextChunker.maxUnits }, "a chunk is over \(DesktopTextChunker.maxUnits) UTF-16 units", sourceLocation: sourceLocation)
        #expect(chunks.allSatisfy { !$0.isEmpty }, sourceLocation: sourceLocation)
        // Each chunk is itself made of whole extended grapheme clusters: counting characters per chunk and
        // summing gives the same total as counting them in the whole text. A split cluster would change that.
        #expect(chunks.reduce(0) { $0 + $1.count } == text.count, "a grapheme cluster was split", sourceLocation: sourceLocation)
        // And no chunk begins with a bare combining mark or a joiner.
        for chunk in chunks {
            if let first = chunk.unicodeScalars.first {
                #expect(first.properties.generalCategory != .nonspacingMark, sourceLocation: sourceLocation)
                #expect(first != "\u{200D}", sourceLocation: sourceLocation)
            }
        }
    }

    @Test func chunksPlainTextAtTwentyUnitsOrFewer() throws {
        let text = String(repeating: "synthetic note ", count: 6)
        let chunks = try #require(DesktopTextChunker.chunks(text))
        expectWholeGraphemes(chunks, of: text)
        #expect(chunks.first.map(utf16Units) == 20)
    }

    @Test func neverSplitsFamilyEmojiOrFlags() throws {
        let family = "\u{1F468}\u{200D}\u{1F469}\u{200D}\u{1F467}\u{200D}\u{1F466}" // 11 UTF-16 units
        let flag = "\u{1F1E8}\u{1F1E6}" // two regional indicators, 4 units
        let text = String(repeating: family + flag + "x", count: 5)
        let chunks = try #require(DesktopTextChunker.chunks(text))
        expectWholeGraphemes(chunks, of: text)
    }

    @Test func neverSplitsACombiningMarkFromItsBase() throws {
        let text = String(repeating: "e\u{0301}", count: 15) + "a\u{0308}\u{0323}" // 30 units of e-acute, then a stacked cluster
        let chunks = try #require(DesktopTextChunker.chunks(text))
        expectWholeGraphemes(chunks, of: text)
    }

    @Test func chunksCJKAndSurrogatePairsOnBoundaries() throws {
        let cjk = String(repeating: "\u{6F22}", count: 25)
        let cjkChunks = try #require(DesktopTextChunker.chunks(cjk))
        expectWholeGraphemes(cjkChunks, of: cjk)
        #expect(cjkChunks.map(utf16Units) == [20, 5])

        let rare = String(repeating: "\u{20BB7}", count: 12) // supplementary plane: 2 units each, 24 in all
        let rareChunks = try #require(DesktopTextChunker.chunks(rare))
        expectWholeGraphemes(rareChunks, of: rare)
        #expect(rareChunks.map(utf16Units) == [20, 4])
        for chunk in rareChunks {
            #expect(String(decoding: Array(chunk.utf16), as: UTF16.self) == chunk, "a surrogate pair was cut in two")
        }
    }

    @Test func emptyTextHasNoChunksAndAnOversizedClusterIsRefused() {
        #expect(DesktopTextChunker.chunks("") == [])
        let stacked = "a" + String(repeating: "\u{0301}", count: 25) // one cluster of 26 units
        #expect(DesktopTextChunker.chunks(stacked) == nil)
        #expect(throws: DesktopActionValidationError.invalidText) {
            _ = try DesktopActionValidator.validate([DesktopActionStep(action: .type, text: stacked)])
        }
    }

    // MARK: Drag action

    @Test func dragValidatesBothEndsAndDescribesItselfForReview() throws {
        let valid = try DesktopActionValidator.validate([
            DesktopActionStep(action: .drag, x: 100, y: 200, x2: 600, y2: 200),
        ])
        #expect(valid.first?.action == .drag)
        #expect(valid.first?.x2 == 600)
        let description = try #require(valid.first?.text)
        #expect(description.contains("10%") && description.contains("60%"), "the review card shows both ends: \(description)")

        let bad: [DesktopActionStep] = [
            DesktopActionStep(action: .drag, x: 100, y: 200),
            DesktopActionStep(action: .drag, x: 100, y: 200, x2: 600),
            DesktopActionStep(action: .drag, x: 100, y: 200, x2: 1001, y2: 200),
            DesktopActionStep(action: .drag, x: -1, y: 200, x2: 600, y2: 200),
            DesktopActionStep(action: .drag, x: 100, y: 200, x2: .nan, y2: 200),
            DesktopActionStep(action: .drag, x: 100, y: 200, x2: 100, y2: 200),
        ]
        for step in bad {
            #expect(throws: (any Error).self, "\(step)") { _ = try DesktopActionValidator.validate([step]) }
        }
    }

    @Test func dragDecodesFromAToolCallAndIsInTheSchema() throws {
        let steps = try DesktopActionValidator.decodeToolArguments(#"{"steps":[{"action":"drag","x":100,"y":200,"x2":500,"y2":420}]}"#)
        #expect(steps.first?.y2 == 420)
        let schema = DesktopCopilotToolSchema.parametersSchema()
        let items = ((schema["properties"] as? [String: Any])?["steps"] as? [String: Any])?["items"] as? [String: Any]
        let properties = items?["properties"] as? [String: Any]
        #expect(properties?["x2"] != nil && properties?["y2"] != nil)
        let kinds = (properties?["action"] as? [String: Any])?["enum"] as? [String]
        #expect(kinds?.contains("drag") == true)
    }

    @Test func dragIsAlwaysReviewedAndRunsNoLocalOnlyShortcut() {
        let drag = DesktopActionStep(action: .drag, x: 100, y: 200, x2: 500, y2: 200)
        #expect(DesktopActionKind.drag.isMutating)
        #expect(DesktopReviewFloor.needsReview(drag))
        #expect(!DesktopReviewFloor.runsWithoutReview(steps: [DesktopActionStep(action: .scroll, dy: 100), drag]))
        // Every other action keeps exactly the review decision it has today.
        for kind in DesktopActionKind.allCases where kind != .drag {
            let step = DesktopActionStep(action: kind, x: 500, y: 500, w: 100, h: 100, text: "primary+l", dy: 100, seconds: 3)
            #expect(DesktopReviewFloor.needsReview(step) == DesktopActionGuardPolicy.needsReview(step), "\(kind)")
        }
    }

    // MARK: Input policy

    @Test func policyRefusesInTheDocumentedOrder() {
        func refusal(_ input: DesktopInputClass, killed: Bool = false, secure: Bool = false, drive: Bool = false, held: Bool = false) -> DesktopInputRefusal? {
            DesktopInputPolicy.refusal(for: input, killed: killed, secureInput: secure, driveRunning: drive, buttonHeld: held)
        }
        #expect(refusal(.click) == nil)
        #expect(refusal(.click, killed: true) == .killed)
        #expect(refusal(.scroll, drive: true) == .driveRunning)
        #expect(refusal(.key, killed: true, secure: true, drive: true) == .killed)
        #expect(refusal(.key, secure: true, drive: true) == .driveRunning)
        #expect(refusal(.key, secure: true) == .secureInput)
        #expect(refusal(.text, secure: true) == .secureInput)
        // Secure input blocks keys and text only. A pointer event does not type.
        #expect(refusal(.click, secure: true) == nil)
        #expect(refusal(.scroll, secure: true) == nil)
    }

    @Test func aReleaseIsAllowedWhileKilledOrDriveRunsButOnlyForAHeldButton() {
        #expect(DesktopInputPolicy.refusal(for: .pointerUp, killed: true, secureInput: true, driveRunning: true, buttonHeld: true) == nil)
        #expect(DesktopInputPolicy.refusal(for: .pointerUp, killed: false, secureInput: false, driveRunning: false, buttonHeld: false) == .noButtonHeld)
        #expect(DesktopInputPolicy.refusal(for: .pointerDrag, killed: false, secureInput: false, driveRunning: false, buttonHeld: false) == .noButtonHeld)
        #expect(DesktopInputPolicy.refusal(for: .pointerDrag, killed: true, secureInput: false, driveRunning: false, buttonHeld: true) == .killed)
        #expect(DesktopInputPolicy.refusal(for: .pointerDown, killed: true, secureInput: false, driveRunning: false, buttonHeld: false) == .killed)
    }

    @Test func theKillFlagTripsAndResets() {
        let flag = DesktopKillFlag()
        #expect(!flag.isTripped)
        flag.trip()
        flag.trip()
        #expect(flag.isTripped)
        flag.reset()
        #expect(!flag.isTripped)
    }

    // MARK: Takeover classifier

    private let own = DriveInputAttribution.eventTag
    private func point(_ x: Double, _ y: Double = 100) -> DesktopPoint { DesktopPoint(x: x, y: y) }

    @Test func aRealMoveOverSixPointsReportsTakeoverAndAShorterOneDoesNot() {
        var classifier = DesktopTakeoverClassifier(mode: .sensitive, initialPointer: point(100))
        let outcome1 = classifier.observe(.mouseMoved(to: point(103), userData: nil))
        #expect(outcome1 == nil)
        let outcome2 = classifier.observe(.mouseMoved(to: point(106), userData: nil))
        #expect(outcome2 == nil, "exactly 6 pt is still inside")
        let outcome3 = classifier.observe(.mouseMoved(to: point(106.5), userData: nil))
        #expect(outcome3 == .pointerMoved)
    }

    @Test func moveDistanceIsMeasuredFromTheAnchorNotFromTheLastEvent() {
        var classifier = DesktopTakeoverClassifier(mode: .sensitive, initialPointer: point(100))
        for x in stride(from: 102.0, through: 106.0, by: 2.0) {
            let outcome4 = classifier.observe(.mouseMoved(to: point(x), userData: nil))
            #expect(outcome4 == nil)
        }
        let outcome5 = classifier.observe(.mouseMoved(to: point(108), userData: nil))
        #expect(outcome5 == .pointerMoved, "creeping 2 pt at a time adds up")
    }

    @Test func ownTaggedEventsAreIgnoredAndRelocateTheAnchor() {
        var classifier = DesktopTakeoverClassifier(mode: .sensitive, initialPointer: point(100))
        let outcome6 = classifier.observe(.mouseMoved(to: point(900, 500), userData: own))
        #expect(outcome6 == nil, "Zeus moved the pointer itself")
        let outcome7 = classifier.observe(.mouseMoved(to: point(903, 500), userData: nil))
        #expect(outcome7 == nil, "3 pt from where Zeus left it")
        let outcome8 = classifier.observe(.mouseMoved(to: point(920, 500), userData: nil))
        #expect(outcome8 == .pointerMoved)
        let outcome9 = classifier.observe(.mouseButton(at: point(900, 500), userData: own))
        #expect(outcome9 == nil)
        let outcome10 = classifier.observe(.key(code: 0, aimedAtZeusPanel: false, userData: own))
        #expect(outcome10 == nil)
    }

    @Test func anUntaggedScrollIsATakeoverButZeusScrollsAndMomentumAreNot() {
        var classifier = DesktopTakeoverClassifier(mode: .sensitive, initialPointer: point(100))
        let mine = classifier.observe(.scroll(userData: own, isMomentum: false))
        #expect(mine == nil)
        let coasting = classifier.observe(.scroll(userData: nil, isMomentum: true))
        #expect(coasting == nil, "momentum is the tail of a gesture that began before this run")
        let theirs = classifier.observe(.scroll(userData: nil, isMomentum: false))
        #expect(theirs == .scroll)
    }

    @Test func escapeRightAfterAStopIsStillZeusKeyThoughTheRunHasEnded() {
        let state = DesktopEscapeState()
        state.runActive = true
        #expect(state.press(atMs: 0) == .armStop)
        #expect(state.press(atMs: 400) == .stop)
        state.runActive = false
        #expect(state.isHolding(atMs: 900))
        #expect(state.press(atMs: 900) == .swallow)
        #expect(DesktopEscapeTracker.Outcome.swallow.consumed)
        #expect(!state.isHolding(atMs: 1_500))
        #expect(state.press(atMs: 1_500) == .passThrough, "after the window, Escape is the app's again")
    }

    @Test func anyUntaggedClickIsATakeover() {
        var classifier = DesktopTakeoverClassifier(mode: .sensitive, initialPointer: point(100))
        let outcome11 = classifier.observe(.mouseButton(at: point(100), userData: nil))
        #expect(outcome11 == .click)
    }

    @Test func aKeyIsATakeoverUnlessItIsAimedAtAZeusPanelOrIsEscape() {
        var classifier = DesktopTakeoverClassifier(mode: .sensitive, initialPointer: point(100))
        let outcome12 = classifier.observe(.key(code: 0, aimedAtZeusPanel: true, userData: nil))
        #expect(outcome12 == nil)
        let outcome13 = classifier.observe(.key(code: DesktopTakeoverClassifier.escapeKeyCode, aimedAtZeusPanel: false, userData: nil))
        #expect(outcome13 == nil, "Escape is the stop gesture, not a takeover")
        let outcome14 = classifier.observe(.key(code: 0, aimedAtZeusPanel: false, userData: nil))
        #expect(outcome14 == .key)
    }

    @Test func theFirstMoveAnchorsWhenNoPointerIsKnown() {
        var classifier = DesktopTakeoverClassifier(mode: .sensitive, initialPointer: nil)
        let outcome15 = classifier.observe(.mouseMoved(to: point(500), userData: nil))
        #expect(outcome15 == nil)
        let outcome16 = classifier.observe(.mouseMoved(to: point(520), userData: nil))
        #expect(outcome16 == .pointerMoved)
    }

    @Test func theToleranceSettingWidensTheMoveLimit() {
        var standard = DesktopTakeoverClassifier(mode: .standard, initialPointer: point(100))
        #expect(standard.observe(.mouseMoved(to: point(109), userData: nil)) == nil)
        #expect(standard.observe(.mouseMoved(to: point(111), userData: nil)) == .pointerMoved)
        var controller = DesktopTakeoverClassifier(mode: .controller, initialPointer: point(100))
        #expect(controller.observe(.mouseMoved(to: point(115), userData: nil)) == nil)
        #expect(controller.observe(.mouseMoved(to: point(117), userData: nil)) == .pointerMoved)
    }

    // MARK: Escape tracker

    @Test func escapePassesThroughWhenIdleAndUnfocused() {
        var tracker = DesktopEscapeTracker()
        let outcome17 = tracker.press(atMs: 0, runActive: false, reviewOpen: false, barIsKey: false)
        #expect(outcome17 == .passThrough)
    }

    @Test func escapeIsConsumedWhileARunIsActiveAndTwiceWithinASecondStops() {
        var tracker = DesktopEscapeTracker()
        let outcome18 = tracker.press(atMs: 0, runActive: true, reviewOpen: false, barIsKey: false)
        #expect(outcome18 == .armStop)
        let outcome19 = tracker.press(atMs: 600, runActive: true, reviewOpen: false, barIsKey: false)
        #expect(outcome19 == .stop)
        // The pair is spent: the next press starts over.
        let outcome20 = tracker.press(atMs: 700, runActive: true, reviewOpen: false, barIsKey: false)
        #expect(outcome20 == .armStop)
        // A second press after the window is a new first press.
        let outcome21 = tracker.press(atMs: 1_800, runActive: true, reviewOpen: false, barIsKey: false)
        #expect(outcome21 == .armStop)
        #expect(DesktopEscapeTracker.Outcome.armStop.consumed)
        #expect(!DesktopEscapeTracker.Outcome.passThrough.consumed)
    }

    @Test func aSingleEscapeCancelsAnOpenReviewCardAndDoesNotCountTowardsStop() {
        var tracker = DesktopEscapeTracker()
        let outcome22 = tracker.press(atMs: 0, runActive: true, reviewOpen: true, barIsKey: false)
        #expect(outcome22 == .cancelReview)
        let outcome23 = tracker.press(atMs: 300, runActive: true, reviewOpen: false, barIsKey: false)
        #expect(outcome23 == .armStop, "the review Escape was not half a stop")
    }

    @Test func theBarKeepsItsDoubleEscapeToHideWhenNothingRuns() {
        var tracker = DesktopEscapeTracker()
        let outcome24 = tracker.press(atMs: 0, runActive: false, reviewOpen: false, barIsKey: true)
        #expect(outcome24 == .showHideHint)
        let outcome25 = tracker.press(atMs: 400, runActive: false, reviewOpen: false, barIsKey: true)
        #expect(outcome25 == .hideBar)
    }

    // MARK: Control-guard cases (clean-room: pointer tolerance and repeat blocking)

    @Test func guard01_sensitiveToleranceIsFivePixelsDuringAnAction() {
        let origin = point(100)
        #expect(!DesktopPointerTolerance.movedDuringAction(mode: .sensitive, expected: origin, current: point(105)))
        #expect(DesktopPointerTolerance.movedDuringAction(mode: .sensitive, expected: origin, current: point(105.01)))
    }

    @Test func guard02_standardToleranceIsTenPixels() {
        #expect(!DesktopPointerTolerance.movedDuringAction(mode: .standard, expected: point(100), current: point(110)))
        #expect(DesktopPointerTolerance.movedDuringAction(mode: .standard, expected: point(100), current: point(110.5)))
    }

    @Test func guard03_controllerToleranceIsSixteenPixels() {
        #expect(!DesktopPointerTolerance.movedDuringAction(mode: .controller, expected: point(100), current: point(116)))
        #expect(DesktopPointerTolerance.movedDuringAction(mode: .controller, expected: point(100), current: point(117)))
    }

    @Test func guard04_waitingForAModelNeverGetsTighterThanSixPixels() {
        #expect(DesktopPointerTolerance.sensitive.waitLimitPixels == 6)
        #expect(DesktopPointerTolerance.standard.waitLimitPixels == 10)
        #expect(DesktopPointerTolerance.controller.waitLimitPixels == 16)
    }

    @Test func guard05_toleranceIsEuclideanNotPerAxis() {
        #expect(!DesktopPointerTolerance.movedDuringAction(mode: .sensitive, expected: point(100, 100), current: point(103, 104)), "3-4-5")
        #expect(DesktopPointerTolerance.movedDuringAction(mode: .sensitive, expected: point(100, 100), current: point(104, 104)), "5.66 > 5")
    }

    @Test func guard06_theWatcherNeverReportsOnItsFirstSample() {
        var watcher = DesktopMovementWatcher(mode: .sensitive)
        let outcome26 = watcher.observe(point: point(5_000, 5_000), nowMs: 0)
        #expect(!outcome26)
    }

    @Test func guard07_aSensitiveWatcherDoesNotFollowCreep() {
        var watcher = DesktopMovementWatcher(mode: .sensitive)
        let outcome27 = watcher.observe(point: point(100), nowMs: 0)
        #expect(!outcome27)
        var reported = false
        for step in 1...6 where watcher.observe(point: point(100 + Double(step) * 2), nowMs: Double(step) * 100) { reported = true }
        #expect(reported, "2 px a sample adds up past the 6 px wait limit")
    }

    @Test func guard08_aControllerWatcherFollowsSlowStickDriftWithinTheHardCap() {
        var watcher = DesktopMovementWatcher(mode: .controller)
        let outcome28 = watcher.observe(point: point(100), nowMs: 0)
        #expect(!outcome28)
        for step in 1...20 {
            let outcome29 = watcher.observe(point: point(100 + Double(step) * 3), nowMs: Double(step) * 150)
            #expect(!outcome29, "step \(step)")
        }
    }

    @Test func guard09_aControllerWatcherStopsAtSixtyFourFromTheOrigin() {
        var watcher = DesktopMovementWatcher(mode: .controller)
        let outcome30 = watcher.observe(point: point(100), nowMs: 0)
        #expect(!outcome30)
        var firstReport: Double?
        for step in 1...60 where firstReport == nil {
            let x = 100 + Double(step) * 3.5
            if watcher.observe(point: point(x), nowMs: Double(step) * 150) { firstReport = x - 100 }
        }
        #expect((firstReport ?? 0) > 64)
    }

    @Test func guard10_aControllerWatcherStillReportsAFastJump() {
        var watcher = DesktopMovementWatcher(mode: .controller)
        let outcome31 = watcher.observe(point: point(100), nowMs: 0)
        #expect(!outcome31)
        let outcome32 = watcher.observe(point: point(140), nowMs: 40)
        #expect(outcome32)
    }

    @Test func guard11_anIdenticalIneffectiveClickIsBlockedAfterAFreshObservation() {
        var state = DesktopActionGuardState()
        let click = DesktopActionStep(action: .click, x: 200, y: 300)
        state.beginObservation()
        #expect(state.checkBefore(step: click, item: nil) == nil)
        _ = state.recordAfter(step: click, screenChanged: false, hasMoreSteps: false)
        state.beginObservation()
        #expect(state.checkBefore(step: click, item: nil)?.contains("no visible effect") == true)
    }

    @Test func guard12_clicksInTheSameFiveUnitCellShareASignatureAndFarOnesDoNot() {
        let a = DesktopActionGuardPolicy.signature(step: DesktopActionStep(action: .click, x: 201, y: 301), item: nil)
        let b = DesktopActionGuardPolicy.signature(step: DesktopActionStep(action: .click, x: 202, y: 302), item: nil)
        let far = DesktopActionGuardPolicy.signature(step: DesktopActionStep(action: .click, x: 260, y: 301), item: nil)
        #expect(a == b)
        #expect(a != far)
    }

    @Test func guard13_aStepThatChangedTheScreenClearsTheRetryBlock() {
        var state = DesktopActionGuardState()
        let click = DesktopActionStep(action: .click, x: 200, y: 300)
        state.beginObservation()
        _ = state.checkBefore(step: click, item: nil)
        _ = state.recordAfter(step: click, screenChanged: false, hasMoreSteps: false)
        state.beginObservation()
        let other = DesktopActionStep(action: .click, x: 800, y: 800)
        #expect(state.checkBefore(step: other, item: nil) == nil)
        _ = state.recordAfter(step: other, screenChanged: true, hasMoreSteps: false)
        state.beginObservation()
        #expect(state.checkBefore(step: click, item: nil) == nil, "the screen moved on, so the old click is no longer a repeat")
    }

    @Test func guard14_scrollingTheOtherWayIsNotARepeat() {
        let down = DesktopActionGuardPolicy.signature(step: DesktopActionStep(action: .scroll, dy: 600), item: nil)
        let up = DesktopActionGuardPolicy.signature(step: DesktopActionStep(action: .scroll, dy: -600), item: nil)
        #expect(down != up)
    }

    @Test func guard15_aMutatingStepWaitsForANewScreenAfterAnUnverifiedOneButAWaitDoesNot() {
        var state = DesktopActionGuardState()
        let click = DesktopActionStep(action: .click, x: 200, y: 300)
        state.beginObservation()
        _ = state.checkBefore(step: click, item: nil)
        _ = state.recordAfter(step: click, screenChanged: false, hasMoreSteps: false)
        #expect(state.checkBefore(step: DesktopActionStep(action: .scroll, dy: 300), item: nil)?.contains("Waiting for a new screen") == true)
        #expect(state.checkBefore(step: DesktopActionStep(action: .wait), item: nil) == nil)
    }

    @Test func guard16_twoDifferentDragsAreNotTheSameRepeat() throws {
        func signature(_ x2: Double) throws -> String {
            let step = try #require(try DesktopActionValidator.validate([DesktopActionStep(action: .drag, x: 100, y: 200, x2: x2, y2: 200)]).first)
            return DesktopActionGuardPolicy.signature(step: step, item: nil)
        }
        #expect(try signature(500) != signature(700))
        #expect(try signature(500) == signature(500))
    }
}

/// Review findings on the takeover and Escape rules: Controller drift-following kept on the event path, the pure
/// choice between the event tap and the pointer poll, and the thread-safe Escape state the active tap reads.
@Suite("Desktop input seam, review findings, portable core")
struct DesktopInputSeamReviewCoreTests {
    private func point(_ x: Double, _ y: Double = 0) -> DesktopPoint { DesktopPoint(x: x, y: y) }

    // MARK: Per-sensitivity thresholds are intended (6 / 10 / 16 points while waiting for a model)

    @Test func theTakeoverLimitIsSixTenAndSixteenPointsBySensitivity() {
        #expect(DesktopPointerTolerance.sensitive.waitLimitPixels == 6)
        #expect(DesktopPointerTolerance.standard.waitLimitPixels == 10)
        #expect(DesktopPointerTolerance.controller.waitLimitPixels == 16)
        for (mode, limit) in [(DesktopPointerTolerance.sensitive, 6.0), (.standard, 10.0), (.controller, 16.0)] {
            var classifier = DesktopTakeoverClassifier(mode: mode, initialPointer: point(100))
            #expect(classifier.observe(.mouseMoved(to: point(100 + limit), userData: nil), atMs: 10) == nil, "\(mode) at the limit")
            #expect(classifier.observe(.mouseMoved(to: point(100 + limit + 0.5), userData: nil), atMs: 20) == .pointerMoved, "\(mode) over the limit")
        }
    }

    // MARK: Controller drift-following survives the move to events

    @Test func aControllerClassifierFollowsSlowStickDriftOnTheEventPath() {
        var classifier = DesktopTakeoverClassifier(mode: .controller, initialPointer: point(100), atMs: 0)
        for step in 1...20 {
            let reason = classifier.observe(.mouseMoved(to: point(100 + Double(step) * 3), userData: nil), atMs: Double(step) * 150)
            #expect(reason == nil, "step \(step)")
        }
    }

    @Test func aControllerClassifierStillStopsAtSixtyFourFromTheOriginAndOnAFastJump() {
        var drifting = DesktopTakeoverClassifier(mode: .controller, initialPointer: point(100), atMs: 0)
        var firstReport: Double?
        for step in 1...60 where firstReport == nil {
            let x = 100 + Double(step) * 3.5
            if drifting.observe(.mouseMoved(to: point(x), userData: nil), atMs: Double(step) * 150) != nil { firstReport = x - 100 }
        }
        #expect((firstReport ?? 0) > 64)
        var jumping = DesktopTakeoverClassifier(mode: .controller, initialPointer: point(100), atMs: 0)
        #expect(jumping.observe(.mouseMoved(to: point(140), userData: nil), atMs: 40) == .pointerMoved)
    }

    @Test func aSensitiveClassifierDoesNotFollowCreep() {
        var classifier = DesktopTakeoverClassifier(mode: .sensitive, initialPointer: point(100), atMs: 0)
        var reported = false
        for step in 1...6 where classifier.observe(.mouseMoved(to: point(100 + Double(step) * 2), userData: nil), atMs: Double(step) * 100) != nil {
            reported = true
        }
        #expect(reported)
    }

    @Test func ownEventsStillRelocateTheAnchorForEveryMode() {
        for mode in DesktopPointerTolerance.allCases {
            var classifier = DesktopTakeoverClassifier(mode: mode, initialPointer: point(100), atMs: 0)
            #expect(classifier.observe(.mouseMoved(to: point(900), userData: DriveInputAttribution.eventTag), atMs: 5) == nil)
            #expect(classifier.observe(.mouseMoved(to: point(903), userData: nil), atMs: 10) == nil, "\(mode): measured from Zeus's own move")
        }
    }

    // MARK: The event tap needs a permission preflight; without one the poll comes back

    @Test func theTapIsTriedOnlyWhenInputMonitoringOrAccessibilityIsAlreadyGranted() {
        #expect(!DesktopTakeoverSource.canTryTap(listenEventAccess: false, accessibilityTrusted: false))
        #expect(DesktopTakeoverSource.canTryTap(listenEventAccess: true, accessibilityTrusted: false))
        #expect(DesktopTakeoverSource.canTryTap(listenEventAccess: false, accessibilityTrusted: true))
        #expect(DesktopTakeoverSource.canTryTap(listenEventAccess: true, accessibilityTrusted: true))
    }

    @Test func aTapThatDidNotStartFallsBackToThePointerPoll() {
        #expect(DesktopTakeoverSource.select(tapStarted: true) == .eventTap)
        #expect(DesktopTakeoverSource.select(tapStarted: false) == .pointerPoll)
    }

    // MARK: Escape state, read from the tap's own thread

    @Test func escapeStateIgnoresEscapeWhileNothingRuns() {
        let state = DesktopEscapeState()
        #expect(state.press(atMs: 0) == .passThrough)
        state.runActive = true
        #expect(state.press(atMs: 10) == .armStop)
        state.runActive = false
        #expect(state.press(atMs: 20) == .passThrough, "a run that ended forgets the first press")
    }

    @Test func escapeStateStopsOnTheSecondPressAndCancelsAReviewOnOne() {
        let state = DesktopEscapeState()
        state.runActive = true
        #expect(state.press(atMs: 0) == .armStop)
        #expect(state.press(atMs: 400) == .stop)
        state.reviewOpen = true
        #expect(state.press(atMs: 2_000) == .cancelReview)
        state.reviewOpen = false
        #expect(state.press(atMs: 2_100) == .armStop, "the review press was not half a stop")
    }

    @Test func escapeStateIsSafeToHitFromManyThreads() async {
        let state = DesktopEscapeState()
        state.runActive = true
        await withTaskGroup(of: Void.self) { group in
            for index in 0..<64 {
                group.addTask {
                    _ = state.press(atMs: Double(index))
                    state.reviewOpen = index.isMultiple(of: 2)
                    state.runActive = true
                }
            }
        }
        #expect(state.runActive)
    }
}
