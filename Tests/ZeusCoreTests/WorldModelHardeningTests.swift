import Foundation
import Testing
@testable import ZeusCore

@Suite("World model hardening")
struct WorldModelHardeningTests {
    private struct SplitMix64 {
        private var state: UInt64
        init(seed: UInt64) { self.state = seed }
        mutating func next() -> UInt64 {
            state &+= 0x9e37_79b9_7f4a_7c15
            var z = state
            z = (z ^ (z >> 30)) &* 0xbf58_476d_1ce4_e5b9
            z = (z ^ (z >> 27)) &* 0x94d0_49bb_1331_11eb
            return z ^ (z >> 31)
        }
        mutating func nextDouble(in range: ClosedRange<Double>) -> Double {
            let unit = Double(next() >> 11) / Double(1 << 53)
            return range.lowerBound + unit * (range.upperBound - range.lowerBound)
        }
    }

    private final class MutableClock: @unchecked Sendable {
        private let lock = NSLock()
        private var value: Double
        init(_ initial: Double = 1_000) { self.value = initial }
        var now: Double {
            get { lock.withLock { value } }
            set { lock.withLock { value = newValue } }
        }
    }

    private final class AsyncGate: @unchecked Sendable {
        private let stream: AsyncStream<Void>
        private let continuation: AsyncStream<Void>.Continuation
        init() {
            var cont: AsyncStream<Void>.Continuation!
            self.stream = AsyncStream<Void> { cont = $0 }
            self.continuation = cont
        }
        func open() { continuation.yield(); continuation.finish() }
        func wait() async {
            for await _ in stream { return }
        }
    }

    private final class RacyNotificationSource: WorldNotificationSource, @unchecked Sendable {
        private let lock = NSLock()
        private var handler: (@Sendable (WorldNotification) -> Void)?
        var onStart: (@Sendable (Int32) -> Void)?
        private var _stoppedPIDs: [Int32] = []
        var stoppedPIDs: [Int32] { lock.withLock { _stoppedPIDs } }
        func setHandler(_ handler: (@Sendable (WorldNotification) -> Void)?) { lock.withLock { self.handler = handler } }
        func startObserving(pid: Int32) -> Bool {
            onStart?(pid)
            return true
        }
        func stopObserving(pid: Int32) {
            lock.withLock { _stoppedPIDs.append(pid) }
        }
    }

    private func mapped(id: String, left: Double, top: Double) -> DesktopMappedControl {
        let raw = DesktopRawControl(id: id, role: .button, name: "", x: left, y: top, width: 20, height: 14)
        return DesktopMappedControl(
            name: "", role: .button,
            left: left, top: top, width: 20, height: 14,
            x: left.isFinite ? Int((left + 10).rounded()) : 0,
            y: top.isFinite ? Int((top + 7).rounded()) : 0,
            target: DesktopControlTarget(windowID: "win-1", control: raw)
        )
    }

    private func makeWalk(
        pid: Int32,
        windowID: String,
        controls: [DesktopRawControl],
        extra: [WorldRawElement] = [],
        focus: WorldFocus? = nil
    ) -> WorldWalk {
        WorldWalk(
            pid: pid,
            windowID: windowID,
            windowBounds: DesktopRect(x: 0, y: 0, width: 1000, height: 800),
            snapshot: DesktopControlSnapshot(windowID: windowID, controls: controls),
            extraElements: extra,
            focus: focus
        )
    }

    @Test func desktopNumbersSweepLineSortIsTotalOrderAndDeterministicAcross200Seeds() {
        // Staircase tops (0, 6, 12, 18, 24) previously violated strict weak ordering when sorted with |lhs.top - rhs.top| > 10.
        let staircase = (0..<12).map { i in
            mapped(id: "stair-\(i)", left: Double((12 - i) * 40), top: Double(i * 6))
        }
        var baseNumbers = DesktopNumbers()
        let baseBadges = baseNumbers.show(candidates: staircase, windowID: "win-1", nowMs: 1_000)
        #expect(baseBadges.count == 12)
        #expect(baseBadges.map(\.number) == Array(1...12))

        var reversedNumbers = DesktopNumbers()
        let reversedBadges = reversedNumbers.show(candidates: staircase.reversed(), windowID: "win-1", nowMs: 1_000)
        #expect(reversedBadges == baseBadges, "sorting must be permutation-invariant")

        // NaN coordinates must be filtered out safely rather than trapping Swift's sort.
        let withNaN = staircase + [mapped(id: "nan", left: .nan, top: .nan)]
        var nanNumbers = DesktopNumbers()
        #expect(nanNumbers.show(candidates: withNaN, windowID: "win-1", nowMs: 1_000) == baseBadges)

        // 200-seed SplitMix64 fuzzing for permutation invariance, determinism, and badge cap.
        for seed in UInt64(1)...UInt64(200) {
            var rng = SplitMix64(seed: seed)
            let count = Int(rng.next() % 115) + 1
            var items: [DesktopMappedControl] = []
            items.reserveCapacity(count)
            for idx in 0..<count {
                let top = rng.nextDouble(in: 0...950)
                let left = rng.nextDouble(in: 0...950)
                items.append(mapped(id: "c-\(seed)-\(idx)", left: left, top: top))
            }
            var shuffled = items
            for i in stride(from: shuffled.count - 1, through: 1, by: -1) {
                let j = Int(rng.next() % UInt64(i + 1))
                shuffled.swapAt(i, j)
            }
            var first = DesktopNumbers()
            var second = DesktopNumbers()
            let a = first.show(candidates: items, windowID: "w", nowMs: 500)
            let b = second.show(candidates: shuffled, windowID: "w", nowMs: 500)
            #expect(a == b, "seed \(seed) must yield identical badges under arbitrary permutation")
            #expect(a.count == min(count, DesktopNumbers.maxBadges))
            #expect(a.map(\.number) == Array(1...a.count))
        }
    }

    @Test func desktopNumbersIsShowingRespectsExpiryAndWorldRevisionGuard() {
        var numbers = DesktopNumbers()
        let item = mapped(id: "b1", left: 100, top: 100)
        _ = numbers.show(candidates: [item], windowID: "win-1", nowMs: 1_000, worldRevision: 7)
        #expect(numbers.isShowing(nowMs: 1_000))
        #expect(numbers.isShowing(nowMs: 21_000))
        #expect(!numbers.isShowing(nowMs: 21_001))
        #expect(!numbers.isShowing(nowMs: 999))

        // A newer world revision invalidates the numbered listing even when windowID matches.
        let staleRev = numbers.pick(number: 1, windowID: "win-1", nowMs: 2_000, worldRevision: 8)
        #expect(staleRev == .failure(.windowChanged))
        #expect(!numbers.isShowing(nowMs: 2_000))

        // Unqualified "click 0"/"click 100" stays nil, whereas explicit "click number 0"/"100" is .invalidNumber.
        #expect(DesktopNumbers.parse("click 0") == nil)
        #expect(DesktopNumbers.parse("click 100") == nil)
        #expect(DesktopNumbers.parse("click number 0") == .invalidNumber)
        #expect(DesktopNumbers.parse("click number 100") == .invalidNumber)
    }

    @Test func worldModelDiscardsStaleWalkAndTerminatedPidInFlight() async {
        let clock = MutableClock(1_000)
        let model = WorldModel(nowMs: { clock.now })
        await model.setObserving(pid: 10, true)

        let slowEntered = AsyncGate()
        let releaseSlow = AsyncGate()
        let firstWalk = makeWalk(pid: 10, windowID: "w1", controls: [
            DesktopRawControl(id: "old-btn", role: .button, name: "Old", x: 10, y: 10, width: 40, height: 20),
        ])
        let newerWalk = makeWalk(pid: 10, windowID: "w1", controls: [
            DesktopRawControl(id: "new-btn", role: .button, name: "New", x: 10, y: 10, width: 40, height: 20),
        ])

        let slowTask = Task {
            await model.read(frontmostPID: 10) {
                slowEntered.open()
                await releaseSlow.wait()
                return firstWalk
            }
        }
        await slowEntered.wait()

        // A newer walk completes while slowTask is still suspended.
        let fastRead = await model.read(frontmostPID: 10) { newerWalk }
        #expect(fastRead.snapshot?.controls.map(\.id) == ["new-btn"])

        // Releasing the older walk must NOT overwrite the newer state.
        releaseSlow.open()
        _ = await slowTask.value
        let stateAfter = await model.state()
        #expect(stateAfter.windows.first?.elements.map(\.id) == ["new-btn"])

        // A walk whose PID terminates mid-flight must be discarded without reviving the dead app.
        let termEntered = AsyncGate()
        let releaseTerm = AsyncGate()
        let termWalk = makeWalk(pid: 20, windowID: "w2", controls: [
            DesktopRawControl(id: "ghost-btn", role: .button, name: "Ghost", x: 10, y: 10, width: 40, height: 20),
        ])
        let termTask = Task {
            await model.read(frontmostPID: 20) {
                termEntered.open()
                await releaseTerm.wait()
                return termWalk
            }
        }
        await termEntered.wait()
        await model.ingest(notifications: [WorldNotification(kind: .appTerminated, pid: 20)])
        releaseTerm.open()
        let termRead = await termTask.value
        #expect(termRead.snapshot == nil)
        let finalState = await model.state()
        #expect(!finalState.windows.contains { $0.pid == 20 })
    }

    @Test func worldModelUsesWalkStartTimestampForFreshness() async {
        let clock = MutableClock(1_000)
        let model = WorldModel(limits: WorldModel.Limits(maxAgeMs: 3_000), nowMs: { clock.now })
        await model.setFrontmost(pid: 10)
        await model.setObserving(pid: 10, true)

        let walk = makeWalk(pid: 10, windowID: "w1", controls: [
            DesktopRawControl(id: "ok", role: .button, name: "OK", x: 10, y: 10, width: 40, height: 20),
        ])
        // Walk starts at t=1_000 and finishes at t=3_500.
        _ = await model.read(frontmostPID: 10) {
            clock.now = 3_500
            return walk
        }
        // At t=3_999, elapsed since walk START is 2_999 ms (<= 3_000 ms), so cache is still fresh.
        clock.now = 3_999
        #expect(await model.staleReason(forPID: 10) == nil)
        // At t=4_100, elapsed since walk START is 3_100 ms (> 3_000 ms), so the cache must be aged.
        clock.now = 4_100
        #expect(await model.staleReason(forPID: 10) == .aged)
    }

    @Test func worldModelFocusGenerationPreventsStaleWalkOverwritingNewerFocus() async {
        let clock = MutableClock(1_000)
        let model = WorldModel(nowMs: { clock.now })
        await model.setFrontmost(pid: 10)
        await model.setObserving(pid: 10, true)

        let entered = AsyncGate()
        let release = AsyncGate()
        let staleFocus = WorldFocus(role: "AXTextField", name: "Old", isSecure: false, elementID: "old")
        let walk = makeWalk(pid: 10, windowID: "w1", controls: [
            DesktopRawControl(id: "save", role: .button, name: "Save", x: 10, y: 10, width: 40, height: 20),
        ], focus: staleFocus)

        let task = Task {
            await model.read(frontmostPID: 10) {
                entered.open()
                await release.wait()
                return walk
            }
        }
        await entered.wait()
        // Focus moves while walk is in flight (clears focus to unknown/nil and bumps focusGeneration).
        await model.ingest(notifications: [WorldNotification(kind: .focusedElementChanged, pid: 10)])
        release.open()
        _ = await task.value

        let state = await model.state()
        #expect(state.focus == nil, "stale walk must not overwrite a newer focus change")
    }

    @Test func worldModelSanitizedElementsChecksCapBeforeMintingRefs() async {
        let clock = MutableClock(1_000)
        let model = WorldModel(limits: WorldModel.Limits(maxElementsPerWindow: 2), nowMs: { clock.now })
        let controls = [
            DesktopRawControl(id: "a", role: .button, name: "A", x: 10, y: 10, width: 30, height: 20),
            DesktopRawControl(id: "a", role: .button, name: "A dup", x: 10, y: 10, width: 30, height: 20),
            DesktopRawControl(id: "b", role: .button, name: "B", x: 50, y: 10, width: 30, height: 20),
            DesktopRawControl(id: "c-overflow", role: .button, name: "C", x: 90, y: 10, width: 30, height: 20),
            DesktopRawControl(id: "d-overflow", role: .button, name: "D", x: 130, y: 10, width: 30, height: 20),
        ]
        _ = await model.ingest(walk: makeWalk(pid: 10, windowID: "w1", controls: controls))

        // Next window's first new element should mint e3, proving overflow/duplicate items never consumed refs.
        let second = makeWalk(pid: 10, windowID: "w2", controls: [
            DesktopRawControl(id: "z", role: .button, name: "Z", x: 10, y: 10, width: 30, height: 20),
        ])
        _ = await model.ingest(walk: second)
        let state = await model.state()
        let w2 = state.windows.first { $0.id == "w2" }
        #expect(w2?.elements.first?.ref == "e3")
    }

    @Test func worldModelDeltaReturnsNilAcrossContextShiftsAndPreservesFocusedRef() async {
        let clock = MutableClock(1_000)
        let model = WorldModel(nowMs: { clock.now })
        await model.setFrontmost(pid: 10)
        await model.setObserving(pid: 10, true)

        let bounds = DesktopRect(x: 0, y: 0, width: 1000, height: 800)
        let walk1 = makeWalk(
            pid: 10, windowID: "w1",
            controls: [
                DesktopRawControl(id: "btn1", role: .button, name: "Save", x: 10, y: 10, width: 40, height: 20),
                DesktopRawControl(id: "btn2", role: .button, name: "Cancel", x: 60, y: 10, width: 40, height: 20),
            ],
            focus: WorldFocus(role: "AXButton", name: "Save", isSecure: false, elementID: "btn1")
        )
        _ = await model.ingest(walk: walk1)
        let r1 = await model.revision

        // Moving focus to an existing UNCHANGED element (btn2 / e2) while adding btn3 must populate
        // focusedRef on the delta so the serializer emits "focus e2" instead of "focus moved".
        let walk2 = makeWalk(
            pid: 10, windowID: "w1",
            controls: [
                DesktopRawControl(id: "btn1", role: .button, name: "Save", x: 10, y: 10, width: 40, height: 20),
                DesktopRawControl(id: "btn2", role: .button, name: "Cancel", x: 60, y: 10, width: 40, height: 20),
                DesktopRawControl(id: "btn3", role: .button, name: "Help", x: 110, y: 10, width: 40, height: 20),
            ],
            focus: WorldFocus(role: "AXButton", name: "Cancel", isSecure: false, elementID: "btn2")
        )
        _ = await model.ingest(walk: walk2)
        let r2 = await model.revision
        let delta = await model.delta(since: r1)
        #expect(delta != nil)
        #expect(delta?.focusedRef == "e2")
        if let delta {
            let text = WorldSerializer.serialize(delta, bounds: bounds)
            #expect(text.contains("focus e2"))
        }

        // Active Space change forces full state (delta == nil).
        await model.ingest(notifications: [WorldNotification(kind: .activeSpaceChanged, pid: 0)])
        #expect(await model.delta(since: r2) == nil)
        #expect(await model.staleReason(forPID: 10) == .invalidated)

        // Display configuration change forces full state and invalidates all windows.
        _ = await model.ingest(walk: walk2)
        let r3 = await model.revision
        await model.ingest(notifications: [WorldNotification(kind: .displayConfigurationChanged, pid: 0)])
        #expect(await model.delta(since: r3) == nil)
        #expect(await model.staleReason(forPID: 10) == .invalidated)

        // Frontmost PID switch forces full state.
        _ = await model.ingest(walk: walk2)
        let r4 = await model.revision
        await model.ingest(notifications: [WorldNotification(kind: .appActivated, pid: 99)])
        #expect(await model.delta(since: r4) == nil)
    }

    @Test func worldPromptChecksFocusedWindowOfFrontmostPidOnly() async {
        let clock = MutableClock(1_000)
        let model = WorldModel(nowMs: { clock.now })
        await model.setFrontmost(pid: 10)
        await model.setObserving(pid: 10, true)
        await model.setObserving(pid: 20, true)

        let bgWalk = makeWalk(pid: 20, windowID: "bg-win", controls: [
            DesktopRawControl(id: "bg-btn", role: .button, name: "Delete", x: 10, y: 10, width: 50, height: 20),
        ])
        _ = await model.ingest(walk: bgWalk)

        let fgWalk = makeWalk(pid: 10, windowID: "fg-win", controls: [
            DesktopRawControl(id: "fg-btn", role: .button, name: "Save", x: 10, y: 10, width: 50, height: 20),
        ])
        _ = await model.ingest(walk: fgWalk)

        // e1 belongs to background PID 20, NOT frontmost PID 10 -> prompt MUST still request a frame!
        let bounds = DesktopRect(x: 0, y: 0, width: 1000, height: 800)
        let ctx = await WorldPrompt.context(
            model: model,
            frontmostPID: 10,
            bounds: bounds,
            targets: [WorldPromptTarget(label: "Delete", elementRef: "e1")],
            lastSentRevision: nil
        )
        #expect(ctx == .frame(reason: .targetWithoutIdentity, cropTargetIndexes: [0]))

        // e2 belongs to frontmost PID 10 -> prompt can send compact state without a frame.
        let fgCtx = await WorldPrompt.context(
            model: model,
            frontmostPID: 10,
            bounds: bounds,
            targets: [WorldPromptTarget(label: "Save", elementRef: "e2")],
            lastSentRevision: nil
        )
        if case .state = fgCtx {} else {
            Issue.record("Expected compact state for focused window ref e2, got \(fgCtx)")
        }
    }

    @Test func worldFeedGenerationGuardPreventsStaleObserveRevivingStoppedPid() async {
        let model = WorldModel(nowMs: { 1_000 })
        await model.setFrontmost(pid: 42)
        let source = RacyNotificationSource()
        let feed = WorldFeed(source: source, model: model, schedule: { $0() })
        source.onStart = { pid in
            // Simulate stopObserving racing while startObserving is still executing.
            feed.stopObserving(pid: pid)
        }
        let started = feed.observe(pid: 42)
        #expect(!started, "superseded observe must return false")
        #expect(source.stoppedPIDs.contains(42), "superseded observe must clean up the attached observer")
        await feed.drain()
        #expect(await model.staleReason(forPID: 42) == .notObserved)
    }
}
