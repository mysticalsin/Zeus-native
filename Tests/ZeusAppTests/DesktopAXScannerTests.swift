import Foundation
import Testing
import ZeusCore
@testable import Zeus

// The AX scanner and the observer hub, driven through a fake AX source. No AXObserver, no Accessibility, no prompt.

// MARK: - Fake AX source

final class FakeAXSession: AXObserverSession, @unchecked Sendable {
    let pid: pid_t
    private let deliver: @Sendable (String) -> Void
    private let refused: Set<String>
    private let gate: (@Sendable () -> Void)?
    private let lock = NSLock()
    private var log: [(event: String, onMain: Bool)] = []

    init(pid: pid_t, refused: Set<String>, gate: (@Sendable () -> Void)?, deliver: @escaping @Sendable (String) -> Void) {
        self.pid = pid
        self.refused = refused
        self.gate = gate
        self.deliver = deliver
    }

    private func record(_ event: String) { lock.withLock { log.append((event, Thread.isMainThread)) } }
    var events: [String] { lock.withLock { log.map(\.event) } }
    func isOnMain(_ event: String) -> Bool { lock.withLock { log.first { $0.event == event }?.onMain ?? false } }
    var registeredNames: [String] { events.filter { $0.hasPrefix("register:") }.map { String($0.dropFirst(9)) } }

    func register(_ name: String) -> Bool {
        gate?()
        record("register:\(name)")
        return !refused.contains(name)
    }
    func attach() { record("attach") }
    func detach() { record("detach") }
    func unregisterAll() { record("unregisterAll") }
    func releaseContext() { record("release") }

    /// The app reports a change.
    func fire(_ name: String) { deliver(name) }
}

final class FakeAXBackend: AXObserverBackend, @unchecked Sendable {
    private let lock = NSLock()
    private var trustedValue = true
    private var refusedValue: Set<String> = []
    private var gateValue: (@Sendable () -> Void)?
    private var all: [FakeAXSession] = []

    var trusted: Bool {
        get { lock.withLock { trustedValue } }
        set { lock.withLock { trustedValue = newValue } }
    }
    var refused: Set<String> {
        get { lock.withLock { refusedValue } }
        set { lock.withLock { refusedValue = newValue } }
    }
    /// Runs inside every `register`, so a test can make registration slow or hung.
    var gate: (@Sendable () -> Void)? {
        get { lock.withLock { gateValue } }
        set { lock.withLock { gateValue = newValue } }
    }
    /// Answers "is this process still running?", asked once after the session is in the hub's table. A test uses it
    /// to make the app quit at exactly that point.
    var alive: @Sendable (pid_t) -> Bool {
        get { lock.withLock { aliveValue } }
        set { lock.withLock { aliveValue = newValue } }
    }
    private var aliveValue: @Sendable (pid_t) -> Bool = { _ in true }
    func isAlive(pid: pid_t) -> Bool { alive(pid) }
    var sessions: [FakeAXSession] { lock.withLock { all } }
    func sessions(for pid: pid_t) -> [FakeAXSession] { sessions.filter { $0.pid == pid } }

    func isTrusted() -> Bool { trusted }

    func makeSession(pid: pid_t, deliver: @escaping @Sendable (String) -> Void) -> AXObserverSession? {
        let session = FakeAXSession(pid: pid, refused: refused, gate: gate, deliver: deliver)
        lock.withLock { all.append(session) }
        return session
    }
}

/// Lets queued main-queue work (the hub's teardown) run.
@MainActor private func drainMainQueue() async {
    await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } }
}

private final class NotificationLog: @unchecked Sendable {
    private let lock = NSLock()
    private var all: [WorldNotification] = []
    var items: [WorldNotification] { lock.withLock { all } }
    func add(_ item: WorldNotification) { lock.withLock { all.append(item) } }
}

// MARK: - Hub lifecycle

@Suite("World hub lifecycle")
struct WorldHubLifecycleTests {
    @Test func anAppThatAcceptsEveryNotificationIsObservedAndItsSourceIsAttached() {
        let backend = FakeAXBackend()
        let hub = AXObserverHub(backend: backend)
        #expect(hub.startObserving(pid: 10))
        let session = backend.sessions(for: 10)[0]
        #expect(Set(session.registeredNames) == Set(AXObserverHub.observedAXNotificationNames))
        #expect(session.events.last == "attach")
        #expect(hub.watchedPIDs == [10])
    }

    @Test func anAppThatAcceptsOneNotificationOfTwelveIsNotObservable() {
        let backend = FakeAXBackend()
        backend.refused = Set(AXObserverHub.observedAXNotificationNames).subtracting(["AXFocusedUIElementChanged"])
        let hub = AXObserverHub(backend: backend)
        #expect(!hub.startObserving(pid: 10), "one accepted notification must not make the app cacheable")
        let events = backend.sessions(for: 10)[0].events
        #expect(!events.contains("attach"))
        #expect(events.suffix(2) == ["unregisterAll", "release"], "a refused session is unwound and its context released")
        #expect(hub.watchedPIDs.isEmpty)
    }

    @Test func refusingAnyOneOfTheStructuralNotificationsMakesTheAppNotObservable() {
        for name in AXObserverHub.requiredNotificationNames {
            let backend = FakeAXBackend()
            backend.refused = [name]
            let hub = AXObserverHub(backend: backend)
            #expect(!hub.startObserving(pid: 10), "\(name) is required")
        }
    }

    @Test func theDestroyedNotificationIsNotReliedOnForChildWindows() {
        let backend = FakeAXBackend()
        backend.refused = ["AXUIElementDestroyed"]
        let hub = AXObserverHub(backend: backend)
        #expect(!AXObserverHub.requiredNotificationNames.contains("AXUIElementDestroyed"))
        #expect(hub.startObserving(pid: 10), "an app is observable without it: it does not report child windows")
    }

    @Test func withoutAccessibilityTrustNothingIsCreated() {
        let backend = FakeAXBackend()
        backend.trusted = false
        let hub = AXObserverHub(backend: backend)
        #expect(!hub.startObserving(pid: 10))
        #expect(backend.sessions.isEmpty)
    }

    @Test func startingTwiceKeepsOneSession() {
        let backend = FakeAXBackend()
        let hub = AXObserverHub(backend: backend)
        #expect(hub.startObserving(pid: 10))
        #expect(hub.startObserving(pid: 10))
        #expect(backend.sessions(for: 10).count == 1)
    }

    @MainActor
    @Test func stoppingFromAnotherThreadTearsDownOnTheMainThreadInOrder() async {
        let backend = FakeAXBackend()
        let hub = AXObserverHub(backend: backend)
        #expect(hub.startObserving(pid: 10))
        let session = backend.sessions(for: 10)[0]
        await Task.detached { hub.stopObserving(pid: 10) }.value
        await drainMainQueue()
        let events = session.events
        guard let attach = events.firstIndex(of: "attach") else {
            Issue.record("the session was never attached: \(events)")
            return
        }
        #expect(Array(events[(attach + 1)...]) == ["detach", "unregisterAll", "release"],
                "detach the source, remove the notifications, then release the context: \(events)")
        for event in ["detach", "unregisterAll", "release"] {
            #expect(session.isOnMain(event), "\(event) ran off the main thread, where the callback reads the context")
        }
        #expect(hub.watchedPIDs.isEmpty)
    }

    @MainActor
    @Test func aNotificationThatArrivesAfterStopIsDropped() async {
        let backend = FakeAXBackend()
        let hub = AXObserverHub(backend: backend)
        let seen = NotificationLog()
        hub.setHandler { seen.add($0) }
        defer { hub.setHandler(nil) }
        #expect(hub.startObserving(pid: 10))
        let session = backend.sessions(for: 10)[0]
        session.fire("AXWindowCreated")
        #expect(seen.items == [WorldNotification(kind: .windowCreated, pid: 10)])
        hub.stopObserving(pid: 10)
        session.fire("AXWindowCreated")
        #expect(seen.items.count == 1, "a callback already in flight when the observer stopped reaches nobody")
    }

    @MainActor
    @Test func anAppTerminationStopsObservingAndReportsAppTerminated() async {
        let backend = FakeAXBackend()
        let hub = AXObserverHub(backend: backend)
        let seen = NotificationLog()
        hub.setHandler { seen.add($0) }
        defer { hub.setHandler(nil) }
        #expect(hub.startObserving(pid: 10))
        hub.handleTermination(pid: 10)
        await drainMainQueue()
        #expect(hub.watchedPIDs.isEmpty)
        #expect(seen.items.last == WorldNotification(kind: .appTerminated, pid: 10))
        #expect(backend.sessions(for: 10)[0].events.last == "release")
    }

    @Test func registrationIsBoundedByAShortMessagingTimeoutOnTheApplicationElement() throws {
        #expect(AXObserverHub.messagingTimeoutSeconds == 0.04)
        let source = try hubSource()
        #expect(source.contains("AXUIElementSetMessagingTimeout(application, AXObserverHub.messagingTimeoutSeconds)"))
    }

    @Test func theCallbackContextIsRetainedNotUnretained() throws {
        let source = try hubSource()
        #expect(source.contains("Unmanaged.passRetained"))
        #expect(!source.contains("passUnretained"), "an unretained refcon can be freed while the callback reads it")
    }

    @MainActor
    @Test func anAppThatQuitsBetweenTheInsertAndTheAttachNeverGetsItsSourceAttached() async {
        let backend = FakeAXBackend()
        let hub = AXObserverHub(backend: backend)
        // The termination lands on main after the session is in the table and before `attach()` runs.
        backend.alive = { pid in
            hub.handleTermination(pid: pid)
            return true
        }
        _ = hub.startObserving(pid: 10)
        await drainMainQueue()
        let events = backend.sessions(for: 10)[0].events
        #expect(!events.contains("attach"), "a source added after the context was released reads a freed refcon: \(events)")
        #expect(events.suffix(3) == ["detach", "unregisterAll", "release"], "\(events)")
        #expect(hub.watchedPIDs.isEmpty)
    }

    @Test func anAppThatIsAlreadyGoneAfterRegistrationIsNotLeftInTheTable() {
        let backend = FakeAXBackend()
        backend.alive = { _ in false }
        let hub = AXObserverHub(backend: backend)
        #expect(!hub.startObserving(pid: 10), "a dead pid is not observed")
        #expect(hub.watchedPIDs.isEmpty, "and it must not sit in the table until the pid is recycled")
        let events = backend.sessions(for: 10)[0].events
        #expect(!events.contains("attach"))
        #expect(events.suffix(2) == ["unregisterAll", "release"], "\(events)")
    }

    @Test func registrationStopsAtTheFirstRefusedStructuralNotification() {
        let backend = FakeAXBackend()
        backend.refused = ["AXWindowCreated"]
        let hub = AXObserverHub(backend: backend)
        #expect(!hub.startObserving(pid: 10))
        let names = backend.sessions(for: 10)[0].registeredNames
        #expect(names.last == "AXWindowCreated")
        #expect(names.count <= AXObserverHub.requiredNotificationNames.count,
                "a refused app answers each call slowly: do not make the other \(AXObserverHub.observedAXNotificationNames.count - 1) calls (\(names.count) made)")
    }

    @Test func noTestOrSourcePathReadsTheRealPointerOutsideTheRealHost() throws {
        let token = "current" + "QuartzPointer"
        var offenders: [String] = []
        for root in ["Sources/Zeus", "Tests/ZeusAppTests"] {
            let base = try repoRoot().appendingPathComponent(root)
            for case let url as URL in FileManager.default.enumerator(at: base, includingPropertiesForKeys: nil)! where url.pathExtension == "swift" {
                let text = try String(contentsOf: url, encoding: .utf8)
                if text.contains(token), !["DesktopHost.swift", "DesktopCopilotExecutor.swift"].contains(url.lastPathComponent) {
                    offenders.append(url.lastPathComponent)
                }
            }
        }
        #expect(offenders.isEmpty, "only SystemDesktopHost may read the real pointer: \(offenders)")
        let input = try String(contentsOf: repoRoot().appendingPathComponent("Sources/Zeus/DesktopCopilot/DesktopCopilotExecutor+Input.swift"), encoding: .utf8)
        #expect(!input.contains(token), "the AXPress takeover poll goes through host.pointerLocation()")
    }

    @Test func syntheticInputPostedByTheDriveAndHandsLanesIsNotedForTheWorldModel() throws {
        for file in ["Sources/Zeus/Mac/DriveController.swift", "Sources/Zeus/Hands/HandsLane.swift"] {
            let text = try String(contentsOf: repoRoot().appendingPathComponent(file), encoding: .utf8)
            #expect(text.contains("noteSyntheticInput()"), "\(file) posts input the app never announces")
        }
    }

    private func repoRoot(file: StaticString = #filePath) throws -> URL {
        var url = URL(fileURLWithPath: "\(file)")
        while url.lastPathComponent != "Tests" { url.deleteLastPathComponent() }
        url.deleteLastPathComponent()
        return url
    }

    private func hubSource(file: StaticString = #filePath) throws -> String {
        var url = URL(fileURLWithPath: "\(file)")
        while url.lastPathComponent != "Tests" { url.deleteLastPathComponent() }
        url.deleteLastPathComponent()
        return try String(contentsOf: url.appendingPathComponent("Sources/Zeus/World/AXObserverHub.swift"), encoding: .utf8)
    }
}

// MARK: - Scanner through the fake source

private final class ScanCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0
    var count: Int { lock.withLock { value } }
    func bump() { lock.withLock { value += 1 } }
}

private final class PIDBox: @unchecked Sendable {
    private let lock = NSLock()
    private var value: pid_t
    init(_ value: pid_t) { self.value = value }
    var pid: pid_t {
        get { lock.withLock { value } }
        set { lock.withLock { value = newValue } }
    }
}

/// A scanner whose AX world is scripted: the hub runs on a fake backend, the front app is a box, and a walk is a
/// closure. Registration can be held so a test controls when an app becomes observed.
private final class ScannerRig: @unchecked Sendable {
    let backend = FakeAXBackend()
    let hub: AXObserverHub
    let front = PIDBox(10)
    let walks = ScanCounter()
    let trusted = PIDBox(1)
    let clock = SyntheticClockBox(startMs: 1_000)
    let scanner: DesktopAXScanner
    private let hold = DispatchSemaphore(value: 0)
    private let holdLock = NSLock()
    private var holding = false

    init() {
        let backend = backend
        hub = AXObserverHub(backend: backend)
        let front = front
        let trusted = trusted
        let clock = clock
        scanner = DesktopAXScanner(
            source: hub,
            environment: .init(
                isTrusted: { trusted.pid == 1 },
                frontmostPID: { front.pid },
                ownPID: 1,
                nowMs: { clock.ms }
            ),
            schedule: { $0() }
        )
        let walks = walks
        scanner.testingWalk = { _ in
            walks.bump()
            let pid = front.pid
            return WorldWalk(
                pid: pid, windowID: "win-\(pid)", windowBounds: DesktopRect(x: 0, y: 0, width: 1000, height: 800),
                snapshot: DesktopControlSnapshot(
                    windowID: "win-\(pid)",
                    controls: [DesktopRawControl(id: "save-\(pid)", role: .button, name: "Save", x: 100, y: 100, width: 80, height: 30)]
                )
            )
        }
    }

    /// Registrations block until `release()`.
    func holdRegistrations() {
        holdLock.withLock { holding = true }
        let hold = hold
        let holdLock = holdLock
        backend.gate = { [weak self] in
            guard let self else { return }
            let isHolding = holdLock.withLock { self.holding }
            if isHolding { hold.wait() }
        }
    }

    func release() {
        let wasHolding = holdLock.withLock { () -> Bool in
            defer { holding = false }
            return holding
        }
        if wasHolding { hold.signal() }
    }

    /// An observed, walked, warm front app: the first snapshot walks while unobserved, the second walks because
    /// the model distrusts what was walked before an observer existed, and from then on reads are served warm.
    func warmUp() async {
        holdRegistrations()
        _ = await scanner.snapshot()
        release()
        await scanner.settleObservation()
        backend.gate = nil
        _ = await scanner.snapshot()
    }
}

@Suite("DesktopAXScanner through a fake AX source")
struct DesktopAXScannerFakeSourceTests {
    @Test func theFirstReadWalksAndAnObservedAppIsThenServedFromTheModel() async {
        let rig = ScannerRig()
        await rig.warmUp()
        #expect(rig.walks.count == 2)
        #expect(rig.scanner.observedPIDList == [10])
        for _ in 0..<5 { _ = await rig.scanner.snapshot() }
        #expect(rig.walks.count == 2, "five more reads, no walk")
    }

    @Test func withoutTrustNothingIsObservedOrWalked() async {
        let rig = ScannerRig()
        rig.trusted.pid = 0
        let snapshot = await rig.scanner.snapshot()
        #expect(snapshot == nil)
        #expect(rig.walks.count == 0)
        #expect(rig.backend.sessions.isEmpty)
        #expect(!rig.scanner.hubIsObserving)
    }

    @Test func theScannersOwnProcessIsNeverObserved() async {
        let rig = ScannerRig()
        rig.front.pid = 1
        _ = await rig.scanner.snapshot()
        await rig.scanner.settleObservation()
        #expect(rig.backend.sessions.isEmpty)
    }

    @Test func registrationNeverStallsTheTurnEvenWhenTheFrontAppHangs() async {
        let rig = ScannerRig()
        let released = ScanCounter()
        let gate = DispatchSemaphore(value: 0)
        rig.backend.gate = { gate.wait() }
        DispatchQueue.global().asyncAfter(deadline: .now() + 3) {
            released.bump()
            gate.signal()
        }
        let snapshot = await rig.scanner.snapshot()
        #expect(snapshot != nil, "the walk ran")
        #expect(released.count == 0, "snapshot() returned while registration was still hung: it does not wait for it")
        for _ in 0..<AXObserverHub.observedAXNotificationNames.count { gate.signal() }
        await rig.scanner.settleObservation()
    }

    @Test func aSavedSnapshotThatNoLongerHoldsForcesARealWalkEvenWhenTheModelIsWarm() async {
        let rig = ScannerRig()
        await rig.warmUp()
        let warm = rig.walks.count
        _ = await rig.scanner.snapshot()
        #expect(rig.walks.count == warm)
        #expect(rig.scanner.savedHolds(windowID: "win-10"))
        rig.scanner.testingMarkSavedUsed()
        #expect(!rig.scanner.savedHolds(windowID: "win-10"), "a pressed snapshot never holds")
        _ = await rig.scanner.snapshot()
        #expect(rig.walks.count == warm + 1, "the element handles the cache described are gone: walk for real")
        _ = await rig.scanner.snapshot()
        #expect(rig.walks.count == warm + 1, "and the new walk is warm again")
    }

    @Test func savedHoldsOnlyForTheWindowItWasSavedFor() async {
        let rig = ScannerRig()
        await rig.warmUp()
        #expect(rig.scanner.savedHolds(windowID: "win-10"))
        #expect(!rig.scanner.savedHolds(windowID: "win-99"))
        #expect(!rig.scanner.savedHolds(windowID: nil))
    }

    @Test func clearDropsTheSavedHandlesAndForcesAWalkButCancellingInFlightWorkKeepsTheModelWarm() async {
        let rig = ScannerRig()
        await rig.warmUp()
        let warm = rig.walks.count
        rig.scanner.cancelInFlight()
        _ = await rig.scanner.snapshot()
        #expect(rig.walks.count == warm, "a new run starts warm when nothing changed")
        rig.scanner.clear()
        _ = await rig.scanner.snapshot()
        #expect(rig.walks.count == warm + 1, "clear() is a full reset")
    }

    @Test func aClearFollowedByAFreshWalkIsNeverMarkedInvalidated() async {
        let rig = ScannerRig()
        await rig.warmUp()
        for round in 1...20 {
            let before = rig.walks.count
            rig.scanner.clear()
            _ = await rig.scanner.snapshot()
            #expect(rig.walks.count == before + 1, "round \(round): the cleared state walks once")
            _ = await rig.scanner.snapshot()
            #expect(rig.walks.count == before + 1, "round \(round): the fresh walk was invalidated by a late clear")
        }
    }

    @Test func aStructuralNotificationFromTheFakeAppForcesTheNextReadToWalk() async {
        let rig = ScannerRig()
        await rig.warmUp()
        let warm = rig.walks.count
        rig.backend.sessions(for: 10)[0].fire("AXSheetCreated")
        _ = await rig.scanner.snapshot()
        #expect(rig.walks.count == warm + 1)
        rig.backend.sessions(for: 10)[0].fire("AXFocusedUIElementChanged")
        _ = await rig.scanner.snapshot()
        #expect(rig.walks.count == warm + 1, "a focus move does not")
        rig.backend.sessions(for: 10)[0].fire("AXValueChanged")
        _ = await rig.scanner.snapshot()
        #expect(rig.walks.count == warm + 2, "a value change does: a scroll moves rectangles")
    }

    @Test func aSyntheticInputNoteForcesTheNextReadToWalk() async {
        let rig = ScannerRig()
        await rig.warmUp()
        let warm = rig.walks.count
        rig.scanner.noteSyntheticInput()
        _ = await rig.scanner.snapshot()
        #expect(rig.walks.count == warm + 1)
    }

    @MainActor
    @Test func theOldestObservedAppIsEvictedBeyondTheLimit() async {
        let rig = ScannerRig()
        let limit = DesktopAXScanner.maxObservedPIDs
        for pid in 10..<(10 + Int32(limit + 1)) {
            rig.front.pid = pid
            _ = await rig.scanner.snapshot()
            await rig.scanner.settleObservation()
        }
        await drainMainQueue()
        #expect(rig.scanner.observedPIDList.count == limit)
        #expect(!rig.scanner.observedPIDList.contains(10), "the oldest went first")
        #expect(rig.backend.sessions(for: 10)[0].events.suffix(3) == ["detach", "unregisterAll", "release"])
        #expect(rig.backend.sessions(for: 10 + Int32(limit))[0].events.last == "attach", "the newest is watched")
    }

    @Test func goingBackToAnObservedAppKeepsItAndDoesNotRestartItsObserver() async {
        let rig = ScannerRig()
        await rig.warmUp()
        rig.front.pid = 11
        _ = await rig.scanner.snapshot()
        await rig.scanner.settleObservation()
        rig.front.pid = 10
        _ = await rig.scanner.snapshot()
        await rig.scanner.settleObservation()
        #expect(rig.backend.sessions(for: 10).count == 1)
        #expect(rig.scanner.observedPIDList == [11, 10], "most recent last")
    }

    @MainActor
    @Test func aTerminatedAppLeavesTheObservedListSoARecycledPidIsObservedAgain() async {
        let rig = ScannerRig()
        await rig.warmUp()
        rig.hub.handleTermination(pid: 10)
        await drainMainQueue()
        #expect(!rig.scanner.observedPIDList.contains(10), "a dead pid must not count toward the limit")
        _ = await rig.scanner.snapshot()
        await rig.scanner.settleObservation()
        #expect(rig.backend.sessions(for: 10).count == 2, "the recycled pid got a fresh observer")
    }

    @Test func anAppThatCannotBeObservedIsForgottenSoItRetriesAndIsNeverServedFromTheModel() async {
        let rig = ScannerRig()
        rig.backend.refused = ["AXWindowCreated"]
        _ = await rig.scanner.snapshot()
        await rig.scanner.settleObservation()
        #expect(rig.scanner.observedPIDList.isEmpty)
        let before = rig.walks.count
        for _ in 0..<3 { _ = await rig.scanner.snapshot() }
        #expect(rig.walks.count == before + 3, "walk-only: with no observer nothing can say the cache went stale")
    }
    @Test func aRefusedAppIsNotRetriedForTwoSecondsAndThenIsTriedAgain() async {
        let rig = ScannerRig()
        rig.backend.refused = ["AXWindowCreated"]
        for _ in 0..<4 {
            _ = await rig.scanner.snapshot()
            await rig.scanner.settleObservation()
        }
        #expect(rig.backend.sessions(for: 10).count == 1, "a refusing app is not asked on every read")
        rig.clock.advance(byMs: 2_100)
        _ = await rig.scanner.snapshot()
        await rig.scanner.settleObservation()
        #expect(rig.backend.sessions(for: 10).count == 2, "after the back-off it is asked again")
    }

    @Test func aPressAfterAValueNotificationReWalksOnceInsteadOfRefusingOutright() async throws {
        let rig = ScannerRig()
        await rig.warmUp()
        let snapshot = try #require(await rig.scanner.snapshot())
        let target = DesktopControlTarget(windowID: snapshot.windowID, control: snapshot.controls[0])
        let warm = rig.walks.count
        rig.backend.sessions(for: 10)[0].fire("AXValueChanged")
        await rig.scanner.settleObservation()
        _ = await rig.scanner.press(target)
        #expect(rig.walks.count == warm + 1, "the review window changed a value: re-walk once, then the live check decides")
    }
}
