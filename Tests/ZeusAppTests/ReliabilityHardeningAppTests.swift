import CoreVideo
import Darwin
import Foundation
import Testing
import ZeusCore
@testable import Zeus

@Suite("Reliability hardening app", .serialized)
struct ReliabilityHardeningAppTests {
    // MARK: - AXObserverHub fakes

    private final class RacySession: AXObserverSession, @unchecked Sendable {
        private let lock = NSLock()
        private var _attached = false
        private var _tornDown = false
        var attached: Bool { lock.withLock { _attached } }
        var tornDown: Bool { lock.withLock { _tornDown } }
        func register(_ name: String) -> Bool { true }
        func attach() { lock.withLock { _attached = true } }
        func detach() {}
        func unregisterAll() {}
        func releaseContext() { lock.withLock { _tornDown = true } }
    }

    private final class RacyBackend: AXObserverBackend, @unchecked Sendable {
        private let lock = NSLock()
        let session: RacySession
        private var _onIsAlive: (@Sendable (pid_t) -> Void)?
        var onIsAlive: (@Sendable (pid_t) -> Void)? {
            get { lock.withLock { _onIsAlive } }
            set { lock.withLock { _onIsAlive = newValue } }
        }
        init(session: RacySession) { self.session = session }
        func isTrusted() -> Bool { true }
        func makeSession(pid: pid_t, deliver: @escaping @Sendable (String) -> Void) -> AXObserverSession? { session }
        func isAlive(pid: pid_t) -> Bool {
            onIsAlive?(pid)
            return true
        }
    }

    // MARK: - Frame store helpers

    private func makePixelBuffer(width: Int = 32, height: Int = 24, gray: UInt8 = 60) -> CVPixelBuffer {
        var made: CVPixelBuffer?
        CVPixelBufferCreate(kCFAllocatorDefault, width, height, kCVPixelFormatType_32BGRA, nil, &made)
        let pixels = made!
        CVPixelBufferLockBaseAddress(pixels, [])
        let base = CVPixelBufferGetBaseAddress(pixels)!.assumingMemoryBound(to: UInt8.self)
        let rowBytes = CVPixelBufferGetBytesPerRow(pixels)
        for row in 0..<height {
            for col in 0..<width {
                let idx = row * rowBytes + col * 4
                base[idx] = gray; base[idx + 1] = gray; base[idx + 2] = gray; base[idx + 3] = 255
            }
        }
        CVPixelBufferUnlockBaseAddress(pixels, [])
        return pixels
    }

    // MARK: - VoiceID & Scribe & Update fakes

    private final class MemoryKeychain: KeychainStore, @unchecked Sendable {
        private let lock = NSLock()
        private var values: [String: String] = [:]
        func get(_ account: String) -> String? { lock.withLock { values[account] } }
        func set(_ value: String, for account: String) -> Bool { lock.withLock { values[account] = value }; return true }
        func remove(_ account: String) -> Bool { lock.withLock { values.removeValue(forKey: account) }; return true }
    }

    private final class StaticEmbedder: VoiceEmbedder, @unchecked Sendable {
        let vector: [Float]
        init(_ vector: [Float]) { self.vector = vector }
        func embedding(samples: [Float]) throws -> [Float]? { vector }
    }

    private final class GateUpdateSource: UpdateSource, @unchecked Sendable {
        private let lock = NSLock()
        private var call = 0
        private let firstOffer: UpdateOffer?
        private let secondOffer: UpdateOffer?
        private let firstEntered: AsyncStream<Void>.Continuation
        let firstEnteredStream: AsyncStream<Void>
        private let releaseFirst: AsyncStream<Void>
        private let releaseFirstCont: AsyncStream<Void>.Continuation

        init(firstOffer: UpdateOffer?, secondOffer: UpdateOffer?) {
            self.firstOffer = firstOffer
            self.secondOffer = secondOffer
            var enterCont: AsyncStream<Void>.Continuation!
            self.firstEnteredStream = AsyncStream<Void> { enterCont = $0 }
            self.firstEntered = enterCont
            var relCont: AsyncStream<Void>.Continuation!
            self.releaseFirst = AsyncStream<Void> { relCont = $0 }
            self.releaseFirstCont = relCont
        }

        func unlockFirst() { releaseFirstCont.yield(); releaseFirstCont.finish() }
        func currentVersion() -> ZeusVersion { ZeusVersion(major: 1, minor: 0, patch: 0) }
        func latestOffer(feedEnabled: Bool, feedURL: String?) async -> UpdateOffer? {
            guard feedEnabled else { return nil }
            if let feedURL, feedURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return nil }
            let idx = lock.withLock { () -> Int in call += 1; return call }
            if idx == 1 {
                firstEntered.yield(); firstEntered.finish()
                for await _ in releaseFirst { break }
                return firstOffer
            }
            return secondOffer
        }
    }

    private final class InertScribeCapture: ScribeCaptureProvider, @unchecked Sendable {
        private let lock = NSLock()
        private var cb: (@Sendable (ScribeCaptureEvent) -> Void)?
        func start(session: ScribeSessionID, frames: @escaping @Sendable (ScribeAudioFrame) -> Void,
                   events: @escaping @Sendable (ScribeCaptureEvent) -> Void) {
            lock.withLock { cb = events }
        }
        func stop(session: ScribeSessionID) {}
        func emit(_ event: ScribeCaptureEvent) { lock.withLock { cb }?(event) }
    }

    private final class NotificationCollector: @unchecked Sendable {
        private let lock = NSLock()
        private var items: [WorldNotification] = []
        func append(_ note: WorldNotification) { lock.withLock { items.append(note) } }
        var kinds: [WorldNotification.Kind] { lock.withLock { items.map(\.kind) } }
    }

    private final class MutableDateBox: @unchecked Sendable {
        private let lock = NSLock()
        private var current: Date
        init(_ initial: Date) { self.current = initial }
        var now: Date { lock.withLock { current } }
        func advance(by seconds: TimeInterval) { lock.withLock { current = current.addingTimeInterval(seconds) } }
    }

    // MARK: - Tests

    @Test func axObserverHubReturnsFalseWhenSupersededBeforeAttachAndEmitsEnvironmentInvalidations() async {
        let session = RacySession()
        let backend = RacyBackend(session: session)
        let hub = AXObserverHub(backend: backend)
        let collector = NotificationCollector()
        hub.setHandler { note in
            collector.append(note)
        }

        backend.onIsAlive = { pid in
            // Stop the PID after entries[pid] was inserted and before startObserving's attach lock runs.
            hub.stopObserving(pid: pid)
        }
        let started = await Task.detached { hub.startObserving(pid: 777) }.value
        await MainActor.run {}
        #expect(!started, "startObserving must report false when stopObserving won the attach race")
        #expect(!session.attached)
        #expect(session.tornDown)

        // Active Space and Display parameter notifications emit global invalidation notifications.
        hub.handleEnvironmentChange(.activeSpaceChanged)
        hub.handleEnvironmentChange(.displayConfigurationChanged)
        let kinds = collector.kinds
        #expect(kinds.contains(.activeSpaceChanged))
        #expect(kinds.contains(.displayConfigurationChanged))
    }

    @Test func desktopFrameStoreClearsCarriedNoiseAfterQuietSessionAndIgnoresDuplicateEndSession() {
        let store = DesktopFrameStore()
        let bounds = DesktopRect(x: 0, y: 0, width: 1440, height: 900)
        let video = DesktopRect(x: 10, y: 10, width: 40, height: 20)

        // Session 1 sees noisy video rects and stops.
        let s1 = store.beginSession(displayBounds: bounds, nowMs: 1_000)
        store.publish(buffer: makePixelBuffer(), dirtyRects: [], nowMs: 1_000, session: s1)
        store.publish(buffer: makePixelBuffer(gray: 90), dirtyRects: [video], nowMs: 1_900, session: s1)
        store.endSession(nowMs: 2_000)
        let markAfterEnd = store.currentMark
        // Duplicate endSession must be idempotent and not wipe endedAtMs/carriedNoise or bump session again.
        store.endSession(nowMs: 2_100)
        #expect(store.currentMark == markAfterEnd)

        // Session 2 starts on the same display (inherits carried noise initially) and runs quietly for 2s, then stops.
        let s2 = store.beginSession(displayBounds: bounds, nowMs: 3_000)
        store.publish(buffer: makePixelBuffer(), dirtyRects: [], nowMs: 3_000, session: s2)
        #expect(store.carriedNoiseRects(beforeMs: 3_100) == [video])
        store.endSession(nowMs: 5_000)

        // Session 3 starts right after quiet session 2: stale video noise from session 1 must be gone!
        _ = store.beginSession(displayBounds: bounds, nowMs: 5_500)
        #expect(store.carriedNoiseRects(beforeMs: 5_600).isEmpty)
    }

    @MainActor @Test func voiceIDGateInvalidatesWakeVerdictOnForgetAndRejectsClockBackjumpAndVaultSymlinks() async throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("zeus-vid-hard-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }

        // Vault refuses symlinks and oversized files cleanly, and forget() unlinks dangling symlinks.
        let keychain = MemoryKeychain()
        let vault = VoicePrintVault(directory: dir, keychain: keychain)
        try fm.createSymbolicLink(atPath: vault.url.path, withDestinationPath: "/nonexistent/target")
        #expect(vault.load() == .unreadable)
        #expect(vault.forget())
        #expect(vault.load() == .empty)

        try Data(repeating: 0x41, count: VoicePrintVault.maxFileBytes + 1).write(to: vault.url)
        #expect(vault.load() == .unreadable)
        #expect(vault.forget())

        // Card model surfaces unreadable vault and keeps Forget enabled for recovery.
        let cardModel = VoiceIDCardModel.make(isOn: true, enrolled: false, phase: .idle, modelReady: true, vaultUnreadable: true)
        #expect(cardModel.statusWord == "Voiceprint unreadable")
        #expect(!cardModel.statusOK)
        #expect(cardModel.canForget)

        // Gate vaultEpoch invalidation and backward clock jump rejection.
        let ownerVec = VoiceIDTestAudio.axis(0)
        let owner = try #require(VoicePrint(embedding: ownerVec))
        _ = vault.save(owner)
        let clockBox = MutableDateBox(Date(timeIntervalSince1970: 1_800_000_000))
        let gate = VoiceIDGate(
            vault: vault,
            isEnabled: { true },
            embedder: { StaticEmbedder(ownerVec) },
            collecting: VoiceIDCollecting(switchIsOn: { true }),
            now: { clockBox.now }
        )

        let wake: VoiceIDGate.WakeVerdict? = await withCheckedContinuation { done in
            gate.filterWake(audio: VoiceIDTestAudio.tone(1.5), proceed: { done.resume(returning: $0) }, rejected: { done.resume(returning: nil) })
        }
        let verdict = try #require(wake)
        #expect(gate.approvalVoice(wake: verdict) == .match)

        // Backward wall-clock jump (now < wake.at) must fail closed to .unjudged.
        clockBox.advance(by: -10)
        #expect(gate.approvalVoice(wake: verdict) == .unjudged)
        clockBox.advance(by: 10)
        #expect(gate.approvalVoice(wake: verdict) == .match)

        // Re-enrolling bumps vaultEpoch and invalidates prior wake verdicts immediately.
        let replacement = try #require(VoicePrint(embedding: VoiceIDTestAudio.axis(1)))
        #expect(gate.enrolled(replacement))
        #expect(gate.approvalVoice(wake: verdict) == .unjudged)
    }

    @MainActor @Test func scribeKeepTranscriptForQuitReportsDiskWriteFailure() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("zeus-scribe-quit-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let suite = root.appendingPathComponent("prefs").path
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        // Place a regular file where the meetings directory would be created so writes fail cleanly.
        let blockingFile = root.appendingPathComponent("meetings-blocked")
        try Data("block".utf8).write(to: blockingFile)
        let store = ScribeMeetingStore(directory: blockingFile)
        let capture = InertScribeCapture()
        let controller = ScribeController(provider: capture, store: store, cancellationDefaults: defaults, optInDefaults: defaults)

        // Idle controller has nothing to checkpoint -> returns true.
        #expect(controller.keepTranscriptForQuit())

        // Active recording with final segment whose disk write fails -> returns false and surfaces checkpointIssue.
        controller.start(context: nil)
        let id = try #require(controller.phase.sessionID)
        capture.emit(.captureAcknowledged(id))
        for _ in 0..<200 where !controller.isRecording { try await Task.sleep(for: .milliseconds(5)) }
        controller.receive(ScribeTranscriptSegment(
            id: "seg-1", session: id, speaker: .participant("Speaker"), start: 0, end: 1,
            text: "Transcript line that must report failure on quit.", isFinal: true
        ))
        #expect(controller.keepTranscriptForQuit() == false)
        #expect(controller.checkpointIssue != nil)
    }

    @MainActor @Test func updateCoordinatorDropsStaleManualCheckAndClearsManualOfferOnFailure() async throws {
        let suite = NSTemporaryDirectory() + "zeus.update-hard.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        @MainActor final class FeedURLBox { var value = "https://example.com/feed.json" }
        let feedBox = FeedURLBox()
        let source = GateUpdateSource(
            firstOffer: UpdateOffer(latest: ZeusVersion(major: 9, minor: 0, patch: 0)),
            secondOffer: UpdateOffer(latest: ZeusVersion(major: 2, minor: 0, patch: 0))
        )
        let coordinator = UpdateCoordinator(
            defaults: defaults,
            source: source,
            feedSettings: { (false, feedBox.value) }
        )
        // Kick off a slow manual check #1, wait until it enters latestOffer, then start manual check #2.
        let firstTask = Task { await coordinator.checkNow() }
        for await _ in source.firstEnteredStream { break }
        let secondTask = Task { await coordinator.checkNow() }
        await secondTask.value
        #expect(coordinator.checkNote?.contains("2.0") == true)

        // Now let stale manual check #1 finish: it must NOT overwrite checkNote or manualOffer with 9.0!
        source.unlockFirst()
        await firstTask.value
        #expect(coordinator.checkNote?.contains("2.0") == true)
        #expect(coordinator.menuBarBadgeText?.contains("2.0") == true)

        // Clearing the feed URL on the SAME coordinator and running Check now must clear manualOffer and hide the stale badge.
        feedBox.value = ""
        await coordinator.checkNow()
        #expect(coordinator.checkNote == "Add an update feed URL first.")
        #expect(coordinator.badgeState == .hidden)
    }

    @Test func fanWatchdogSourceCompilesWithEintrRetryFdCloseAndOrphanSetRpmGuard() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("zeus-fan-hard-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let source = FanControlController.helperCSource
        #expect(source.contains("while (count < 0 && errno == EINTR)"))
        #expect(source.contains("if (null > 2) close(null)"))
        #expect(source.contains("else if (app <= 1)"))
        try source.write(to: root.appendingPathComponent("helper.c"), atomically: true, encoding: .utf8)

        let harness = """
        #include <signal.h>
        #include <unistd.h>
        #define main zeus_helper_main
        #include "helper.c"
        #undef main
        static void noop_handler(int sig) { (void)sig; }
        int main(void) {
            struct sigaction sa = {0};
            sa.sa_handler = noop_handler;
            sigaction(SIGUSR1, &sa, NULL);
            pid_t parent = getpid();
            pid_t child = fork();
            if (child == 0) {
                usleep(50000);
                kill(parent, SIGUSR1);
                usleep(100000);
                _exit(0);
            }
            /* wait_for_exit must survive SIGUSR1 EINTR and still return 0 when child exits. */
            if (wait_for_exit(child) != 0) return 1;
            return 0;
        }
        """
        let harnessPath = root.appendingPathComponent("harness.c")
        let binaryPath = root.appendingPathComponent("harness")
        try harness.write(to: harnessPath, atomically: true, encoding: .utf8)

        func run(_ exe: String, _ args: [String]) throws -> Int32 {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: exe)
            p.arguments = args
            try p.run()
            p.waitUntilExit()
            return p.terminationStatus
        }

        let built = try run("/usr/bin/clang", [
            "-Wall", "-DZEUS_OWNER_UID=501", "-framework", "IOKit", "-framework", "CoreFoundation",
            harnessPath.path, "-o", binaryPath.path,
        ])
        #expect(built == 0)
        guard built == 0 else { return }
        #expect(try run(binaryPath.path, []) == 0)
    }
}
