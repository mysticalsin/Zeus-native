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
        executor.lastSyntheticKeyUptime = 0
        let counter = reviews
        DesktopActionReviewController.shared.testingDeclinesWithoutOverride = true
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
        DesktopActionReviewController.shared.testingDeclinesWithoutOverride = false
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
    ]

    @Test func everyEventThroughThePosterCarriesZeusTagAndIsCounted() throws {
        let desk = SyntheticDesktop()
        var counters = DesktopRunCounters()
        for event in Self.everyEvent { try desk.poster.post(event, counters: &counters) }
        #expect(desk.poster.recorded.count == Self.everyEvent.count)
        #expect(desk.poster.recorded.allSatisfy { $0.tag == DriveInputAttribution.eventTag })
        // HID posts: every event goes through the HID tap. There is no postToPid tier.
        #expect(counters.hidPosts == 8)
        // Pointer events: move, down, drag, up and the click. A scroll and keys move nothing.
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

    // MARK: The monitor stays armed for the whole of execute

    /// Runs `steps` and calls `interrupt` once, from inside the first post.
    private func execute(
        _ steps: [DesktopActionStep], on harness: InputSeamHarness, afterFirstPost interrupt: @escaping @MainActor () -> Void
    ) async -> (any Error)? {
        harness.desk.onPost = { [harness] _ in
            harness.desk.onPost = nil
            interrupt()
        }
        do {
            _ = try await harness.executor.execute(steps: steps, localOnly: false)
            return nil
        } catch {
            return error
        }
    }

    @Test func aClickKeyOrScrollDuringExecuteStopsZeusWithoutAPointerMove() async {
        let inputs: [(DesktopObservedInput, DesktopTakeoverReason)] = [
            (.mouseButton(at: DesktopPoint(x: 700, y: 450), userData: nil), .click),
            (.key(code: 0, aimedAtZeusPanel: false, userData: nil), .key),
            (.scroll(userData: nil, isMomentum: false), .scroll),
        ]
        for (input, reason) in inputs {
            let harness = InputSeamHarness()
            defer { harness.tearDown() }
            await harness.observe()
            let steps = [DesktopActionStep(action: .scroll, dy: 300), DesktopActionStep(action: .scroll, dy: -300)]
            let error = await execute(steps, on: harness) { harness.desk.observer.emit(input) }
            #expect(error as? DesktopExecutorError == .tookControl, "\(reason)")
            #expect(harness.executor.takeoverState == .tookControl(reason))
            #expect(harness.desk.postedEvents == [.scroll(dy: 300)], "\(reason): the second step never posted")
            #expect(!harness.desk.observer.isRunning)
        }
    }

    @Test func aKeyWhileZeusTypesStopsAfterTheCurrentChunk() async {
        let harness = InputSeamHarness()
        defer { harness.tearDown() }
        await harness.observe()
        let step = DesktopActionStep(action: .type, text: String(repeating: "synthetic ", count: 10))
        let error = await execute([step], on: harness) {
            harness.desk.observer.emit(.key(code: 0, aimedAtZeusPanel: false, userData: nil))
        }
        #expect(error as? DesktopExecutorError == .tookControl)
        #expect(harness.desk.postedEvents.count == 1, "the person's key is seen inside Zeus's own typing")
    }

    @Test func theMonitorIsArmedDuringExecuteWithNoPointerPollAndDisarmedOnEveryExit() async {
        let harness = InputSeamHarness()
        defer { harness.tearDown() }
        await harness.observe()
        var armed: [Bool] = []
        var polled: [Bool] = []
        let look: @MainActor () -> Void = {
            armed.append(harness.desk.observer.isRunning)
            polled.append(harness.executor.takeoverPollTask != nil)
        }
        let finished = await execute([DesktopActionStep(action: .scroll, dy: 300)], on: harness, afterFirstPost: look)
        #expect(finished == nil)
        #expect(!harness.desk.observer.isRunning, "disarmed after a run that finished")
        let failed = await execute([InputSeamHarness.dragStep], on: harness) { harness.desk.driveRunning = true }
        #expect(failed != nil)
        #expect(!harness.desk.observer.isRunning, "disarmed after a run that threw")
        #expect(armed == [true])
        #expect(polled == [false], "Zeus's own moves would trip a pointer poll")
    }

    @Test func theMonitorIsDisarmedWhileTheReviewCardIsOpenAndArmedAgainAfter() async {
        let harness = InputSeamHarness()
        defer { harness.tearDown() }
        await harness.observe()
        var armedInReview: [Bool] = []
        DesktopActionReviewController.shared.approvalOverride = { _ in
            armedInReview.append(harness.desk.observer.isRunning)
            return true
        }
        var armedAtPost = false
        let error = await execute([InputSeamHarness.dragStep], on: harness) { armedAtPost = harness.desk.observer.isRunning }
        #expect(error == nil, "\(String(describing: error))")
        #expect(armedInReview == [false], "the person's Approve click is not a takeover")
        #expect(armedAtPost)
        #expect(!harness.desk.observer.isRunning)
    }

    @Test func withNoEventTapTheOldChecksRemainAndTheStatusSaysProtectionIsReduced() async throws {
        let harness = InputSeamHarness()
        defer { harness.tearDown() }
        harness.desk.observer.available = false
        await harness.observe()
        var statuses: [String] = []
        _ = try await harness.executor.execute(steps: [DesktopActionStep(action: .scroll, dy: 300)], localOnly: false) { statuses.append($0) }
        #expect(harness.executor.executionProtectionReduced)
        #expect(!statuses.isEmpty && statuses.allSatisfy { $0.contains(DesktopCopilotExecutor.reducedProtectionNote) })
        #expect(harness.executor.takeoverPollTask == nil)
        harness.desk.observer.available = true
        statuses = []
        _ = try await harness.executor.execute(steps: [DesktopActionStep(action: .scroll, dy: 300)], localOnly: false) { statuses.append($0) }
        #expect(!harness.executor.executionProtectionReduced)
        #expect(statuses.allSatisfy { !$0.contains(DesktopCopilotExecutor.reducedProtectionNote) })
    }

    // MARK: No action after a stop

    @Test func aKillFlagSetByAnotherThreadStopsTheRunBeforeTheNextAction() async {
        let harness = InputSeamHarness()
        defer { harness.tearDown() }
        await harness.observe()
        // The Escape tap sets the flag on its own thread. The main actor has not heard of the stop yet.
        DesktopActionReviewController.shared.approvalOverride = { _ in
            harness.desk.poster.gate.killFlag.trip()
            return true
        }
        let click = DesktopActionStep(action: .click, x: 111, y: 150)
        for step in [click, InputSeamHarness.dragStep] {
            await #expect(throws: DesktopExecutorError.cancelled) {
                _ = try await harness.executor.execute(steps: [step], localOnly: false)
            }
            harness.desk.poster.gate.killFlag.reset()
        }
        #expect(harness.desk.postedEvents.isEmpty)
        #expect(harness.desk.pressedControlIDs.isEmpty)
    }

    @Test func theRealScannerAsksTheKillFlagRightBeforeAXPress() throws {
        var url = URL(fileURLWithPath: "\(#filePath)")
        while url.lastPathComponent != "Tests" { url.deleteLastPathComponent() }
        url.deleteLastPathComponent()
        let source = try String(contentsOf: url.appendingPathComponent("Sources/Zeus/DesktopCopilot/DesktopAXScanner.swift"), encoding: .utf8)
        let lines = source.components(separatedBy: "\n")
        let perform = try #require(lines.firstIndex { $0.contains("AXUIElementPerformAction(") })
        #expect(lines[perform - 1].contains("mayPress()"), "nothing may come between the check and the press")
    }

    @Test func aDragKilledMidWayIsCancelledWithEscapeAndNeverDropped() async throws {
        let harness = try await dragInterrupted { $0.desk.poster.gate.killFlag.trip() }
        defer { harness.tearDown() }
        expectReleasedAtTheEnd(harness)
        let tail = Array(harness.desk.postedEvents.suffix(2))
        #expect(tail.first == .chord("escape"), "the app cancels the drag before the button goes up")
        let end = DesktopCoordinateSpace.screenPoint(normalizedX: 600, normalizedY: 320, in: harness.desk.displayBounds)
        #expect(tail.last != .mouseUp(at: end), "the item was not dropped at the target")
    }

    // MARK: Double Escape, wiring and latency

    @Test func escapeWorksDuringAToolCallAndTheStoppingPressNeverReachesTheApp() async {
        let harness = InputSeamHarness()
        defer { harness.tearDown() }
        let log = StopLog()
        let controller = makeController(harness, stops: log)
        await harness.observe()
        var consumed: [Bool] = []
        // No `runActiveChanged`: a live tool call executes with no agent run around it.
        _ = await execute([DesktopActionStep(action: .scroll, dy: 300)], on: harness) {
            #expect(harness.desk.escapeInterceptor.isRunning)
            let now = harness.desk.nowMs()
            consumed.append(harness.desk.escapeInterceptor.press(atMs: now))
            consumed.append(harness.desk.escapeInterceptor.press(atMs: now + 200))
            consumed.append(harness.desk.escapeInterceptor.press(atMs: now + 300))
        }
        #expect(consumed == [true, true, true])
        #expect(harness.executor.takeoverState == .stopped)
        #expect(log.stops == 1)
        _ = controller
    }

    @Test func theEscapeTapStaysUntilTheStopHasSettled() async {
        let harness = InputSeamHarness()
        defer { harness.tearDown() }
        let controller = makeController(harness, stops: StopLog())
        controller.runActiveChanged(true)
        let now = harness.desk.nowMs()
        _ = harness.desk.escapeInterceptor.press(atMs: now)
        _ = harness.desk.escapeInterceptor.press(atMs: now + 100)
        controller.runActiveChanged(false)
        #expect(harness.desk.escapeInterceptor.press(atMs: now + 200), "a repeat of the stopping press stays with Zeus")
        for _ in 0..<20 where harness.desk.escapeInterceptor.isRunning { await Task.yield() }
        #expect(!harness.desk.escapeInterceptor.isRunning, "the tap goes once the window is over")
    }

    @Test func theSharedStopControllerHearsTheReviewCardOpen() {
        let harness = InputSeamHarness()
        let controller = DesktopStopController.shared
        controller.runActiveChanged(true)
        defer {
            DesktopActionReviewController.shared.onReviewingChanged?(false)
            controller.runActiveChanged(false)
            harness.tearDown()
        }
        DesktopActionReviewController.shared.onReviewingChanged?(true)
        _ = harness.desk.escapeInterceptor.press(atMs: 0)
        _ = harness.desk.escapeInterceptor.press(atMs: 100)
        #expect(harness.executor.takeoverState == .none, "with a card open, Escape cancels the card and never stops")
    }

    @Test func eventArrivalToStopMeetsTheAckBudgetOnTheWallClock() async throws {
        let harness = InputSeamHarness()
        defer { harness.tearDown() }
        harness.desk.useWallClock = true
        var samplesMs: [Double] = []
        for _ in 0..<50 {
            harness.executor.beginUserRun()
            await harness.observe()
            _ = await execute([DesktopActionStep(action: .scroll, dy: 300)], on: harness) {
                let arrivedAtMs = harness.desk.nowMs()
                harness.desk.observer.emit(.key(code: 0, aimedAtZeusPanel: false, userData: nil), atMs: arrivedAtMs)
                if harness.desk.poster.gate.killFlag.isTripped { samplesMs.append(harness.desk.nowMs() - arrivedAtMs) }
            }
        }
        #expect(samplesMs.count == 50, "every arrival stopped a running executor")
        samplesMs.sort()
        let p50 = try #require(samplesMs.isEmpty ? nil : samplesMs[samplesMs.count / 2])
        let p95 = samplesMs[Int(Double(samplesMs.count) * 0.95)]
        print("[L3-EVENT-TO-STOP] p50_ms=\(p50) p95_ms=\(p95) n=\(samplesMs.count)")
        #expect(p50 <= DesktopLatencyBudget.stopAck.p50Ms, "p50 \(p50) ms")
        #expect(p95 <= DesktopLatencyBudget.stopAck.p95Ms, "p95 \(p95) ms")
    }

    // MARK: Stop acknowledgement (ZEUS-LIVE-DESIGN section 6)

    @Test func stopRequestedIsTheEventTimeAndAckIsAfterTheKillFlagOnDistinctFakeClockTimes() throws {
        let harness = InputSeamHarness()
        defer { harness.tearDown() }
        harness.desk.advanceClock(byMs: 50)
        try harness.executor.postInput(.scroll(dy: 100))
        let detectedAtMs = harness.desk.nowMs()
        harness.desk.advanceClock(byMs: 7)
        harness.executor.requestStop(source: .escape, detectedAtMs: detectedAtMs)
        #expect(harness.desk.poster.gate.killFlag.isTripped)
        for event in Self.everyEvent where !event.isRelease {
            #expect(throws: DesktopExecutorError.cancelled) { try harness.executor.postInput(event) }
        }
        #expect(harness.desk.postedEvents == [.scroll(dy: 100)], "nothing was posted after the kill flag")
        let trace = try #require(harness.finishedTrace())
        let requested = try #require(trace.ms(.stopRequested))
        let ack = try #require(trace.ms(.stopAck))
        #expect(ack - requested == 7, "the figure is the event waiting for Zeus, not the cost of one lock")
        #expect(requested < ack)
    }

    @Test func aStopThatAnotherThreadAlreadyAcknowledgedKeepsThatAckTime() throws {
        let harness = InputSeamHarness()
        defer { harness.tearDown() }
        let detectedAtMs = harness.desk.nowMs()
        harness.desk.advanceClock(byMs: 2)
        let ackedAtMs = harness.desk.nowMs()
        harness.desk.advanceClock(byMs: 30)
        harness.executor.requestStop(source: .escape, detectedAtMs: detectedAtMs, acknowledgedAtMs: ackedAtMs)
        let trace = try #require(harness.finishedTrace())
        #expect(try #require(trace.ms(.stopAck)) - (try #require(trace.ms(.stopRequested))) == 2, "the main-actor hop is not part of the acknowledgement")
    }

    @Test func aStopDuringARunAcknowledgesWithinTheBudgetAndNothingPostsAfterIt() async throws {
        let harness = InputSeamHarness()
        defer { harness.tearDown() }
        await harness.observe()
        harness.desk.onPost = { [harness] _ in
            harness.desk.onPost = nil
            #expect(harness.executor.isExecuting, "the stop lands on a non-idle executor")
            let detectedAtMs = harness.desk.nowMs()
            harness.desk.advanceClock(byMs: 3)
            harness.executor.requestStop(source: .escape, detectedAtMs: detectedAtMs)
        }
        await #expect(throws: DesktopExecutorError.cancelled) {
            _ = try await harness.executor.execute(
                steps: [DesktopActionStep(action: .scroll, dy: 300), DesktopActionStep(action: .scroll, dy: -300)], localOnly: false
            )
        }
        #expect(harness.desk.postedEvents == [.scroll(dy: 300)], "the second step never posted")
        let trace = try #require(harness.finishedTrace())
        let span = try #require(trace.ms(.stopAck)) - (try #require(trace.ms(.stopRequested)))
        #expect(span == 3)
        #expect(Double(span) <= DesktopLatencyBudget.stopAck.p50Ms)
    }

    @Test func requestStopCostMeetsTheAckBudgetMidRunOnTheWallClock() async throws {
        let harness = InputSeamHarness()
        defer { harness.tearDown() }
        harness.desk.useWallClock = true
        var samplesMs: [Double] = []
        for _ in 0..<100 {
            harness.executor.beginUserRun()
            await harness.observe()
            harness.desk.onPost = { [harness] _ in
                harness.desk.onPost = nil
                let detectedAtMs = harness.desk.nowMs()
                harness.executor.requestStop(source: .escape, detectedAtMs: detectedAtMs)
                samplesMs.append(harness.desk.nowMs() - detectedAtMs)
            }
            _ = try? await harness.executor.execute(steps: [DesktopActionStep(action: .scroll, dy: 300)], localOnly: false)
        }
        #expect(samplesMs.count == 100, "every iteration stopped a running executor")
        samplesMs.sort()
        let p50 = samplesMs[samplesMs.count / 2]
        let p95 = samplesMs[Int(Double(samplesMs.count) * 0.95)]
        print("[L3-REQUEST-STOP-COST] p50_ms=\(p50) p95_ms=\(p95) n=\(samplesMs.count) (cost of one synchronous requestStop, detectedAtMs set at the call; not event-to-ack latency)")
        #expect(p50 <= DesktopLatencyBudget.stopAck.p50Ms, "p50 \(p50) ms")
        #expect(p95 <= DesktopLatencyBudget.stopAck.p95Ms, "p95 \(p95) ms")
    }

    // MARK: Stop is final (finding 5)

    @Test func aLateToolCallAfterAStopRefusesAndTheStopStaysFinal() async throws {
        let harness = InputSeamHarness()
        defer { harness.tearDown() }
        await harness.observe()
        harness.executor.requestStop(source: .button)
        await #expect(throws: DesktopExecutorError.cancelled) {
            _ = try await harness.executor.execute(steps: [DesktopActionStep(action: .scroll, dy: 300)], localOnly: false)
        }
        #expect(harness.desk.postedEvents.isEmpty)
        #expect(harness.executor.takeoverState == .stopped, "a straggling call does not clear the stop")
        #expect(harness.desk.poster.gate.killFlag.isTripped)
        harness.executor.beginUserRun()
        await harness.observe()
        _ = try await harness.executor.execute(steps: [DesktopActionStep(action: .scroll, dy: 300)], localOnly: false)
        #expect(harness.desk.postedEvents == [.scroll(dy: 300)], "a new request from the person starts clean")
    }

    @Test func aTakeoverIsNeverAutoResumedByAToolCallAndANewUserRunClearsIt() async throws {
        let harness = InputSeamHarness()
        defer { harness.tearDown() }
        await harness.observe()
        harness.executor.handleTakeover(reason: .key)
        for _ in 0..<2 {
            await #expect(throws: DesktopExecutorError.tookControl) {
                _ = try await harness.executor.execute(steps: [DesktopActionStep(action: .scroll, dy: 300)], localOnly: false)
            }
        }
        #expect(harness.executor.takeoverState == .tookControl(.key), "only Resume or a new user run clears it")
        #expect(harness.desk.postedEvents.isEmpty)
        harness.executor.beginUserRun()
        #expect(harness.executor.takeoverState == .none)
        #expect(!harness.desk.poster.gate.killFlag.isTripped)
    }

    // MARK: A takeover caught inside execute (finding 4)

    @Test func aTakeoverCaughtInsideExecuteSetsTheKillFlagTheStateAndTheStopAck() async throws {
        let harness = InputSeamHarness()
        defer { harness.tearDown() }
        var tookOver = 0
        harness.executor.onTakeover = { tookOver += 1 }
        await harness.observe()
        harness.desk.onPost = { [harness] _ in
            harness.desk.onPost = nil
            harness.desk.pointer = DesktopPoint(x: harness.desk.pointer.x + 200, y: harness.desk.pointer.y)
        }
        await #expect(throws: DesktopExecutorError.tookControl) {
            _ = try await harness.executor.execute(
                steps: [DesktopActionStep(action: .scroll, dy: 300), DesktopActionStep(action: .scroll, dy: -300)], localOnly: false
            )
        }
        #expect(harness.executor.takeoverState == .tookControl(.pointerMoved))
        #expect(harness.desk.poster.gate.killFlag.isTripped)
        #expect(tookOver == 1)
        #expect(harness.desk.postedEvents == [.scroll(dy: 300)])
        let trace = try #require(harness.finishedTrace())
        #expect(trace.ms(.stopRequested) != nil)
        #expect(trace.ms(.stopAck) != nil, "the takeover wrote stop_ack like any other stop")
        await #expect(throws: DesktopExecutorError.tookControl) {
            _ = try await harness.executor.execute(steps: [DesktopActionStep(action: .scroll, dy: 300)], localOnly: false)
        }
    }

    // MARK: One stop, one set of marks (finding 6)

    @Test func aVoiceOnlyStopWritesNoDesktopStopMarks() throws {
        let harness = InputSeamHarness()
        defer { harness.tearDown() }
        let log = StopLog()
        let controller = makeController(harness, stops: log)
        #expect(!controller.isRunActive)
        controller.stop(source: .voice)
        #expect(log.stops == 1)
        let trace = try #require(harness.finishedTrace())
        #expect(trace.ms(.stopRequested) == nil)
        #expect(trace.ms(.stopAck) == nil)
        #expect(!trace.hasDesktopMarks, "a plain voice turn did not become a desktop line")
    }

    @Test func oneStopThroughTheControllerRunsRequestStopOnceWithTheRealRunFlag() throws {
        let harness = InputSeamHarness()
        defer { harness.tearDown() }
        let executor = harness.executor
        // The shared controller's stopRun goes to the agent, whose stop() calls requestStop itself.
        let controller = DesktopStopController(
            executor: executor,
            stopRun: { executor.requestStop(source: .user, desktopRunActive: true) },
            cancelReview: {},
            isReviewOpen: { false }
        )
        controller.runActiveChanged(true)
        let epochBefore = executor.epoch
        harness.desk.advanceClock(byMs: 5)
        controller.stop(source: .button)
        #expect(executor.epoch == epochBefore + 1, "the run was cancelled once, not once per caller")
        let trace = try #require(harness.finishedTrace())
        #expect(trace.ms(.stopRequested) != nil && trace.ms(.stopAck) != nil)
    }

    // MARK: Escape without the global tap (finding 11)

    @Test func withoutTheTapASingleEscapeStopsABusyRunAsItDidBefore() {
        let harness = InputSeamHarness()
        defer { harness.tearDown() }
        harness.desk.escapeInterceptor.available = false
        let log = StopLog()
        let controller = makeController(harness, stops: log)
        controller.runActiveChanged(true)
        #expect(!harness.desk.escapeInterceptor.isRunning, "no Accessibility, no tap")
        let outcome = controller.handleEscape(atMs: 0, runActive: true)
        #expect(outcome == .stop)
        #expect(log.stops == 1)
        #expect(harness.executor.takeoverState == .stopped)
    }

    @Test func withTheTapRunningTheBarsLocalMonitorStillUsesTheTwoPressRule() {
        let harness = InputSeamHarness()
        defer { harness.tearDown() }
        let log = StopLog()
        let controller = makeController(harness, stops: log)
        controller.runActiveChanged(true)
        #expect(controller.handleEscape(atMs: 0, runActive: true) == .armStop)
        #expect(log.stops == 0)
    }

    // MARK: Takeover without the tap (finding 3)

    @Test func whenTheTapCannotStartThePointerPollKeepsTakeoverAlive() async throws {
        let harness = InputSeamHarness()
        defer { harness.tearDown() }
        harness.desk.observer.available = false
        var tookOver = 0
        harness.executor.onTakeover = { tookOver += 1 }
        harness.executor.armTakeoverMonitor(mode: .sensitive)
        #expect(harness.executor.takeoverSource == .pointerPoll)
        harness.desk.pointer = DesktopPoint(x: harness.desk.pointer.x + 120, y: harness.desk.pointer.y)
        try await Task.sleep(for: .milliseconds(400))
        #expect(tookOver == 1, "takeover during a model wait is not silently lost")
        #expect(harness.executor.takeoverState == .tookControl(.pointerMoved))
        #expect(harness.desk.poster.gate.killFlag.isTripped)
    }

    @Test func whenTheTapStartsThereIsNoPoll() {
        let harness = InputSeamHarness()
        defer { harness.tearDown() }
        harness.executor.armTakeoverMonitor(mode: .sensitive)
        #expect(harness.executor.takeoverSource == .eventTap)
        harness.executor.disarmTakeoverMonitor()
        #expect(harness.executor.takeoverSource == nil)
    }

    @Test func theSystemObserverNeverTouchesTheTapWithoutAPermissionAlreadyGranted() {
        let observer = SystemInputObserver(listenEventAccess: { false }, accessibilityTrusted: { false })
        #expect(observer.start { _, _ in } == false, "no preflight, no tapCreate, so no system prompt")
        observer.stop()
    }

    // MARK: Pure CGEvent decisions (finding 10), constructed and never posted

    private static func mouseEvent(_ type: CGEventType, x: Double, y: Double = 0, tag: Int64? = nil) throws -> CGEvent {
        let event = try #require(CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: CGPoint(x: x, y: y), mouseButton: .left))
        if let tag { event.setIntegerValueField(.eventSourceUserData, value: tag) }
        return event
    }

    private static func keyEvent(_ code: CGKeyCode, tag: Int64? = nil, flags: CGEventFlags = [], autorepeat: Bool = false) throws -> CGEvent {
        let event = try #require(CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: true))
        event.flags = flags
        if let tag { event.setIntegerValueField(.eventSourceUserData, value: tag) }
        if autorepeat { event.setIntegerValueField(.keyboardEventAutorepeat, value: 1) }
        return event
    }

    @Test func aConstructedZeusTaggedEventIsIgnoredAndAnUntaggedMoveOverSixPointsIsATakeover() throws {
        var classifier = DesktopTakeoverClassifier(mode: .sensitive, initialPointer: DesktopPoint(x: 100, y: 0), atMs: 0)
        let own = try Self.mouseEvent(.mouseMoved, x: 900, tag: DriveInputAttribution.eventTag)
        let ownInput = try #require(SystemInputObserver.observedInput(type: .mouseMoved, event: own, keyAimedAtZeusPanel: false))
        #expect(ownInput == .mouseMoved(to: DesktopPoint(x: 900, y: 0), userData: DriveInputAttribution.eventTag))
        #expect(classifier.observe(ownInput, atMs: 1) == nil, "own tag ignored")
        let ownClick = try Self.mouseEvent(.leftMouseDown, x: 900, tag: DriveInputAttribution.eventTag)
        #expect(classifier.observe(try #require(SystemInputObserver.observedInput(type: .leftMouseDown, event: ownClick, keyAimedAtZeusPanel: false)), atMs: 2) == nil)
        let ownKey = try Self.keyEvent(0, tag: DriveInputAttribution.eventTag)
        #expect(classifier.observe(try #require(SystemInputObserver.observedInput(type: .keyDown, event: ownKey, keyAimedAtZeusPanel: false)), atMs: 3) == nil)

        let atLimit = try Self.mouseEvent(.mouseMoved, x: 906)
        #expect(classifier.observe(try #require(SystemInputObserver.observedInput(type: .mouseMoved, event: atLimit, keyAimedAtZeusPanel: false)), atMs: 4) == nil, "6 pt from the anchor is inside")
        let over = try Self.mouseEvent(.mouseMoved, x: 907)
        #expect(classifier.observe(try #require(SystemInputObserver.observedInput(type: .mouseMoved, event: over, keyAimedAtZeusPanel: false)), atMs: 5) == .pointerMoved)
    }

    @Test func aConstructedClickAndKeyAreTakeoversUnlessAimedAtAZeusPanel() throws {
        var classifier = DesktopTakeoverClassifier(mode: .sensitive, initialPointer: DesktopPoint(x: 0, y: 0), atMs: 0)
        let key = try Self.keyEvent(0)
        #expect(classifier.observe(try #require(SystemInputObserver.observedInput(type: .keyDown, event: key, keyAimedAtZeusPanel: true)), atMs: 1) == nil)
        #expect(classifier.observe(try #require(SystemInputObserver.observedInput(type: .keyDown, event: key, keyAimedAtZeusPanel: false)), atMs: 2) == .key)
        let click = try Self.mouseEvent(.rightMouseDown, x: 5)
        #expect(classifier.observe(try #require(SystemInputObserver.observedInput(type: .rightMouseDown, event: click, keyAimedAtZeusPanel: false)), atMs: 3) == .click)
        let timeout = try Self.keyEvent(0)
        #expect(SystemInputObserver.observedInput(type: .tapDisabledByTimeout, event: timeout, keyAimedAtZeusPanel: false) == nil)
    }

    private func decide(_ event: CGEvent, state: DesktopEscapeState, kill: DesktopKillFlag, atMs: Double, previous: inout Bool) -> DesktopEscapeTapDecision {
        DesktopEscapeTapLogic.decide(type: .keyDown, event: event, state: state, killFlag: kill, lastPressWasConsumed: &previous, atMs: atMs, ackClock: { atMs })
    }

    @Test func theEscapeTapConsumesEscapeOnlyWhileARunIsActive() throws {
        let state = DesktopEscapeState()
        let kill = DesktopKillFlag()
        var previous = false
        let escape = try Self.keyEvent(53)
        let idle = decide(escape, state: state, kill: kill, atMs: 0, previous: &previous)
        #expect(!idle.consume && idle.report == nil, "idle: Escape goes to the app")
        state.runActive = true
        let busy = decide(escape, state: state, kill: kill, atMs: 10, previous: &previous)
        #expect(busy.consume)
        #expect(busy.report?.outcome == .armStop)
        #expect(!kill.isTripped)
        let other = decide(try Self.keyEvent(0), state: state, kill: kill, atMs: 20, previous: &previous)
        #expect(!other.consume, "only Escape")
        let modified = decide(try Self.keyEvent(53, flags: .maskCommand), state: state, kill: kill, atMs: 30, previous: &previous)
        #expect(!modified.consume, "Cmd+Escape is the system's")
    }

    @Test func theEscapeTapIgnoresZeusOwnEscapeEvenWhileARunIsActive() throws {
        let state = DesktopEscapeState()
        state.runActive = true
        var previous = false
        let own = try Self.keyEvent(53, tag: DriveInputAttribution.eventTag)
        let decision = decide(own, state: state, kill: DesktopKillFlag(), atMs: 0, previous: &previous)
        #expect(!decision.consume && decision.report == nil)
    }

    @Test func twoEscapesStopAndTheKillFlagIsSetRightInTheDecision() throws {
        let state = DesktopEscapeState()
        state.runActive = true
        let kill = DesktopKillFlag()
        var previous = false
        _ = decide(try Self.keyEvent(53), state: state, kill: kill, atMs: 100, previous: &previous)
        let second = decide(try Self.keyEvent(53), state: state, kill: kill, atMs: 400, previous: &previous)
        #expect(second.consume)
        #expect(second.report?.outcome == .stop)
        #expect(second.report?.eventMs == 400)
        #expect(second.report?.acknowledgedAtMs == 400)
        #expect(kill.isTripped, "the stop bites on the tap's thread, with no main-actor hop")
    }

    @Test func aSingleEscapeCancelsAnOpenReviewWithoutTrippingTheKillFlag() throws {
        let state = DesktopEscapeState()
        state.runActive = true
        state.reviewOpen = true
        let kill = DesktopKillFlag()
        var previous = false
        let decision = decide(try Self.keyEvent(53), state: state, kill: kill, atMs: 0, previous: &previous)
        #expect(decision.consume)
        #expect(decision.report?.outcome == .cancelReview)
        #expect(!kill.isTripped)
    }

    @Test func aKeyRepeatOfAConsumedEscapeIsConsumedToo() throws {
        let state = DesktopEscapeState()
        state.runActive = true
        let kill = DesktopKillFlag()
        var previous = false
        _ = decide(try Self.keyEvent(53), state: state, kill: kill, atMs: 0, previous: &previous)
        let repeated = decide(try Self.keyEvent(53, autorepeat: true), state: state, kill: kill, atMs: 20, previous: &previous)
        #expect(repeated.consume)
        #expect(repeated.report == nil, "a repeat is not another press")
    }

    @Test func theEscapeDecisionDoesNotNeedTheMainActor() async throws {
        let outcome = await Task.detached { () -> DesktopEscapeTapDecision? in
            let state = DesktopEscapeState()
            state.runActive = true
            var previous = false
            guard let event = CGEvent(keyboardEventSource: nil, virtualKey: 53, keyDown: true) else { return nil }
            return DesktopEscapeTapLogic.decide(type: .keyDown, event: event, state: state, killFlag: DesktopKillFlag(), lastPressWasConsumed: &previous, atMs: 0, ackClock: { 0 })
        }.value
        #expect(outcome?.consume == true)
    }

    // MARK: Tap teardown (finding 2)

    private final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private var value = 0
        var count: Int { lock.withLock { value } }
        func bump() { lock.withLock { value += 1 } }
    }

    private final class Queue: @unchecked Sendable {
        private let lock = NSLock()
        private var blocks: [@Sendable () -> Void] = []
        func add(_ block: @escaping @Sendable () -> Void) { lock.withLock { blocks.append(block) } }
        var count: Int { lock.withLock { blocks.count } }
        func runAll() { let pending = lock.withLock { let b = blocks; blocks = []; return b }; pending.forEach { $0() } }
    }

    @Test func aDeferredTeardownWaitsForTheNextRunLoopTurnAndRunsOnce() {
        let teardowns = Counter()
        let queue = Queue()
        let lifecycle = DesktopTapLifecycle(teardown: { teardowns.bump() }, schedule: { queue.add($0) })
        lifecycle.invalidateDeferred()
        lifecycle.invalidateDeferred()
        #expect(teardowns.count == 0, "not inside the tap's own callback")
        queue.runAll()
        #expect(teardowns.count == 1)
        lifecycle.invalidateNow()
        #expect(teardowns.count == 1, "idempotent")
        #expect(lifecycle.isInvalidated)
    }

    @Test func droppingATapWithoutStoppingItStillInvalidatesIt() {
        let teardowns = Counter()
        do {
            _ = DesktopTapLifecycle(teardown: { teardowns.bump() }, schedule: { _ in })
        }
        #expect(teardowns.count == 1, "the deinit safety net for the unretained refcon")
    }

    // MARK: Aborted drag (finding 9)

    @Test func anAbortedDragSendsATaggedEscapeBeforeTheReleaseSoItIsNotADrop() async throws {
        let interrupts: [(String, @MainActor (InputSeamHarness) -> Void)] = [
            ("cancel", { $0.executor.cancel() }),
            ("stop", { $0.executor.requestStop(source: .user) }),
            ("takeover", { $0.executor.handleTakeover(reason: .click) }),
            ("error", { $0.desk.driveRunning = true }),
        ]
        for (name, interrupt) in interrupts {
            let harness = try await dragInterrupted(by: interrupt)
            defer { harness.tearDown() }
            let recorded = harness.desk.poster.recorded
            guard recorded.count >= 2 else { Issue.record("\(name): nothing posted"); continue }
            let lastTwo = recorded.suffix(2).map(\.event)
            guard case .mouseUp = lastTwo[1] else { Issue.record("\(name): the last event must be the release, got \(lastTwo)"); continue }
            #expect(lastTwo[0] == .chord("escape"), "\(name): Escape goes first")
            #expect(recorded.allSatisfy { $0.tag == DriveInputAttribution.eventTag }, "\(name): every event is Zeus-tagged")
            #expect(harness.desk.poster.gate.heldButton == nil, "\(name)")
        }
    }

    @Test func aCompletedDragSendsNoEscape() async throws {
        let harness = InputSeamHarness()
        defer { harness.tearDown() }
        await harness.observe()
        _ = try await harness.executor.execute(steps: [InputSeamHarness.dragStep], localOnly: false)
        #expect(!harness.desk.postedEvents.contains(.chord("escape")), "a finished drag is a drop, on purpose")
    }

    // MARK: Re-review round (findings 1 to 9)

    // Finding 1: the drag-abort Escape goes only to the app the drag started in.

    @Test func thePosterRecordsTheFrontmostAppAtMouseDownAndClearsItAtMouseUp() throws {
        let poster = RecordingInputPoster()
        var counters = DesktopRunCounters()
        poster.frontmostPID = 7
        try poster.post(.mouseDown(at: DesktopPoint(x: 1, y: 1)), counters: &counters)
        #expect(poster.gate.heldButtonFrontmostPID == 7)
        poster.frontmostPID = 8
        try poster.post(.mouseDragged(to: DesktopPoint(x: 2, y: 2)), counters: &counters)
        #expect(poster.gate.heldButtonFrontmostPID == 7, "the app the press landed in, not the one in front now")
        try poster.post(.mouseUp(at: DesktopPoint(x: 2, y: 2)), counters: &counters)
        #expect(poster.gate.heldButtonFrontmostPID == nil)
    }

    @Test func releasingADragSendsTheAbortEscapeOnlyWhileTheSameAppIsInFrontAndZeusIsNot() throws {
        struct Case { let name: String; let frontmostNow: pid_t?; let pidAtDown: pid_t?; let zeusActive: Bool; let escape: Bool }
        let cases = [
            Case(name: "same app in front", frontmostNow: 7, pidAtDown: 7, zeusActive: false, escape: true),
            Case(name: "the person switched app", frontmostNow: 9, pidAtDown: 7, zeusActive: false, escape: false),
            Case(name: "Zeus is active", frontmostNow: 7, pidAtDown: 7, zeusActive: true, escape: false),
            Case(name: "no frontmost app at mouse down", frontmostNow: 7, pidAtDown: nil, zeusActive: false, escape: false),
            Case(name: "no frontmost app now", frontmostNow: nil, pidAtDown: 7, zeusActive: false, escape: false),
        ]
        for c in cases {
            let poster = RecordingInputPoster()
            var counters = DesktopRunCounters()
            poster.frontmostPID = c.pidAtDown
            try poster.post(.mouseDown(at: DesktopPoint(x: 1, y: 1)), counters: &counters)
            poster.frontmostPID = c.frontmostNow
            poster.zeusActive = c.zeusActive
            let sentAbort = poster.releaseHeldButton(counters: &counters)
            let events = poster.recorded.map(\.event)
            #expect(sentAbort == c.escape, "\(c.name)")
            #expect(events.contains(.chord("escape")) == c.escape, "\(c.name)")
            guard case .mouseUp = events.last else { Issue.record("\(c.name): the button must always be released"); continue }
            #expect(poster.gate.heldButton == nil && poster.gate.heldButtonFrontmostPID == nil, "\(c.name)")
        }
    }

    @Test func aDragThatCannotBeEscapedGoesBackToItsStartUnlessAnotherAppCoversIt() throws {
        let start = DesktopPoint(x: 1, y: 1)
        let carried = DesktopPoint(x: 50, y: 60)
        // Who owns the window at the start point now, and where the button must come up.
        let cases: [(owner: pid_t?, release: DesktopPoint)] = [(nil, start), (7, start), (9, carried)]
        for c in cases {
            let poster = RecordingInputPoster()
            var counters = DesktopRunCounters()
            poster.frontmostPID = 7
            try poster.post(.mouseDown(at: start), counters: &counters)
            try poster.post(.mouseDragged(to: carried), counters: &counters)
            poster.frontmostPID = 9
            poster.windowOwnerAtPoint = c.owner
            poster.gate.killFlag.trip()
            let sentAbort = poster.releaseHeldButton(counters: &counters)
            #expect(!sentAbort)
            let events = poster.recorded.map(\.event)
            #expect(events.last == .mouseUp(at: c.release), "owner \(String(describing: c.owner))")
            #expect(!events.contains(.chord("escape")))
            #expect(poster.gate.heldButton == nil && poster.gate.heldButtonOrigin == nil)
        }
    }

    @Test func anInterruptedDragReleasesWithoutAnEscapeWhenThePersonMovedToAnotherApp() async throws {
        let harness = try await dragInterrupted {
            $0.desk.poster.frontmostPID = 9999
            $0.executor.handleTakeover(reason: .click)
        }
        defer { harness.tearDown() }
        expectReleasedAtTheEnd(harness)
        #expect(!harness.desk.postedEvents.contains(.chord("escape")), "the person's app never gets Zeus's Escape")
        #expect(harness.executor.lastSyntheticKeyUptime == 0, "no key was posted, so nothing to discount")
    }

    // Finding 3: the abort Escape is Zeus's key, not the person's.

    @Test func theAbortEscapeIsRecordedAsAZeusKeySoItIsNotReadAsAPersonTyping() async throws {
        let harness = try await dragInterrupted { $0.executor.requestStop(source: .user) }
        defer { harness.tearDown() }
        #expect(harness.desk.postedEvents.contains(.chord("escape")))
        let recordedAt = harness.executor.lastSyntheticKeyUptime
        let nowSeconds = harness.desk.nowMs() / 1000.0
        #expect(recordedAt > 0 && nowSeconds - recordedAt < 0.5, "the abort Escape stamped the Zeus key time")
        // The system's last key-down is that very Escape.
        harness.desk.secondsSinceKeyDown = nowSeconds - recordedAt
        #expect(harness.desk.secondsSinceKeyDown < 0.032)
        #expect(!harness.executor.userRecentlyTyped(), "the key the system just saw is the abort Escape")
        // A key that came well after Zeus's own is a person's.
        harness.desk.advanceClock(byMs: 500)
        harness.desk.secondsSinceKeyDown = 0.002
        #expect(harness.executor.userRecentlyTyped())
    }

    // Finding 2: the bar's local Escape monitor ignores Zeus's own Escape.

    private static func escapeNSEvent(tag: Int64?, code: CGKeyCode = 53, flags: CGEventFlags = []) throws -> NSEvent {
        try #require(NSEvent(cgEvent: try keyEvent(code, tag: tag, flags: flags)))
    }

    @Test func theBarsLocalEscapeMonitorLeavesZeusTaggedEscapeAlone() throws {
        let asked = Counter()
        let handler = DesktopCopilotBarController.escapeHandler(shouldConsumeEscape: { asked.bump(); return true })
        let own = try Self.escapeNSEvent(tag: DriveInputAttribution.eventTag)
        #expect(handler(own) === own, "Zeus's own Escape passes through")
        #expect(asked.count == 0, "and never reaches the stop logic")
        let person = try Self.escapeNSEvent(tag: nil)
        #expect(handler(person) == nil, "a person's Escape is consumed when the bar wants it")
        #expect(asked.count == 1)
        let other = try Self.escapeNSEvent(tag: nil, code: 0)
        #expect(handler(other) === other)
        let modified = try Self.escapeNSEvent(tag: nil, flags: .maskCommand)
        #expect(handler(modified) === modified)
        #expect(asked.count == 1)
    }

    // Finding 4: a start that times out leaves no tap behind.

    private final class TapLog: @unchecked Sendable {
        private let lock = NSLock()
        private var ports: [CFMachPort] = []
        private var disables = 0
        func makePort() -> CFMachPort? {
            let port = CFMachPortCreate(kCFAllocatorDefault, { _, _, _, _ in }, nil, nil)
            if let port { lock.withLock { ports.append(port) } }
            return port
        }
        func setEnabled(_ on: Bool) { if !on { lock.withLock { disables += 1 } } }
        var created: Int { lock.withLock { ports.count } }
        var disabled: Int { lock.withLock { disables } }
        var allInvalid: Bool { lock.withLock { !ports.isEmpty && ports.allSatisfy { !CFMachPortIsValid($0) } } }
    }

    private func waitUntil(_ what: String, timeout: Duration = .seconds(3), _ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + timeout
        while !condition() {
            guard ContinuousClock.now < deadline else { Issue.record("timed out waiting for \(what)"); return }
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    private func environment(_ log: TapLog, creationDelay: TimeInterval) -> DesktopEscapeTapEnvironment {
        DesktopEscapeTapEnvironment(
            isTrusted: { true },
            createTap: { _, _, _ in
                if creationDelay > 0 { Thread.sleep(forTimeInterval: creationDelay) }
                return log.makePort()
            },
            setEnabled: { _, on in log.setEnabled(on) }
        )
    }

    @Test func aStartThatTimesOutDoesNotLeaveATapRunningWithNoOwner() async throws {
        let log = TapLog()
        let interceptor = SystemEscapeInterceptor(environment: environment(log, creationDelay: 0.4), startTimeout: 0.05)
        let started = interceptor.start(state: DesktopEscapeState(), killFlag: DesktopKillFlag()) { _ in }
        #expect(started == false, "the wait ran out")
        try await waitUntil("the late tap to be torn down") { log.allInvalid }
        #expect(log.created == 1)
        #expect(log.disabled >= 1, "disabled before it was invalidated")
    }

    @Test func aStartThatSucceedsKeepsTheTapUntilItIsStopped() async throws {
        let log = TapLog()
        let interceptor = SystemEscapeInterceptor(environment: environment(log, creationDelay: 0), startTimeout: 2)
        #expect(interceptor.start(state: DesktopEscapeState(), killFlag: DesktopKillFlag()) { _ in } == true)
        #expect(log.created == 1 && !log.allInvalid, "owned and live")
        interceptor.stop()
        try await waitUntil("the stopped tap to be invalidated") { log.allInvalid }
    }

    @Test func noTapIsCreatedWithoutAccessibility() {
        let log = TapLog()
        let env = DesktopEscapeTapEnvironment(isTrusted: { false }, createTap: { _, _, _ in log.makePort() }, setEnabled: { _, _ in })
        let interceptor = SystemEscapeInterceptor(environment: env, startTimeout: 0.05)
        #expect(interceptor.start(state: DesktopEscapeState(), killFlag: DesktopKillFlag()) { _ in } == false)
        #expect(log.created == 0)
    }

    // Finding 5: the event clock conversion is a pure function and a fallback is counted.

    private static let nowMs = 5_000_000.0
    private static let intel = DesktopEventClock.Timebase(numer: 1, denom: 1)
    private static let appleSilicon = DesktopEventClock.Timebase(numer: 125, denom: 3)

    @Test func eventTimestampsMapToUptimeMsOnBothTimebases() throws {
        let eventMs = Self.nowMs - 12
        let nanoseconds = UInt64(eventMs * 1_000_000)
        let ticks = UInt64(eventMs * 1_000_000 * 3 / 125)
        let intel = try #require(DesktopEventClock.convert(timestamp: nanoseconds, timebase: Self.intel, nowMs: Self.nowMs))
        #expect(abs(intel - eventMs) < 0.001, "1/1 timebase: ticks are nanoseconds")
        let silicon = try #require(DesktopEventClock.convert(timestamp: ticks, timebase: Self.appleSilicon, nowMs: Self.nowMs))
        #expect(abs(silicon - eventMs) < 0.001, "125/3 timebase: mach ticks times 125/3 is nanoseconds")
        let rawNs = try #require(DesktopEventClock.convert(timestamp: nanoseconds, timebase: Self.appleSilicon, nowMs: Self.nowMs))
        #expect(abs(rawNs - eventMs) < 0.001, "a timestamp already in nanoseconds is still read as uptime")
    }

    @Test func anUntrustworthyEventTimestampIsRejectedByTheConversion() {
        let future = UInt64((Self.nowMs + 50) * 1_000_000)
        let ancient = UInt64((Self.nowMs - 2_500) * 1_000_000)
        #expect(DesktopEventClock.convert(timestamp: future, timebase: Self.intel, nowMs: Self.nowMs) == nil)
        #expect(DesktopEventClock.convert(timestamp: ancient, timebase: Self.intel, nowMs: Self.nowMs) == nil)
        #expect(DesktopEventClock.convert(timestamp: 0, timebase: Self.intel, nowMs: Self.nowMs) == nil)
        #expect(DesktopEventClock.convert(timestamp: 12_345, timebase: Self.appleSilicon, nowMs: Self.nowMs) == nil, "boot-relative garbage")
    }

    @Test func aFallbackToNowIsCountedAndAGoodTimestampIsNot() throws {
        let before = DesktopEventClock.fallbackCount
        let good = UInt64((Self.nowMs - 5) * 1_000_000)
        let resolved = DesktopEventClock.resolve(timestamp: good, timebase: Self.intel, nowMs: Self.nowMs)
        #expect(abs(resolved - (Self.nowMs - 5)) < 0.001)
        #expect(DesktopEventClock.fallbackCount == before)
        #expect(DesktopEventClock.resolve(timestamp: 0, timebase: Self.intel, nowMs: Self.nowMs) == Self.nowMs)
        #expect(DesktopEventClock.fallbackCount == before + 1)
    }

    @Test func theStopReportCarriesTheFallbackCount() {
        let harness = InputSeamHarness()
        defer { harness.tearDown() }
        _ = DesktopEventClock.resolve(timestamp: 0, timebase: Self.intel, nowMs: Self.nowMs)
        harness.executor.requestStop(source: .escape)
        #expect(harness.executor.counters.eventTimeFallbacks == DesktopEventClock.fallbackCount)
        #expect(harness.executor.counters.eventTimeFallbacks >= 1)
    }

    // Finding 7: a takeover is timed from the event the observer saw.

    @Test func aTakeoverCarriesTheObservedEventTimeIntoTheStopMarks() throws {
        let inputs: [(String, DesktopObservedInput)] = [
            ("key", .key(code: 0, aimedAtZeusPanel: false, userData: nil)),
            ("click", .mouseButton(at: DesktopPoint(x: 1, y: 1), userData: nil)),
            ("move", .mouseMoved(to: DesktopPoint(x: 5_000, y: 5_000), userData: nil)),
        ]
        for (name, input) in inputs {
            let harness = InputSeamHarness()
            defer { harness.tearDown() }
            harness.executor.armTakeoverMonitor(mode: .sensitive)
            harness.desk.advanceClock(byMs: 100)
            let eventAtMs = harness.desk.nowMs()
            harness.desk.advanceClock(byMs: 30)
            harness.desk.observer.emit(input, atMs: eventAtMs)
            guard case .tookControl = harness.executor.takeoverState else { Issue.record("\(name): no takeover"); continue }
            let trace = try #require(harness.finishedTrace())
            let requested = try #require(trace.ms(.stopRequested))
            let ack = try #require(trace.ms(.stopAck))
            #expect(ack - requested == 30, "\(name): detected at the event, acknowledged 30 ms later")
        }
    }

    @Test func aTakeoverWithoutAnEventTimeIsTimedFromNow() throws {
        let harness = InputSeamHarness()
        defer { harness.tearDown() }
        harness.executor.armTakeoverMonitor(mode: .sensitive)
        harness.desk.observer.emit(.key(code: 0, aimedAtZeusPanel: false, userData: nil))
        let trace = try #require(harness.finishedTrace())
        #expect(try #require(trace.ms(.stopAck)) - (try #require(trace.ms(.stopRequested))) == 0)
    }

    // Finding 8: beginUserLiveSession.

    @Test func aNewLiveSessionClearsALatchedTakeoverAndAStop() {
        let harness = InputSeamHarness()
        defer { harness.tearDown() }
        let agent = DesktopCopilotAgent.shared
        harness.executor.handleTakeover(reason: .click)
        #expect(harness.executor.takeoverState == .tookControl(.click) && harness.desk.poster.gate.killFlag.isTripped)
        agent.beginUserLiveSession()
        #expect(harness.executor.takeoverState == .none)
        #expect(!harness.desk.poster.gate.killFlag.isTripped)
        harness.executor.requestStop(source: .button)
        #expect(harness.executor.takeoverState == .stopped)
        agent.beginUserLiveSession()
        #expect(harness.executor.takeoverState == .none, "a new request from the person is the one thing that clears a stop")
        #expect(!harness.desk.poster.gate.killFlag.isTripped)
    }

    @Test func aNewLiveSessionDoesNothingWhileARunIsInFlight() {
        let harness = InputSeamHarness()
        defer { harness.tearDown() }
        let agent = DesktopCopilotAgent.shared
        agent.testingSetRunning(true)
        defer { agent.testingSetRunning(false) }
        harness.executor.requestStop(source: .button)
        agent.beginUserLiveSession()
        #expect(harness.executor.takeoverState == .stopped)
        #expect(harness.desk.poster.gate.killFlag.isTripped)
    }

    @Test func aNewLiveSessionDoesNothingWhileTheExecutorIsExecuting() async throws {
        let harness = InputSeamHarness()
        defer { harness.tearDown() }
        await harness.observe()
        var inside: (DesktopTakeoverState, Bool, Bool)?
        harness.desk.onPost = { [harness] _ in
            harness.desk.onPost = nil
            harness.executor.setTakeoverState(.tookControl(.key))
            harness.desk.poster.gate.killFlag.trip()
            DesktopCopilotAgent.shared.beginUserLiveSession()
            inside = (harness.executor.takeoverState, harness.desk.poster.gate.killFlag.isTripped, harness.executor.isExecuting)
        }
        _ = try? await harness.executor.execute(steps: [DesktopActionStep(action: .scroll, dy: 300)], localOnly: false)
        #expect(inside?.2 == true, "the call landed mid-execution")
        #expect(inside?.0 == .tookControl(.key))
        #expect(inside?.1 == true)
    }

    // Finding 9: the fallback poll's key window covers its sampling interval.

    @Test func everyPollsKeyWindowIsWiderThanItsSamplingInterval() {
        for intervalMs in [DesktopCopilotExecutor.takeoverPollIntervalMs, DesktopCopilotExecutor.axPressPollIntervalMs] {
            let window = DesktopCopilotExecutor.keyWindow(forPollIntervalMs: intervalMs)
            #expect(window >= Double(intervalMs) / 1000.0 + 0.020, "\(intervalMs) ms poll: a key pressed just after a sample must still be fresh at the next one")
        }
    }

    @Test func theFallbackPollTreatsAKeyFromBetweenTwoSamplesAsATakeover() async throws {
        let harness = InputSeamHarness()
        defer { harness.tearDown() }
        harness.desk.observer.available = false
        harness.desk.secondsSinceKeyDown = 0.050
        harness.executor.armTakeoverMonitor(mode: .sensitive)
        #expect(harness.executor.takeoverSource == .pointerPoll)
        #expect(!harness.executor.userRecentlyTyped(), "older than the old 32 ms window")
        try await waitUntil("the poll to see the key") { harness.executor.takeoverState == .tookControl(.key) }
        #expect(harness.desk.poster.gate.killFlag.isTripped)
    }

    @Test func theFallbackPollIgnoresAKeyOlderThanItsWindow() async throws {
        let harness = InputSeamHarness()
        defer { harness.tearDown() }
        harness.desk.observer.available = false
        harness.desk.secondsSinceKeyDown = 0.5
        harness.executor.armTakeoverMonitor(mode: .sensitive)
        try await Task.sleep(for: .milliseconds(300))
        #expect(harness.executor.takeoverState == .none)
    }

}
}

private extension DesktopInputEvent {
    /// A release of a held button is the one event a stop still lets through.
    var isRelease: Bool { if case .mouseUp = self { true } else { false } }
}
