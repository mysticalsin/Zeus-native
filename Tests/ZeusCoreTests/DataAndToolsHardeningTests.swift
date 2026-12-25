#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif
import Foundation
import Testing
@testable import ZeusCore

@Suite("Data safety, reminders, and mac tools hardening")
struct DataAndToolsHardeningTests {
    private final class MutableDateClock: @unchecked Sendable {
        private let lock = NSLock()
        private var current: Date
        init(_ initial: Date) { self.current = initial }
        var now: Date { lock.withLock { current } }
        func advance(by seconds: TimeInterval) { lock.withLock { current = current.addingTimeInterval(seconds) } }
    }

    private final class SlowAuthTimerNotifier: TimerNotifying, @unchecked Sendable {
        private let lock = NSLock()
        private let onAuth: @Sendable () -> Void
        private var _scheduled: [(id: String, seconds: TimeInterval)] = []
        var scheduled: [(id: String, seconds: TimeInterval)] { lock.withLock { _scheduled } }
        init(onAuth: @escaping @Sendable () -> Void) { self.onAuth = onAuth }
        func requestAuthorization() async -> Bool { onAuth(); return true }
        func schedule(id: String, title: String, body: String, after seconds: TimeInterval) async throws {
            lock.withLock { _scheduled.append((id, seconds)) }
        }
        func cancel(id: String) {}
    }

    @Test func timerRingControllerDeductsAuthPromptDelayAndSkipsExpiredTimers() async {
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        let clock = MutableDateClock(t0)
        let delayed = SlowAuthTimerNotifier { clock.advance(by: 12) }
        let ring = TimerRingController(notifier: delayed, now: { clock.now })
        var timer = FocusTimer()
        timer.startTimer(seconds: 60, at: t0)
        ring.apply(timer, now: t0)
        await ring.idle()
        #expect(delayed.scheduled.count == 1)
        #expect(delayed.scheduled.first?.seconds == 48)

        // When the consent sheet stayed open past timer expiry, nothing is scheduled.
        let clock2 = MutableDateClock(t0)
        let expired = SlowAuthTimerNotifier { clock2.advance(by: 90) }
        let ring2 = TimerRingController(notifier: expired, now: { clock2.now })
        ring2.apply(timer, now: t0)
        await ring2.idle()
        #expect(expired.scheduled.isEmpty)
    }

    @Test func todoMarkdownReorderCarriesIndentedChildrenWithParentTask() {
        let first = TodoItem(title: "First")
        let second = TodoItem(title: "Second")
        let original = """
        - [ ] First
          - detail A1
          - detail A2
        - [ ] Second
          - detail B1
        """
        let result = TodoMarkdown.rewrite(
            [second, first],
            noteIDs: [first.id, second.id],
            reorder: true,
            in: original
        )
        let expected = """
        - [ ] Second
          - detail B1
        - [ ] First
          - detail A1
          - detail A2
        """
        #expect(result.text == expected)
    }

    @Test func todoSyncReconcileLeavesInMemoryListUntouchedWhenNoteWriteFails() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("zeus-todosync-fail-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        // Place a directory at the target todo note path so writing the note file fails deterministically.
        let blockingDir = root.appendingPathComponent("todos.md", isDirectory: true)
        try fm.createDirectory(at: blockingDir, withIntermediateDirectories: true)
        let connection = BrainConnection(
            source: BrainSource(kind: .markdown, name: "Vault", path: root.path),
            access: .readWrite,
            todo: .note("todos.md")
        )
        let storeFile = root.appendingPathComponent("todos.json")
        var sync = TodoSync(storeFile: storeFile, connection: connection)
        let item = TodoItem(title: "Keep me intact")
        sync.list.items = [item]

        var threw = false
        do {
            try sync.commit()
        } catch {
            threw = true
        }
        #expect(threw)
        #expect(sync.list.items == [item])
        #expect(sync.syncError != nil)
    }

    @Test func recordlyRecoveryClearsBrokenMicAndSurfacesUnplayablePartialFiles() throws {
        let fm = FileManager.default
        let raw = fm.temporaryDirectory.appendingPathComponent("zeus-rec-hard-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: raw, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: raw) }
        let resolvedPtr = try #require(realpath(raw.path, nil))
        defer { free(resolvedPtr) }
        let root = String(cString: resolvedPtr)
        let store = RecordlyCheckpointStore(mediaRoot: root, checkpointRoot: root + "/Checkpoints")

        // Playable video with broken/unplayable mic file -> recovered project must strip micMediaPath and surface broken mic in cutOffNotice.
        let video = root + "/capture-1.mp4"
        let brokenMic = root + "/capture-1-mic.aac"
        try Data("mp4".utf8).write(to: URL(fileURLWithPath: video))
        try Data("broken-aac".utf8).write(to: URL(fileURLWithPath: brokenMic))
        RecordlyUnfinishedCapture.mark(videoPath: video, audio: RecordlyAudioOptions(microphone: true), micLead: 0.4)
        var found = RecordlyUnfinishedCapture.found(inRoot: root)
        try #require(found.count == 1)
        found[0].videoPlays = true
        found[0].microphonePlays = false

        var flow = RecordlyCheckpointFlow()
        guard case .restored(let restored, let media) = flow.restoreIfNeeded(store: store, cutOff: found) else {
            Issue.record("Expected playable video to restore")
            return
        }
        media.close()
        #expect(restored.rawMediaPath == video)
        #expect(restored.micMediaPath == nil)
        #expect(restored.micLeadSeconds == nil)
        #expect(flow.cutOffNotice?.contains(brokenMic) == true)

        // Unplayable partial video on disk must also be surfaced in cutOffNotice instead of silently forgotten.
        let partial = root + "/capture-2-partial.mp4"
        try Data("partial".utf8).write(to: URL(fileURLWithPath: partial))
        RecordlyUnfinishedCapture.mark(videoPath: partial, audio: RecordlyAudioOptions())
        let foundPartial = RecordlyUnfinishedCapture.found(inRoot: root)
        var flow2 = RecordlyCheckpointFlow()
        _ = flow2.restoreIfNeeded(store: store, cutOff: foundPartial)
        #expect(flow2.cutOffNotice?.contains(partial) == true)
    }

    @Test func cleanerProtectsTwoSegmentBundleExtensionsAndMidNameSiblings() {
        func orphan(_ name: String) -> MaintenanceModels.CleanerCandidate {
            .init(category: .orphanContainer, name: name, path: "/h/Library/Containers/\(name)", bytes: 1, ageDays: 90)
        }
        let orphans = CleanerSafetyPolicy.orphans(
            [orphan("app.zeus.share"), orphan("md.obsidian.quicklook"), orphan("app.removed.share")],
            containerID: { _ in nil },
            isInstalled: { ["app.zeus", "md.obsidian"].contains($0) }
        )
        #expect(orphans.map(\.name) == ["app.removed.share"])

        func leftover(_ name: String) -> MaintenanceModels.AppLeftoverItem {
            .init(bucket: "Group Containers", name: name, path: "/g/\(name)", bytes: 1, ageDays: 1)
        }
        let kept = CleanerSafetyPolicy.leftovers(
            [
                leftover("com.g.Chrome.plist"),
                leftover("group.com.g.Chrome.canary.shared"),
                leftover("TEAMID.com.g.Chrome.canary.prefs.plist"),
            ],
            uninstalling: "com.g.Chrome",
            otherInstalled: ["com.g.Chrome.canary"]
        )
        #expect(kept.map(\.name) == ["com.g.Chrome.plist"])
    }

    @Test func finderCutPasteGenerationBlocksStaleCallbacksAndRequiresExactPreLandedIncrement() {
        var state = FinderCutPastePolicy.State()
        func key(_ ch: String, change: Int) -> FinderCutPastePolicy.ShortcutAction {
            state.handleKeyDown(
                enabled: true,
                frontmostBundleID: FinderCutPastePolicy.finderBundleID,
                focusedAXRole: nil,
                keyCharacter: ch,
                command: true, option: false, shift: false, control: false,
                pasteboardChange: change
            )
        }

        // First Cmd+X at baseline 10 -> gen 1. Second Cmd+X at baseline 10 -> gen 2.
        #expect(key("x", change: 10) == .rewriteCutToCopy)
        let firstGen = state.cutGeneration
        #expect(key("x", change: 10) == .rewriteCutToCopy)
        let secondGen = state.cutGeneration
        #expect(secondGen != firstGen)

        // Stale timeout or stale landed callback from gen 1 must not clobber gen 2.
        state.cutNeverLanded(after: 10, generation: firstGen)
        #expect(state.cutPending)
        state.noteCutLanded(99, generation: firstGen)

        // Before noteCutLanded(gen 2), another app bumped pasteboard by +2 (10 -> 12): must pass through, NOT move!
        #expect(key("v", change: 12) == .passThrough)

        // Exact +1 before noteCutLanded arrives (20 -> 21) still moves.
        #expect(key("x", change: 20) == .rewriteCutToCopy)
        #expect(key("v", change: 21) == .rewritePasteToMove)
    }

    @Test func wikiStoreSameSecondCorruptResetsNeverOverwriteEarlierBackupAndKeep0600Mode() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("zeus-wiki-backup-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let store = WikiStore(root: root)
        let fixedNow = Date(timeIntervalSince1970: 1_777_000_000)

        try Data("first-corrupt".utf8).write(to: store.stateURL)
        _ = try store.resetState(now: fixedNow)

        try Data("second-corrupt".utf8).write(to: store.stateURL)
        _ = try store.resetState(now: fixedNow)

        let files = try fm.contentsOfDirectory(atPath: root.path)
        let backups = files.filter { $0.hasPrefix("_state.corrupt-1777000000") && $0.hasSuffix(".json") }.sorted()
        #expect(backups.count == 2)
        let contents = Set(try backups.map { try String(contentsOf: root.appendingPathComponent($0), encoding: .utf8) })
        #expect(contents == Set(["first-corrupt", "second-corrupt"]))
        for name in backups {
            let attrs = try fm.attributesOfItem(atPath: root.appendingPathComponent(name).path)
            #expect((attrs[.posixPermissions] as? NSNumber)?.intValue == 0o600)
        }
    }
}
