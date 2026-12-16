import AppKit
import CoreGraphics
import Foundation
import Testing
import ZeusCore
@testable import Zeus

/// What one input-seam case needs: a synthetic desktop behind the executor, approvals that say yes, and a
/// latency trace on the fake clock so the stop marks can be read back. Nothing here posts a real event.
@MainActor
private struct InputSeamHarness {
    let desk = SyntheticDesktop()
    let executor = DesktopCopilotExecutor.shared
    private let latency = VoiceLatency.shared
    private let priorHost: any DesktopHost
    var reviews = ReviewCounter()

    @MainActor final class ReviewCounter { var count = 0; var approve = true }

    init() {
        priorHost = executor.host
        executor.resetSession()
        executor.testingInstallHost(desk)
        executor.accessibilityTrustedOverride = { true }
        executor.screenPermissionOverride = { true }
        executor.physicalPointerEnabledOverride = { true }
        executor.counters = DesktopRunCounters()
        let counter = reviews
        DesktopActionReviewController.shared.approvalOverride = { _ in
            counter.count += 1
            return counter.approve
        }
        let clockStartMs = desk.clockMs
        let desk = self.desk
        latency.elapsedMsOverride = { Int(desk.clockMs - clockStartMs) }
        latency.emitOverride = { _ in }
        latency.begin()
    }

    /// The trace of the turn so far, finished. Call once, at the end of a case.
    func finishedTrace() -> VoiceLatencyTrace? {
        latency.finish()
        return latency.last
    }

    func tearDown() {
        latency.finish()
        latency.elapsedMsOverride = nil
        latency.emitOverride = nil
        executor.disarmTakeoverMonitor()
        executor.resetSession()
        executor.testingInstallHost(priorHost)
        executor.accessibilityTrustedOverride = nil
        executor.screenPermissionOverride = nil
        executor.physicalPointerEnabledOverride = nil
        executor.onTakeover = nil
        DesktopActionReviewController.shared.approvalOverride = nil
        DesktopOverlayMarksController.shared.clear()
    }

    /// A first observation, as the agent takes one before it acts.
    func observe() async {
        let frame = await executor.capturePrimaryFrame()
        _ = await executor.observe(frame: frame, shareHints: false)
    }

    static let dragStep = DesktopActionStep(action: .drag, x: 200, y: 300, x2: 600, y2: 320)
}

private func units(_ text: String) -> Int { text.utf16.count }

extension DesktopCopilotAppTests {
@MainActor
@Suite("Desktop input seam", .serialized)
struct DesktopInputSeamAppTests {
    // MARK: Every event is tagged and counted

    private static let everyEvent: [DesktopInputEvent] = [
        .mouseMove(to: DesktopPoint(x: 10, y: 10)),
        .mouseDown(at: DesktopPoint(x: 10, y: 10)),
        .mouseDragged(to: DesktopPoint(x: 40, y: 10)),
        .mouseUp(at: DesktopPoint(x: 40, y: 10)),
        .click(at: DesktopPoint(x: 10, y: 10), rightButton: false, clickCount: 2),
        .scroll(dy: 300),
        .chord("primary+l"),
        .unicodeText("hello"),
        .backgroundChord(pid: 1, chord: "tab"),
        .backgroundText(pid: 1, text: "hi"),
        .backgroundClick(pid: 1, at: DesktopPoint(x: 10, y: 10), rightButton: false, clickCount: 1),
    ]

    @Test func everyEventThroughThePosterCarriesZeusTagAndIsCounted() throws {
        let desk = SyntheticDesktop()
        var counters = DesktopRunCounters()
        for event in Self.everyEvent { try desk.poster.post(event, counters: &counters) }
        #expect(desk.poster.recorded.count == Self.everyEvent.count)
        #expect(desk.poster.recorded.allSatisfy { $0.tag == DriveInputAttribution.eventTag })
        // HID posts: the eight events that go through the HID tap. The three background events are not HID.
        #expect(counters.hidPosts == 8)
        #expect(counters.pidPosts == 3)
        // Pointer events: move, down, drag, up and the click. A scroll, keys and postToPid events move nothing.
        #expect(counters.pointerMoves == 5)
    }

    @Test func theRealPosterBuildsEveryEventTaggedWithoutPostingAnything() throws {
        for event in Self.everyEvent {
            let built = try SystemInputPoster.makeEvents(for: event, tag: DriveInputAttribution.eventTag)
            #expect(!built.isEmpty, "\(event)")
            for cgEvent in built {
                #expect(cgEvent.getIntegerValueField(.eventSourceUserData) == DriveInputAttribution.eventTag, "\(event)")
            }
        }
        // A double click is two down/up pairs, a chord a key down and key up.
        let double = try SystemInputPoster.makeEvents(for: .click(at: DesktopPoint(x: 1, y: 1), rightButton: false, clickCount: 2), tag: 7)
        #expect(double.count == 4)
        let chord = try SystemInputPoster.makeEvents(for: .chord("primary+l"), tag: 7)
        #expect(chord.count == 2)
        #expect(chord.allSatisfy { $0.flags.contains(.maskCommand) })
        #expect(throws: (any Error).self) { _ = try SystemInputPoster.makeEvents(for: .chord("primary+nonsense"), tag: 7) }
    }

    @Test func aTextChunkOverTwentyUnitsIsRefusedByThePoster() {
        let desk = SyntheticDesktop()
        var counters = DesktopRunCounters()
        #expect(throws: DesktopInputRefusal.oversizedText) {
            try desk.poster.post(.unicodeText(String(repeating: "a", count: 21)), counters: &counters)
        }
        #expect(desk.poster.recorded.isEmpty)
    }

    // MARK: Secure input (G4) and Drive

    @Test func secureInputRefusesTypeAndPressButNotAScroll() async throws {
        let harness = InputSeamHarness()
        defer { harness.tearDown() }
        harness.desk.secureInputEnabled = true
        await harness.observe()
        await #expect(throws: DesktopExecutorError.secureFieldBlocked) {
            _ = try await harness.executor.execute(steps: [DesktopActionStep(action: .type, text: "hunter2")], localOnly: false)
        }
        await #expect(throws: DesktopExecutorError.secureFieldBlocked) {
            _ = try await harness.executor.execute(steps: [DesktopActionStep(action: .press, text: "primary+l")], localOnly: false)
        }
        #expect(harness.desk.postedEvents.isEmpty)
        #expect(harness.executor.counters.hidPosts == 0)
        _ = try await harness.executor.execute(steps: [DesktopActionStep(action: .scroll, dy: 300)], localOnly: false)
        #expect(harness.desk.postedEvents == [.scroll(dy: 300)])
    }

    @Test func nothingIsPostedWhileDriveRuns() async throws {
        let harness = InputSeamHarness()
        defer { harness.tearDown() }
        harness.desk.driveRunning = true
        await harness.observe()
        for step in [DesktopActionStep(action: .scroll, dy: 300), DesktopActionStep(action: .press, text: "primary+l")] {
            await #expect(throws: (any Error).self) {
                _ = try await harness.executor.execute(steps: [step], localOnly: false)
            }
        }
        #expect(harness.desk.postedEvents.isEmpty)
        #expect(harness.executor.counters.hidPosts == 0)
    }

    // MARK: Typing

    @Test func typingPostsGraphemeSafeChunksOfTwentyUnitsAndLeavesTheClipboardAlone() async throws {
        let harness = InputSeamHarness()
        defer { harness.tearDown() }
        let family = "\u{1F468}\u{200D}\u{1F469}\u{200D}\u{1F467}"
        let text = "Caf\u{00E9} e\u{0301} \u{6F22}\u{5B57} \(family) \(family) \(family) synthetic note text"
        let changeCountBefore = NSPasteboard.general.changeCount
        await harness.observe()
        _ = try await harness.executor.execute(steps: [DesktopActionStep(action: .type, text: text)], localOnly: false)
        let posted = harness.desk.postedEvents.compactMap { event -> String? in
            if case .unicodeText(let chunk) = event { return chunk }
            return nil
        }
        #expect(posted.count == harness.desk.postedEvents.count, "typing posts only unicode text events")
        #expect(posted.joined() == text)
        #expect(posted.allSatisfy { units($0) <= 20 })
        #expect(posted.reduce(0) { $0 + $1.count } == text.count, "no grapheme was split")
        #expect(NSPasteboard.general.changeCount == changeCountBefore)
    }

    // MARK: Drag

    @Test func dragPostsDownDraggedAndUpWithTheButtonReleased() async throws {
        let harness = InputSeamHarness()
        defer { harness.tearDown() }
        await harness.observe()
        _ = try await harness.executor.execute(steps: [InputSeamHarness.dragStep], localOnly: false)
        let events = harness.desk.postedEvents
        let downs = events.filter { if case .mouseDown = $0 { true } else { false } }
        let ups = events.filter { if case .mouseUp = $0 { true } else { false } }
        let drags = events.filter { if case .mouseDragged = $0 { true } else { false } }
        #expect(downs.count == 1 && ups.count == 1)
        #expect(drags.count >= 2)
        guard case .mouseUp(let releasedAt) = events.last else { Issue.record("the last event must be the release"); return }
        let end = DesktopCoordinateSpace.screenPoint(normalizedX: 600, normalizedY: 320, in: harness.desk.displayBounds)
        #expect(releasedAt == end)
        #expect(harness.desk.poster.gate.heldButton == nil)
        #expect(harness.reviews.count == 1)
    }

    @Test func dragIsReviewedEvenWhenTheCallerAsksForLocalOnlyAndNothingMovesWhenDenied() async throws {
        let harness = InputSeamHarness()
        defer { harness.tearDown() }
        harness.reviews.approve = false
        await harness.observe()
        await #expect(throws: DesktopExecutorError.cancelled) {
            _ = try await harness.executor.execute(steps: [InputSeamHarness.dragStep], localOnly: true)
        }
        #expect(harness.reviews.count == 1)
        #expect(harness.desk.postedEvents.isEmpty)
    }

    private func expectReleasedAtTheEnd(_ harness: InputSeamHarness, sourceLocation: SourceLocation = #_sourceLocation) {
        guard case .mouseUp = harness.desk.postedEvents.last else {
            Issue.record("the last posted event must be mouseUp, got \(String(describing: harness.desk.postedEvents.last))", sourceLocation: sourceLocation)
            return
        }
        #expect(harness.desk.poster.gate.heldButton == nil, sourceLocation: sourceLocation)
        let ups = harness.desk.postedEvents.filter { if case .mouseUp = $0 { true } else { false } }
        #expect(ups.count == 1, "released exactly once", sourceLocation: sourceLocation)
    }

    /// Runs the drag and fires `interrupt` after the second drag event, so the button is down at that moment.
    private func dragInterrupted(by interrupt: @escaping @MainActor (InputSeamHarness) -> Void) async throws -> InputSeamHarness {
        let harness = InputSeamHarness()
        await harness.observe()
        var draggedEvents = 0
        harness.desk.onPost = { [harness] event in
            if case .mouseDragged = event {
                draggedEvents += 1
                if draggedEvents == 2 { interrupt(harness) }
            }
        }
        _ = try? await harness.executor.execute(steps: [InputSeamHarness.dragStep], localOnly: false)
        return harness
    }

    @Test func dragReleasesTheButtonOnCancel() async throws {
        let harness = try await dragInterrupted { $0.executor.cancel() }
        defer { harness.tearDown() }
        expectReleasedAtTheEnd(harness)
    }

    @Test func dragReleasesTheButtonOnStop() async throws {
        let harness = try await dragInterrupted { $0.executor.requestStop(source: .user) }
        defer { harness.tearDown() }
        expectReleasedAtTheEnd(harness)
        #expect(harness.executor.takeoverState == .stopped)
    }

    @Test func dragReleasesTheButtonOnAnError() async throws {
        let harness = try await dragInterrupted { $0.desk.driveRunning = true }
        defer { harness.tearDown() }
        expectReleasedAtTheEnd(harness)
    }

    @Test func dragReleasesTheButtonOnTakeover() async throws {
        let harness = try await dragInterrupted { $0.executor.handleTakeover(reason: .click) }
        defer { harness.tearDown() }
        expectReleasedAtTheEnd(harness)
        #expect(harness.executor.takeoverState == .tookControl(.click))
    }

    // MARK: Background tiers

    private func buttonTarget(_ harness: InputSeamHarness) throws -> DesktopControlTarget {
        let control = try #require(harness.desk.controls.first { $0.id == "save" })
        return DesktopControlTarget(windowID: harness.desk.windowID, control: control)
    }

    @Test func accessibilityPressRunsFirstAndWinsWhenItWorks() async throws {
        let harness = InputSeamHarness()
        defer { harness.tearDown() }
        await harness.observe()
        let tier = try await harness.executor.performBackgroundClick(
            target: try buttonTarget(harness), pid: 4242, at: DesktopPoint(x: 160, y: 135), token: harness.executor.epoch
        )
        #expect(tier == .accessibilityPress)
        #expect(harness.desk.pressedControlIDs == ["save"])
        #expect(harness.desk.postedEvents.isEmpty, "postToPid is only the second tier")
        #expect(harness.executor.counters.pointerMoves == 0)
    }

    @Test func postToPidIsTheSecondTierAfterAXPressFailsAndSettleConfirmsIt() async throws {
        let harness = InputSeamHarness()
        defer { harness.tearDown() }
        harness.desk.accessibilityPressSucceeds = false
        await harness.observe()
        let tier = try await harness.executor.performBackgroundClick(
            target: try buttonTarget(harness), pid: 4242, at: DesktopPoint(x: 160, y: 135), token: harness.executor.epoch
        )
        #expect(tier == .postToPid)
        #expect(harness.desk.pressedControlIDs == ["save"], "AXPress was tried first")
        #expect(harness.desk.postedEvents == [.backgroundClick(pid: 4242, at: DesktopPoint(x: 160, y: 135), rightButton: false, clickCount: 1)])
        #expect(harness.executor.counters.pointerMoves == 0, "the pointer never moves in background mode")
        #expect(harness.executor.counters.hidPosts == 0)
        #expect(harness.executor.counters.pidPosts == 1)
    }

    @Test func anUnconfirmedPostToPidReportsFailureAndNeverRetriesThroughHID() async throws {
        let harness = InputSeamHarness()
        defer { harness.tearDown() }
        harness.desk.accessibilityPressSucceeds = false
        harness.desk.backgroundInputChangesScreen = false
        await harness.observe()
        await #expect(throws: DesktopExecutorError.unconfirmedBackgroundInput) {
            _ = try await harness.executor.performBackgroundClick(
                target: try buttonTarget(harness), pid: 4242, at: DesktopPoint(x: 160, y: 135), token: harness.executor.epoch
            )
        }
        #expect(harness.desk.postedEvents.count == 1, "one postToPid event and no HID retry")
        #expect(harness.executor.counters.hidPosts == 0)
        #expect(harness.executor.counters.pointerMoves == 0)
    }

    @Test func backgroundKeysAreATierRefusedUnderSecureInputAndCountedApart() throws {
        let harness = InputSeamHarness()
        defer { harness.tearDown() }
        try harness.executor.postInput(.backgroundChord(pid: 4242, chord: "tab"))
        try harness.executor.postInput(.backgroundText(pid: 4242, text: "hi"))
        #expect(harness.executor.counters.pidPosts == 2)
        #expect(harness.executor.counters.hidPosts == 0)
        harness.desk.secureInputEnabled = true
        #expect(throws: (any Error).self) { try harness.executor.postInput(.backgroundChord(pid: 4242, chord: "tab")) }
        #expect(harness.desk.postedEvents.count == 2)
    }

    // MARK: Takeover monitor (G6)

    @Test func ownEventsAreIgnoredByTheTakeoverMonitor() {
        let harness = InputSeamHarness()
        defer { harness.tearDown() }
        var tookOver = 0
        harness.executor.onTakeover = { tookOver += 1 }
        harness.executor.armTakeoverMonitor(mode: .sensitive)
        harness.desk.observer.emit(.mouseMoved(to: DesktopPoint(x: 900, y: 600), userData: DriveInputAttribution.eventTag))
        harness.desk.observer.emit(.mouseButton(at: DesktopPoint(x: 900, y: 600), userData: DriveInputAttribution.eventTag))
        harness.desk.observer.emit(.key(code: 0, aimedAtZeusPanel: false, userData: DriveInputAttribution.eventTag))
        #expect(tookOver == 0)
        #expect(harness.executor.takeoverState == .none)
    }

    @Test func aRealMoveOverSixPointsPausesTheRunAndStopsPostingAtOnce() throws {
        let harness = InputSeamHarness()
        defer { harness.tearDown() }
        var tookOver = 0
        harness.executor.onTakeover = { tookOver += 1 }
        harness.executor.armTakeoverMonitor(mode: .sensitive)
        let start = harness.desk.pointerLocation()
        harness.desk.observer.emit(.mouseMoved(to: DesktopPoint(x: start.x + 4, y: start.y), userData: nil))
        #expect(tookOver == 0, "4 pt is inside the limit")
        harness.desk.observer.emit(.mouseMoved(to: DesktopPoint(x: start.x + 9, y: start.y), userData: nil))
        #expect(tookOver == 1)
        #expect(harness.executor.takeoverState == .tookControl(.pointerMoved))
        #expect(throws: DesktopExecutorError.cancelled) { try harness.executor.postInput(.scroll(dy: 100)) }
        #expect(harness.desk.postedEvents.isEmpty)
        // The monitor disarms itself: a second report does not fire the callback again.
        harness.desk.observer.emit(.mouseButton(at: start, userData: nil))
        #expect(tookOver == 1)
    }

    @Test func aClickOrAKeyNotAimedAtAZeusPanelPausesTheRun() {
        for input in [DesktopObservedInput.mouseButton(at: DesktopPoint(x: 1, y: 1), userData: nil),
                      .key(code: 0, aimedAtZeusPanel: false, userData: nil)] {
            let harness = InputSeamHarness()
            defer { harness.tearDown() }
            var tookOver = 0
            harness.executor.onTakeover = { tookOver += 1 }
            harness.executor.armTakeoverMonitor(mode: .sensitive)
            harness.desk.observer.emit(.key(code: 0, aimedAtZeusPanel: true, userData: nil))
            #expect(tookOver == 0, "typing in a Zeus panel is not a takeover")
            harness.desk.observer.emit(input)
            #expect(tookOver == 1, "\(input)")
        }
    }

    @Test func disarmingStopsTheObserverAndTheOldPollIsGone() {
        let harness = InputSeamHarness()
        defer { harness.tearDown() }
        harness.executor.armTakeoverMonitor(mode: .sensitive)
        #expect(harness.desk.observer.isRunning)
        harness.executor.disarmTakeoverMonitor()
        #expect(!harness.desk.observer.isRunning)
        #expect(harness.desk.observer.startCount == 1)
    }

    @Test func resumeClearsATakeoverButNeverAStop() {
        let harness = InputSeamHarness()
        defer { harness.tearDown() }
        harness.executor.handleTakeover(reason: .pointerMoved)
        #expect(harness.desk.poster.gate.killFlag.isTripped)
        #expect(harness.executor.resumeAfterTakeover())
        #expect(harness.executor.takeoverState == .none)
        #expect(!harness.desk.poster.gate.killFlag.isTripped)
        harness.executor.requestStop(source: .button)
        #expect(!harness.executor.resumeAfterTakeover(), "a stop is final, there is no auto-resume")
        #expect(harness.executor.takeoverState == .stopped)
        #expect(harness.desk.poster.gate.killFlag.isTripped)
    }

    // MARK: Escape (G6)

    private func makeController(_ harness: InputSeamHarness, stops: StopLog, reviewOpen: Bool = false) -> DesktopStopController {
        DesktopStopController(
            executor: harness.executor,
            stopRun: { stops.stops += 1 },
            cancelReview: { stops.reviewCancels += 1 },
            isReviewOpen: { reviewOpen }
        )
    }

    @MainActor final class StopLog { var stops = 0; var reviewCancels = 0 }

    @Test func escapeIsConsumedWhileBusyAndTwiceStops() {
        let harness = InputSeamHarness()
        defer { harness.tearDown() }
        let log = StopLog()
        let controller = makeController(harness, stops: log)
        controller.runActiveChanged(true)
        #expect(harness.desk.escapeInterceptor.isRunning)
        #expect(harness.desk.escapeInterceptor.press(atMs: 0) == true, "the first Escape is consumed, not passed to the app")
        #expect(log.stops == 0)
        #expect(harness.desk.escapeInterceptor.press(atMs: 500) == true)
        #expect(log.stops == 1)
        #expect(harness.executor.takeoverState == .stopped)
        controller.runActiveChanged(false)
        #expect(!harness.desk.escapeInterceptor.isRunning)
        #expect(harness.desk.escapeInterceptor.press(atMs: 2_000) == false, "idle: Escape goes to the app")
    }

    @Test func aSingleEscapeCancelsAnOpenReviewCard() {
        let harness = InputSeamHarness()
        defer { harness.tearDown() }
        let log = StopLog()
        let controller = makeController(harness, stops: log, reviewOpen: true)
        controller.runActiveChanged(true)
        #expect(harness.desk.escapeInterceptor.press(atMs: 0) == true)
        #expect(log.reviewCancels == 1)
        #expect(log.stops == 0)
    }

    @Test func theStopControlReportsTakeoverToItsObserverAndResumes() {
        let harness = InputSeamHarness()
        defer { harness.tearDown() }
        let controller = makeController(harness, stops: StopLog())
        var seen: [DesktopTakeoverState] = []
        controller.onTakeoverStateChange = { seen.append($0) }
        let control: any DesktopStopControl = controller
        harness.executor.handleTakeover(reason: .key)
        #expect(control.takeoverState == .tookControl(.key))
        #expect(control.resume())
        #expect(control.takeoverState == .none)
        control.stop(source: .shortcut)
        #expect(control.takeoverState == .stopped)
        #expect(seen == [.tookControl(.key), .none, .stopped])
    }

    // MARK: Stop acknowledgement (ZEUS-LIVE-DESIGN section 6)

    @Test func stopMarksRequestedThenAckAfterTheKillFlagAndNothingIsPostedAfterIt() throws {
        let harness = InputSeamHarness()
        defer { harness.tearDown() }
        harness.desk.advanceClock(byMs: 50)
        try harness.executor.postInput(.scroll(dy: 100))
        harness.executor.requestStop(source: .escape)
        #expect(harness.desk.poster.gate.killFlag.isTripped)
        for event in Self.everyEvent where !event.isRelease {
            #expect(throws: DesktopExecutorError.cancelled) { try harness.executor.postInput(event) }
        }
        #expect(harness.desk.postedEvents == [.scroll(dy: 100)], "nothing was posted after the kill flag")
        let trace = try #require(harness.finishedTrace())
        let requested = try #require(trace.ms(.stopRequested))
        let ack = try #require(trace.ms(.stopAck))
        #expect(requested <= ack)
        #expect(Double(ack - requested) <= DesktopLatencyBudget.stopAck.p50Ms)
    }

    @Test func theRealStopPathMeetsTheAckBudgetOnTheWallClock() {
        let harness = InputSeamHarness()
        defer { harness.tearDown() }
        var samplesMs: [Double] = []
        for _ in 0..<200 {
            harness.desk.poster.gate.killFlag.reset()
            let start = ContinuousClock.now
            harness.executor.requestStop(source: .escape)
            let elapsed = ContinuousClock.now - start
            samplesMs.append(Double(elapsed.components.attoseconds) / 1e15 + Double(elapsed.components.seconds) * 1000)
        }
        samplesMs.sort()
        let p50 = samplesMs[samplesMs.count / 2]
        let p95 = samplesMs[Int(Double(samplesMs.count) * 0.95)]
        print("[L3-STOP-ACK] p50_ms=\(p50) p95_ms=\(p95) n=\(samplesMs.count)")
        #expect(p50 <= DesktopLatencyBudget.stopAck.p50Ms, "p50 \(p50) ms")
        #expect(p95 <= DesktopLatencyBudget.stopAck.p95Ms, "p95 \(p95) ms")
    }
}
}

private extension DesktopInputEvent {
    /// A release of a held button is the one event a stop still lets through.
    var isRelease: Bool { if case .mouseUp = self { true } else { false } }
}
