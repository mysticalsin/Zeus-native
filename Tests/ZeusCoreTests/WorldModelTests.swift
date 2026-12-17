import Foundation
import Testing
import ZeusCore

/// A clock the tests move by hand. The model never reads the wall clock.
final class WorldTestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Double
    init(startMs: Double = 1_000) { value = startMs }
    var ms: Double { lock.withLock { value } }
    func advance(byMs delta: Double) { lock.withLock { value += delta } }
}

final class ClockReadCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0
    var count: Int { lock.withLock { value } }
    func bump() { lock.withLock { value += 1 } }
}

func worldControl(_ id: String, _ name: String, role: DesktopControlRole = .button, x: Double = 100, y: Double = 100) -> DesktopRawControl {
    DesktopRawControl(id: id, role: role, name: name, x: x, y: y, width: 80, height: 30)
}

func worldWalk(
    pid: Int32 = 100,
    window: String = "win-a",
    controls: [DesktopRawControl],
    unnamed: [DesktopRawControl] = [],
    extra: [WorldRawElement] = [],
    focus: WorldFocus? = nil
) -> WorldWalk {
    WorldWalk(
        pid: pid,
        windowID: window,
        windowBounds: DesktopRect(x: 0, y: 0, width: 1000, height: 800),
        snapshot: DesktopControlSnapshot(windowID: window, controls: controls, unnamedControls: unnamed),
        extraElements: extra,
        focus: focus
    )
}

/// Counts walks so a test can tell a cache hit from a re-walk.
final class WorldWalkCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    var walks: Int { lock.withLock { count } }
    func bump() { lock.withLock { count += 1 } }
}

struct AlwaysSameChecker: WorldIdentityChecker {
    let answer: Bool
    let calls: WorldWalkCounter
    func isSameElement(_ element: WorldElement, windowID: String) async -> Bool {
        calls.bump()
        return answer
    }
}

@Suite("World model")
struct WorldModelTests {
    private func makeModel(_ clock: WorldTestClock, maxAgeMs: Double = 3_000, changeLog: Int = 32) -> WorldModel {
        WorldModel(limits: .init(maxAgeMs: maxAgeMs, changeLogCapacity: changeLog), nowMs: { clock.ms })
    }

    // MARK: Revisions

    @Test func revisionsOnlyGoUpAndOnlyWhenTheStateChanges() async {
        let clock = WorldTestClock()
        let model = makeModel(clock)
        var seen: [UInt64] = [await model.revision]
        _ = await model.ingest(walk: worldWalk(controls: [worldControl("a", "Save")]))
        seen.append(await model.revision)
        _ = await model.ingest(walk: worldWalk(controls: [worldControl("a", "Save")]))
        seen.append(await model.revision)
        _ = await model.ingest(walk: worldWalk(controls: [worldControl("a", "Save"), worldControl("b", "Share")]))
        seen.append(await model.revision)
        await model.ingest(notifications: [WorldNotification(kind: .windowCreated, pid: 100)])
        seen.append(await model.revision)
        #expect(seen == seen.sorted(), "never decreases")
        #expect(seen[0] == 0)
        #expect(seen[1] == 1)
        #expect(seen[2] == 1, "an identical re-walk changes nothing")
        #expect(seen[3] == 2)
        #expect(seen[4] == 3)
    }

    @Test func aBatchOfNotificationsBumpsTheRevisionOnce() async {
        let model = makeModel(WorldTestClock())
        _ = await model.ingest(walk: worldWalk(controls: [worldControl("a", "Save")]))
        let before = await model.revision
        await model.ingest(notifications: (0..<50).map { _ in WorldNotification(kind: .valueChanged, pid: 100) })
        #expect(await model.revision == before + 1)
    }

    @Test func stableRefsSurviveAReWalkAndNewElementsGetNewRefs() async {
        let model = makeModel(WorldTestClock())
        _ = await model.ingest(walk: worldWalk(controls: [worldControl("a", "Save")]))
        let first = await model.lookup(id: "a")?.ref
        _ = await model.ingest(walk: worldWalk(controls: [worldControl("a", "Save", x: 130), worldControl("b", "Share")]))
        #expect(await model.lookup(id: "a")?.ref == first)
        let second = await model.lookup(id: "b")?.ref
        #expect(second != nil && second != first)
        #expect(await model.lookup(ref: second ?? "")?.id == "b")
    }

    @Test func theStateHoldsWindowsFocusAndTheLastKChanges() async {
        let model = makeModel(WorldTestClock(), changeLog: 4)
        let focus = WorldFocus(role: "textfield", name: "Search", isSecure: false)
        _ = await model.ingest(walk: worldWalk(controls: [worldControl("a", "Save")], focus: focus))
        let state = await model.state()
        #expect(state.windows.count == 1)
        #expect(state.windows[0].id == "win-a")
        #expect(state.focus == focus)
        for index in 0..<10 {
            _ = await model.ingest(walk: worldWalk(controls: [worldControl("a", "Save \(index)")]))
        }
        #expect(await model.recentChanges().count == 4, "only the last K are kept")
        #expect(await model.delta(since: 0) == nil, "a gap older than the log has no delta")
        let revision = await model.revision
        let recent = await model.delta(since: revision - 1)
        #expect(recent?.toRevision == revision)
    }

    // MARK: Freshness and the age limit

    @Test func aFreshObservedWindowIsServedFromTheCacheWithoutWalking() async {
        let clock = WorldTestClock()
        let model = makeModel(clock)
        let counter = WorldWalkCounter()
        await model.setObserving(pid: 100, true)
        await model.setFrontmost(pid: 100)
        let walker: @Sendable () async -> WorldWalk? = {
            counter.bump()
            return worldWalk(controls: [worldControl("a", "Save")])
        }
        let first = await model.read(frontmostPID: 100, walk: walker)
        let second = await model.read(frontmostPID: 100, walk: walker)
        #expect(first.source == .walk)
        #expect(second.source == .cache)
        #expect(counter.walks == 1)
        #expect(second.snapshot?.controls.map(\.id) == ["a"])
        #expect(second.snapshot?.windowID == "win-a")
    }

    @Test func theAgeLimitForcesAReWalk() async {
        let clock = WorldTestClock()
        let model = makeModel(clock, maxAgeMs: 3_000)
        let counter = WorldWalkCounter()
        await model.setObserving(pid: 100, true)
        await model.setFrontmost(pid: 100)
        let walker: @Sendable () async -> WorldWalk? = {
            counter.bump()
            return worldWalk(controls: [worldControl("a", "Save")])
        }
        _ = await model.read(frontmostPID: 100, walk: walker)
        clock.advance(byMs: 2_999)
        #expect(await model.read(frontmostPID: 100, walk: walker).source == .cache)
        clock.advance(byMs: 2)
        let aged = await model.read(frontmostPID: 100, walk: walker)
        #expect(aged.source == .walk)
        #expect(counter.walks == 2)
        #expect(await model.read(frontmostPID: 100, walk: walker).source == .cache, "the re-walk restarts the clock")
    }

    @Test func anUnobservedWindowIsAlwaysWalked() async {
        let model = makeModel(WorldTestClock())
        let counter = WorldWalkCounter()
        await model.setFrontmost(pid: 100)
        let walker: @Sendable () async -> WorldWalk? = {
            counter.bump()
            return worldWalk(controls: [worldControl("a", "Save")])
        }
        _ = await model.read(frontmostPID: 100, walk: walker)
        _ = await model.read(frontmostPID: 100, walk: walker)
        #expect(counter.walks == 2, "with no observer nothing can tell the cache it went stale")
    }

    // MARK: Invalidation

    @Test func structuralNotificationsInvalidateButAFocusMoveDoesNot() async {
        let model = makeModel(WorldTestClock())
        let counter = WorldWalkCounter()
        await model.setObserving(pid: 100, true)
        await model.setFrontmost(pid: 100)
        let walker: @Sendable () async -> WorldWalk? = {
            counter.bump()
            return worldWalk(controls: [worldControl("a", "Save")])
        }
        _ = await model.read(frontmostPID: 100, walk: walker)
        await model.ingest(notifications: [WorldNotification(kind: .focusedElementChanged, pid: 100)])
        #expect(await model.read(frontmostPID: 100, walk: walker).source == .cache, "focus moves no rectangle")
        // A value change is structural: a scroll changes values and moves every rect under the pointer.
        let structural: [WorldNotification.Kind] = [
            .valueChanged, .windowCreated, .windowDestroyed, .focusedWindowChanged, .windowGeometryChanged,
            .titleChanged, .menuOpened, .menuClosed, .layoutChanged, .sheetCreated, .rowCountChanged,
            .selectedChildrenChanged, .mainWindowChanged, .appHidden,
        ]
        for kind in structural {
            await model.ingest(notifications: [WorldNotification(kind: kind, pid: 100)])
            #expect(await model.read(frontmostPID: 100, walk: walker).source == .walk, "\(kind) must force a re-walk")
        }
    }

    @Test func onlyAFocusMoveLeavesTheWalkTrusted() {
        for kind in WorldNotification.Kind.allCases {
            #expect(WorldNotification(kind: kind, pid: 1).invalidatesWalk == (kind != .focusedElementChanged), "\(kind)")
        }
    }

    @Test func notingSyntheticInputInvalidatesEveryAppAndCostsOneRevision() async {
        let model = makeModel(WorldTestClock())
        await model.setObserving(pid: 100, true)
        await model.setObserving(pid: 200, true)
        await model.setFrontmost(pid: 100)
        _ = await model.read(frontmostPID: 100) { worldWalk(controls: [worldControl("a", "Save")]) }
        _ = await model.ingest(walk: worldWalk(pid: 200, window: "win-b", controls: [worldControl("b", "Open")]))
        let before = await model.revision
        await model.noteSyntheticInput()
        #expect(await model.revision == before + 1)
        #expect(await model.staleReason(forPID: 100) == .invalidated)
        #expect(await model.state().windows.first { $0.id == "win-b" }?.isInvalidated == true)
        let counter = WorldWalkCounter()
        let read = await model.read(frontmostPID: 100) {
            counter.bump()
            return worldWalk(controls: [worldControl("a", "Save")])
        }
        #expect(read.source == .walk)
        #expect(counter.walks == 1)
    }

    @Test func aNotificationForAnotherPidLeavesThisWindowAlone() async {
        let model = makeModel(WorldTestClock())
        await model.setObserving(pid: 100, true)
        await model.setFrontmost(pid: 100)
        _ = await model.read(frontmostPID: 100) { worldWalk(controls: [worldControl("a", "Save")]) }
        await model.ingest(notifications: [WorldNotification(kind: .windowCreated, pid: 999)])
        #expect(await model.read(frontmostPID: 100) { nil }.source == .cache)
    }

    @Test func aFrontmostPidChangeInvalidatesTheOldPidAndTheNewOne() async {
        let model = makeModel(WorldTestClock())
        let counter = WorldWalkCounter()
        await model.setObserving(pid: 100, true)
        await model.setObserving(pid: 200, true)
        await model.setFrontmost(pid: 100)
        let walkerA: @Sendable () async -> WorldWalk? = {
            counter.bump()
            return worldWalk(pid: 100, window: "win-a", controls: [worldControl("a", "Save")])
        }
        let walkerB: @Sendable () async -> WorldWalk? = {
            counter.bump()
            return worldWalk(pid: 200, window: "win-b", controls: [worldControl("b", "Open")])
        }
        _ = await model.read(frontmostPID: 100, walk: walkerA)
        // The system says another app came forward, but the caller still asks for pid 100: refuse the cache.
        await model.ingest(notifications: [WorldNotification(kind: .appActivated, pid: 200)])
        #expect(await model.read(frontmostPID: 100, walk: walkerA).source == .walk)
        let other = await model.read(frontmostPID: 200, walk: walkerB)
        #expect(other.source == .walk)
        #expect(other.snapshot?.windowID == "win-b")
        #expect(await model.state().frontmostPID == 200)
        // Coming back to pid 100 must re-walk it: it may have changed while it was behind.
        await model.ingest(notifications: [WorldNotification(kind: .appActivated, pid: 100)])
        #expect(await model.read(frontmostPID: 100, walk: walkerA).source == .walk)
    }

    @Test func aCachedWindowIsNeverServedForADifferentFrontmostPid() async {
        let model = makeModel(WorldTestClock())
        await model.setObserving(pid: 100, true)
        await model.setFrontmost(pid: 100)
        _ = await model.read(frontmostPID: 100) { worldWalk(pid: 100, controls: [worldControl("a", "Save")]) }
        let wrongApp = await model.read(frontmostPID: 300) { nil }
        #expect(wrongApp.source == .walk)
        #expect(wrongApp.snapshot == nil)
    }

    @Test func aNotificationDuringAWalkLeavesTheResultStaleForTheNextRead() async {
        let model = makeModel(WorldTestClock())
        await model.setObserving(pid: 100, true)
        await model.setFrontmost(pid: 100)
        let counter = WorldWalkCounter()
        let racing = await model.read(frontmostPID: 100) {
            // The app changes after the walk started: that walk may already be out of date.
            await model.ingest(notifications: [WorldNotification(kind: .windowCreated, pid: 100)])
            counter.bump()
            return worldWalk(controls: [worldControl("a", "Save")])
        }
        #expect(racing.snapshot?.controls.count == 1, "the caller still gets what the walk saw")
        #expect(await model.read(frontmostPID: 100) { counter.bump(); return worldWalk(controls: [worldControl("a", "Save")]) }.source == .walk)
        #expect(counter.walks == 2)
    }

    @Test func clearingTheModelForcesAReWalk() async {
        let model = makeModel(WorldTestClock())
        await model.setObserving(pid: 100, true)
        await model.setFrontmost(pid: 100)
        _ = await model.read(frontmostPID: 100) { worldWalk(controls: [worldControl("a", "Save")]) }
        await model.invalidate(pid: nil)
        #expect(await model.read(frontmostPID: 100) { worldWalk(controls: [worldControl("a", "Save")]) }.source == .walk)
    }

    // MARK: Secure fields and privacy

    @Test func secureElementsAreNeverStoredAndTheirValuesNeverAppear() async {
        let model = makeModel(WorldTestClock())
        let secure = WorldRawElement(
            id: "pw", role: "textfield", name: "Password", value: "hunter2", isSecure: true, isActionable: true,
            x: 10, y: 10, width: 200, height: 24
        )
        let plain = WorldRawElement(
            id: "q", role: "textfield", name: "Search", value: "weather", isSecure: false, isActionable: true,
            x: 10, y: 50, width: 200, height: 24
        )
        let focus = WorldFocus(role: "textfield", name: "Password", isSecure: true)
        _ = await model.ingest(walk: worldWalk(controls: [worldControl("a", "Save")], extra: [secure, plain], focus: focus))
        #expect(await model.lookup(id: "pw") == nil)
        #expect(await model.lookup(id: "q")?.value == "weather", "a plain field keeps its (filtered) value")
        let state = await model.state()
        #expect(state.focus?.isSecure == true)
        #expect(state.focus?.name == "", "a secure focus keeps no name")
        #expect(state.windows[0].secureElementsDropped == 1)
        let dump = String(describing: state)
        #expect(!dump.contains("hunter2"))
        #expect(!dump.contains("Password"))
    }

    @Test func privacyFiltersApplyToNamesAndValuesBeforeAnythingIsCached() async {
        let model = makeModel(WorldTestClock())
        let sensitive = WorldRawElement(
            id: "mail", role: "textfield", name: "Reply to", value: "alice@example.com", isSecure: false, isActionable: true,
            x: 10, y: 10, width: 100, height: 20
        )
        _ = await model.ingest(walk: worldWalk(
            controls: [
                worldControl("ok", "Save"),
                worldControl("email", "bob@example.com"),
                worldControl("token", "sk-abcdefghijklmnop"),
                worldControl("code", "Your code 123456"),
            ],
            extra: [sensitive]
        ))
        let dump = String(describing: await model.state())
        for secret in ["bob@example.com", "sk-abcdef", "123456", "alice@example.com"] {
            #expect(!dump.contains(secret), "\(secret) reached the cache")
        }
        #expect(await model.lookup(id: "ok")?.name == "Save")
        #expect(await model.lookup(id: "email")?.name == "", "the element stays, nameless")
        #expect(await model.lookup(id: "mail")?.value == nil)
    }

    // MARK: Cached reads cost no walk

    /// No wall clock here: a cached read is a dictionary lookup, so the proof is what it did not do. It never ran
    /// a walk, and it read the injected clock once per read (the age check) and nothing else.
    @Test func aCachedReadRunsNoWalkAndReadsTheInjectedClockOncePerRead() async {
        let reads = ClockReadCounter()
        let model = WorldModel(limits: .init(), nowMs: { reads.bump(); return 1_000 })
        await model.setObserving(pid: 100, true)
        await model.setFrontmost(pid: 100)
        let walks = WorldWalkCounter()
        let controls = (0..<64).map { worldControl("c\($0)", "Control \($0)", x: Double($0 * 10)) }
        let walker: @Sendable () async -> WorldWalk? = {
            walks.bump()
            return worldWalk(controls: controls)
        }
        _ = await model.read(frontmostPID: 100, walk: walker)
        let readsAfterWalk = reads.count
        let iterations = 2_000
        for _ in 0..<iterations {
            let read = await model.read(frontmostPID: 100, walk: walker)
            #expect(read.source == .cache)
        }
        #expect(walks.walks == 1, "2000 cached reads, one walk")
        #expect(reads.count - readsAfterWalk == iterations, "one clock read (the age check) per cached read")
        let before = reads.count
        for index in 0..<iterations { _ = await model.lookup(id: "c\(index % 64)") }
        #expect(reads.count == before, "a lookup is a dictionary read and never touches the clock")
    }

    // MARK: Identity at dispatch

    @Test func anIdFromAnEarlierWalkIsRefusedBeforeAnyCheck() async {
        let model = makeModel(WorldTestClock())
        _ = await model.ingest(walk: worldWalk(controls: [worldControl("old", "Save")]))
        _ = await model.ingest(walk: worldWalk(controls: [worldControl("new", "Save")]))
        let calls = WorldWalkCounter()
        let decision = await model.resolveForDispatch(
            elementID: "old", windowID: "win-a", checker: AlwaysSameChecker(answer: true, calls: calls)
        )
        #expect(decision == .refused(.unknownElement))
        #expect(calls.walks == 0)
    }

    @Test func dispatchAlwaysRunsTheIdentityRecheck() async {
        let model = makeModel(WorldTestClock())
        _ = await model.ingest(walk: worldWalk(controls: [worldControl("a", "Save")]))
        let calls = WorldWalkCounter()
        let allowed = await model.resolveForDispatch(
            elementID: "a", windowID: "win-a", checker: AlwaysSameChecker(answer: true, calls: calls)
        )
        guard case .allowed(let element) = allowed else {
            Issue.record("expected allowed, got \(allowed)")
            return
        }
        #expect(element.id == "a")
        #expect(calls.walks == 1, "the recheck is mandatory, not skipped on a cache hit")
    }

    @Test func aFailedIdentityRecheckRefusesAndInvalidatesTheWindow() async {
        let model = makeModel(WorldTestClock())
        await model.setObserving(pid: 100, true)
        await model.setFrontmost(pid: 100)
        _ = await model.read(frontmostPID: 100) { worldWalk(controls: [worldControl("a", "Save")]) }
        let calls = WorldWalkCounter()
        let decision = await model.resolveForDispatch(
            elementID: "a", windowID: "win-a", checker: AlwaysSameChecker(answer: false, calls: calls)
        )
        #expect(decision == .refused(.identityMismatch))
        #expect(await model.read(frontmostPID: 100) { worldWalk(controls: [worldControl("a", "Save")]) }.source == .walk)
    }

    @Test func dispatchIsRefusedForAWindowInvalidatedByANotification() async {
        let model = makeModel(WorldTestClock())
        _ = await model.ingest(walk: worldWalk(controls: [worldControl("a", "Save")]))
        await model.ingest(notifications: [WorldNotification(kind: .windowDestroyed, pid: 100)])
        let calls = WorldWalkCounter()
        let decision = await model.resolveForDispatch(
            elementID: "a", windowID: "win-a", checker: AlwaysSameChecker(answer: true, calls: calls)
        )
        #expect(decision == .refused(.windowChanged))
        #expect(calls.walks == 0)
        #expect(await model.authorizeDispatch(elementID: "a", windowID: "win-a") == .windowChanged)
    }

    @Test func anIdFromTheWrongWindowIsRefused() async {
        let model = makeModel(WorldTestClock())
        _ = await model.ingest(walk: worldWalk(window: "win-a", controls: [worldControl("a", "Save")]))
        #expect(await model.authorizeDispatch(elementID: "a", windowID: "win-other") == .unknownElement)
        #expect(await model.authorizeDispatch(elementID: "a", windowID: "win-a") == nil)
    }

    // MARK: Re-walk and retry on a model refusal

    @Test func aWindowChangeRefusalReWalksOnceAndRetriesBeforeGivingUp() async {
        let model = makeModel(WorldTestClock())
        _ = await model.ingest(walk: worldWalk(controls: [worldControl("a", "Save")]))
        await model.ingest(notifications: [WorldNotification(kind: .windowCreated, pid: 100)])
        let walks = WorldWalkCounter()
        let checks = WorldWalkCounter()
        let decision = await model.resolveForDispatch(
            elementID: "a", windowID: "win-a", checker: AlwaysSameChecker(answer: true, calls: checks),
            rewalk: {
                walks.bump()
                return worldWalk(controls: [worldControl("a", "Save")])
            }
        )
        guard case .allowed(let element) = decision else {
            Issue.record("a notification that arrived during a walk must not refuse a target the live check accepts: \(decision)")
            return
        }
        #expect(element.id == "a")
        #expect(walks.walks == 1, "one re-walk, not a loop")
        #expect(checks.walks == 1)
    }

    @Test func theRetryStillRefusesAnIdTheReWalkNoLongerFinds() async {
        let model = makeModel(WorldTestClock())
        _ = await model.ingest(walk: worldWalk(controls: [worldControl("a", "Save")]))
        await model.ingest(notifications: [WorldNotification(kind: .windowDestroyed, pid: 100)])
        let checks = WorldWalkCounter()
        let decision = await model.resolveForDispatch(
            elementID: "a", windowID: "win-a", checker: AlwaysSameChecker(answer: true, calls: checks),
            rewalk: { worldWalk(controls: [worldControl("other", "Share")]) }
        )
        #expect(decision == .refused(.unknownElement))
        #expect(checks.walks == 0)
    }

    @Test func aLiveIdentityMismatchIsNotRetriedWithAReWalk() async {
        let model = makeModel(WorldTestClock())
        _ = await model.ingest(walk: worldWalk(controls: [worldControl("a", "Save")]))
        let walks = WorldWalkCounter()
        let decision = await model.resolveForDispatch(
            elementID: "a", windowID: "win-a", checker: AlwaysSameChecker(answer: false, calls: WorldWalkCounter()),
            rewalk: {
                walks.bump()
                return worldWalk(controls: [worldControl("a", "Save")])
            }
        )
        #expect(decision == .refused(.identityMismatch))
        #expect(walks.walks == 0, "the live element said no; a new walk cannot change that")
    }

    @Test func aNotificationDuringTheRetryRefusesInsteadOfLooping() async {
        let model = makeModel(WorldTestClock())
        _ = await model.ingest(walk: worldWalk(controls: [worldControl("a", "Save")]))
        await model.ingest(notifications: [WorldNotification(kind: .windowCreated, pid: 100)])
        let walks = WorldWalkCounter()
        let decision = await model.resolveForDispatch(
            elementID: "a", windowID: "win-a", checker: AlwaysSameChecker(answer: true, calls: WorldWalkCounter()),
            rewalk: {
                walks.bump()
                await model.ingest(notifications: [WorldNotification(kind: .windowCreated, pid: 100)])
                return worldWalk(controls: [worldControl("a", "Save")])
            }
        )
        #expect(decision == .refused(.windowChanged))
        #expect(walks.walks == 1)
    }
}

// MARK: - Notification coalescing and the feed

/// Runs "the next run-loop turn" when the test says so.
final class ManualRunLoop: @unchecked Sendable {
    private let lock = NSLock()
    private var queued: [@Sendable () -> Void] = []
    var scheduledTurns: Int { lock.withLock { queued.count } }
    func schedule(_ work: @escaping @Sendable () -> Void) { lock.withLock { queued.append(work) } }
    func turn() {
        let work = lock.withLock { () -> [@Sendable () -> Void] in
            let taken = queued
            queued = []
            return taken
        }
        for item in work { item() }
    }
}

final class BatchRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var all: [[WorldNotification]] = []
    var batches: [[WorldNotification]] { lock.withLock { all } }
    func record(_ batch: [WorldNotification]) { lock.withLock { all.append(batch) } }
}

final class FakeNotificationSource: WorldNotificationSource, @unchecked Sendable {
    private let lock = NSLock()
    private var handler: (@Sendable (WorldNotification) -> Void)?
    private(set) var started: [Int32] = []
    private(set) var stopped: [Int32] = []
    func setHandler(_ handler: (@Sendable (WorldNotification) -> Void)?) { lock.withLock { self.handler = handler } }
    func startObserving(pid: Int32) -> Bool {
        lock.withLock { started.append(pid) }
        return true
    }
    func stopObserving(pid: Int32) { lock.withLock { stopped.append(pid) } }
    func fire(_ notification: WorldNotification) {
        let current = lock.withLock { handler }
        current?(notification)
    }
}

@Suite("World notifications")
struct WorldNotificationTests {
    @Test func manyNotificationsInOneTurnBecomeOneBatch() {
        let loop = ManualRunLoop()
        let recorder = BatchRecorder()
        let coalescer = WorldNotificationCoalescer(schedule: loop.schedule, deliver: recorder.record)
        for _ in 0..<200 { coalescer.submit(WorldNotification(kind: .valueChanged, pid: 100)) }
        coalescer.submit(WorldNotification(kind: .windowCreated, pid: 100))
        #expect(loop.scheduledTurns == 1, "one flush is scheduled however many notifications arrive")
        #expect(recorder.batches.isEmpty, "nothing is delivered before the turn ends")
        loop.turn()
        #expect(recorder.batches.count == 1)
        #expect(recorder.batches[0].map(\.kind).sorted { $0.rawValue < $1.rawValue } == [.valueChanged, .windowCreated],
                "duplicates collapse, distinct kinds survive")
    }

    @Test func aLaterTurnStartsANewBatch() {
        let loop = ManualRunLoop()
        let recorder = BatchRecorder()
        let coalescer = WorldNotificationCoalescer(schedule: loop.schedule, deliver: recorder.record)
        coalescer.submit(WorldNotification(kind: .windowCreated, pid: 100))
        loop.turn()
        coalescer.submit(WorldNotification(kind: .windowCreated, pid: 100))
        loop.turn()
        #expect(recorder.batches.count == 2)
    }

    @Test func notificationsFromDifferentPidsAreNotMerged() {
        let loop = ManualRunLoop()
        let recorder = BatchRecorder()
        let coalescer = WorldNotificationCoalescer(schedule: loop.schedule, deliver: recorder.record)
        coalescer.submit(WorldNotification(kind: .windowCreated, pid: 1))
        coalescer.submit(WorldNotification(kind: .windowCreated, pid: 2))
        loop.turn()
        #expect(recorder.batches[0].count == 2)
    }

    @Test func theFeedAppliesACoalescedBatchAsOneRevisionAndInvalidates() async {
        let clock = WorldTestClock()
        let model = WorldModel(limits: .init(), nowMs: { clock.ms })
        let source = FakeNotificationSource()
        let loop = ManualRunLoop()
        let feed = WorldFeed(source: source, model: model, schedule: loop.schedule)
        feed.observe(pid: 100)
        await feed.drain()
        #expect(source.started == [100])
        await model.setFrontmost(pid: 100)
        _ = await model.read(frontmostPID: 100) { worldWalk(controls: [worldControl("a", "Save")]) }
        let before = await model.revision
        for _ in 0..<30 { source.fire(WorldNotification(kind: .valueChanged, pid: 100)) }
        source.fire(WorldNotification(kind: .windowCreated, pid: 100))
        loop.turn()
        await feed.drain()
        #expect(await model.revision == before + 1)
        #expect(await model.read(frontmostPID: 100) { worldWalk(controls: [worldControl("a", "Save")]) }.source == .walk)
    }

    @Test func stoppingAPidStopsObservingItAndForcesWalks() async {
        let model = WorldModel(limits: .init(), nowMs: { 0 })
        let source = FakeNotificationSource()
        let feed = WorldFeed(source: source, model: model, schedule: ManualRunLoop().schedule)
        feed.observe(pid: 100)
        feed.stopObserving(pid: 100)
        await feed.drain()
        #expect(source.stopped == [100])
        await model.setFrontmost(pid: 100)
        _ = await model.read(frontmostPID: 100) { worldWalk(controls: [worldControl("a", "Save")]) }
        #expect(await model.read(frontmostPID: 100) { worldWalk(controls: [worldControl("a", "Save")]) }.source == .walk)
    }

    @Test func aClearThenAFreshWalkIsNeverMarkedInvalidated() async {
        let clock = WorldTestClock()
        let model = WorldModel(limits: .init(), nowMs: { clock.ms })
        let source = FakeNotificationSource()
        let feed = WorldFeed(source: source, model: model, schedule: ManualRunLoop().schedule)
        feed.observe(pid: 100)
        feed.setFrontmost(pid: 100)
        await feed.drain()
        _ = await model.read(frontmostPID: 100) { worldWalk(controls: [worldControl("a", "Save")]) }
        // The scanner's clear() goes through the ordered chain, then the next turn drains it before walking.
        feed.invalidate(pid: nil)
        await feed.drain()
        _ = await model.read(frontmostPID: 100) { worldWalk(controls: [worldControl("a", "Save")]) }
        #expect(await model.staleReason(forPID: 100) == nil, "an invalidation must not land after the walk it preceded")
    }

    @Test func aSyntheticInputNoteGoesThroughTheSameOrderedChain() async {
        let model = WorldModel(limits: .init(), nowMs: { 0 })
        let feed = WorldFeed(source: FakeNotificationSource(), model: model, schedule: ManualRunLoop().schedule)
        feed.observe(pid: 100)
        feed.setFrontmost(pid: 100)
        await feed.drain()
        _ = await model.read(frontmostPID: 100) { worldWalk(controls: [worldControl("a", "Save")]) }
        #expect(await model.staleReason(forPID: 100) == nil)
        feed.noteSyntheticInput()
        await feed.drain()
        #expect(await model.staleReason(forPID: 100) == .invalidated)
    }

    @Test func anAppTerminatedNotificationReachesTheFeedsTerminationHandler() async {
        let loop = ManualRunLoop()
        let model = WorldModel(limits: .init(), nowMs: { 0 })
        let source = FakeNotificationSource()
        let feed = WorldFeed(source: source, model: model, schedule: loop.schedule)
        let seen = PIDRecorder()
        feed.setAppTerminatedHandler { seen.record($0) }
        source.fire(WorldNotification(kind: .appTerminated, pid: 321))
        source.fire(WorldNotification(kind: .windowCreated, pid: 654))
        loop.turn()
        await feed.drain()
        #expect(seen.pids == [321])
    }
}

final class PIDRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var all: [Int32] = []
    var pids: [Int32] { lock.withLock { all } }
    func record(_ pid: Int32) { lock.withLock { all.append(pid) } }
}
