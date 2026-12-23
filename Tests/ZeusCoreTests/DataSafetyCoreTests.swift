import CoreGraphics
import Foundation
import Testing
@testable import ZeusCore

/// Durability rules for recordings, notes, memory pages and quitting. Temporary folders and synthetic data only.
@Suite("Data safety")
struct DataSafetyCoreTests {
    private func folder() throws -> URL {
        var path = NSTemporaryDirectory()
        if let resolved = realpath(path, nil) { path = String(cString: resolved); free(resolved) }
        let url = URL(fileURLWithPath: path, isDirectory: true).appendingPathComponent("zeus-safety-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func names(in folder: URL) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
    }

    // MARK: CORE-6

    @Test func aDamagedStickyFileIsSetAsideNeverOverwritten() throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("stickies.json")
        let damaged = Data("{ not notes".utf8)
        try damaged.write(to: file)
        try StickyStore(url: file).save([StickyNote(text: "new")])
        let aside = try #require(try names(in: root).first { $0.hasPrefix("stickies.json.bad-") })
        #expect(try Data(contentsOf: root.appendingPathComponent(aside)) == damaged)
        #expect(StickyStore(url: file).load().map(\.text) == ["new"])
    }

    @Test func loadingADamagedStickyFileKeepsIt() throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("stickies.json")
        try Data("[{".utf8).write(to: file)
        #expect(StickyStore(url: file).load().isEmpty)
        #expect(try names(in: root).contains { $0.hasPrefix("stickies.json.bad-") })
    }

    // MARK: DATA-7

    @Test func anUnreadableMemoryPageIsSetAsideNeverOverwritten() throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("topic-x.json")
        let damaged = Data("{\"newer\":true}".utf8)
        try damaged.write(to: file)
        let page = WikiPage(id: "topic-x", title: "X", updatedAt: Date())
        try WikiStore(root: root).save(page)
        let aside = try #require(try names(in: root).first { $0.hasPrefix("topic-x.json.bad-") })
        #expect(try Data(contentsOf: root.appendingPathComponent(aside)) == damaged)
        #expect(WikiStore(root: root).loadPages().pages.map(\.id) == ["topic-x"])
    }

    // MARK: CAP-1

    @Test func aMeetingStillBeingRecordedStaysOutOfMemory() {
        let session = ScribeSessionID()
        var record = ScribeMeetingRecord(
            id: session.rawValue, title: "Budget review", endedAt: Date(), duration: 60,
            notes: ScribeMeetingNotes(decisions: ["Ship the budget on Friday."]),
            transcript: [ScribeTranscriptSegment(id: "1", session: session, speaker: .participant("Dana Fixture"),
                start: 0, end: 1, text: "We decided to ship the budget on Friday.", isFinal: true)])
        record.inProgress = true
        let live = WikiCompiler.reconcile(meetings: [record], into: [], excluding: [], removeMissing: false, now: Date())
        #expect(live.pages.isEmpty)
        record.inProgress = nil
        let done = WikiCompiler.reconcile(meetings: [record], into: [], excluding: [], removeMissing: false, now: Date())
        #expect(!done.pages.isEmpty)
    }

    // MARK: CAP-7

    @Test func theGapAfterAnInputChangeIsFilledWithSilence() {
        // 10 s of file, the next buffer captured 12.5 s after the first sample: 2.5 s are missing.
        #expect(RecordlyMicSync.silentFrames(firstSample: 100, bufferStart: 112.5, framesWritten: 480_000, sampleRate: 48_000) == 120_000)
        #expect(RecordlyMicSync.silentFrames(firstSample: 100, bufferStart: 109, framesWritten: 480_000, sampleRate: 48_000) == 0)
        #expect(RecordlyMicSync.silentFrames(firstSample: 100, bufferStart: .nan, framesWritten: 0, sampleRate: 48_000) == 0)
        #expect(RecordlyMicSync.silentFrames(firstSample: 0, bufferStart: 90_000, framesWritten: 0, sampleRate: 48_000) == 172_800_000)
    }

    // MARK: CAP-4

    @Test func aStillCursorIsStoredAsTheStartAndEndOfTheRun() {
        var samples: [RecordlyCursorSample] = []
        for tick in 0..<900 {
            RecordlyCursorLog.append(&samples, time: Double(tick) / 30, point: CGPoint(x: 5, y: 5), clicked: false)
        }
        RecordlyCursorLog.append(&samples, time: 30, point: CGPoint(x: 9, y: 9), clicked: false)
        #expect(samples.count == 3)
        #expect(samples[1].time == 899.0 / 30)
    }

    @Test func threeHoursOfMovingCursorStillSaves() throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        let media = root.appendingPathComponent("capture.mp4")
        try Data([1, 2, 3]).write(to: media)
        let store = RecordlyCheckpointStore(mediaRoot: root.path, checkpointRoot: root.path + "/Checkpoints")
        var samples = (0..<324_000).map {
            RecordlyCursorSample(time: Double($0) / 30, point: CGPoint(x: Double($0 % 1920) + 0.25, y: 500.5), clicked: false)
        }
        samples[1_001].clicked = true
        let project = RecordlyProject(source: .display(id: 1),
                                      rawMediaPath: media.path, cursorSamples: samples)
        try store.save(project)
        guard case .found(let restored, let handle) = try store.load() else {
            Issue.record("no checkpoint"); return
        }
        handle.close()
        #expect(restored.cursorSamples.count > 1_000)
        #expect(restored.cursorSamples.contains { $0.clicked })
        #expect(restored.cursorSamples.last?.time == samples.last?.time)
    }

    // MARK: CAP-3

    @Test func aFailedRecordingKeepsItsFilesOnceAFrameWasWritten() throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        let video = root.appendingPathComponent("capture.mp4"), mic = root.appendingPathComponent("capture-mic.m4a")
        for file in [video, mic] { try Data([1]).write(to: file) }
        let message = RecordlyPartialRecording.settle(framesWritten: true, video: video, mic: mic)
        #expect(message?.contains(video.path) == true)
        #expect(try names(in: root) == ["capture-mic.m4a", "capture.mp4"])
        #expect(RecordlyPartialRecording.settle(framesWritten: false, video: video, mic: mic) == nil)
        #expect(try names(in: root).isEmpty)
    }

    // MARK: CAP-6

    @Test func theMicrophoneLeadIsTakenOffTheStart() throws {
        let early = try #require(RecordlyMicSync.clip(videoStart: 0, duration: 10, lead: 0.5))
        #expect(early.micStart == 0.5 && early.delay == 0 && early.duration == 10)
        let late = try #require(RecordlyMicSync.clip(videoStart: 0, duration: 10, lead: -2))
        #expect(late.micStart == 0 && late.delay == 2 && late.duration == 8)
        #expect(RecordlyMicSync.clip(videoStart: 0, duration: 1, lead: -2) == nil)
        var project = RecordlyProject(source: .display(id: 1), rawMediaPath: "/x.mp4")
        project.micLeadSeconds = 0.5
        #expect(try RecordlyProject.decode(project.encoded()).micLeadSeconds == 0.5)
    }

    // MARK: CAP-2

    @Test func quitWaitsForWhatIsStillBeingRecorded() {
        let id = ScribeSessionID()
        let both = QuitRecordingWait(scribe: .recording(id, since: 0), scribeSaveFailed: false, screenRecording: true)
        #expect(both.meeting && both.screen)
        #expect(both.reason?.contains("meeting") == true && both.reason?.contains("screen recording") == true)
        #expect(QuitRecordingWait(scribe: .processing(id), scribeSaveFailed: false, screenRecording: false).meeting)
        // A save that already failed cannot finish by waiting.
        #expect(!QuitRecordingWait(scribe: .processing(id), scribeSaveFailed: true, screenRecording: false).meeting)
        let none = QuitRecordingWait(scribe: .idle, scribeSaveFailed: false, screenRecording: false)
        #expect(none.isEmpty && none.reason == nil)
    }

    @MainActor @Test func theQuitWaitIsBounded() async {
        var polls = 0
        let finished = await QuitRecordingWait.wait(limit: 1, step: 0.25, sleep: { _ in polls += 1 }, done: { false })
        #expect(!finished && polls == 4)
        #expect(await QuitRecordingWait.wait(limit: 1, step: 0.25, sleep: { _ in }, done: { true }))
    }

    // MARK: UI-3

    @Test func anotherKeyTurnsTheFnControlSwitchOff() {
        let preset = Shortcut.stored(.functionControl), other = Shortcut.stored(.rightCommand)
        #expect(DictationFnControlPreset.step(wanted: true, applied: false, current: other, saved: nil) == .write(key: preset, saved: other))
        #expect(DictationFnControlPreset.step(wanted: true, applied: true, current: other, saved: "x") == .switchOff)
        #expect(DictationFnControlPreset.step(wanted: true, applied: true, current: preset, saved: other) == .none)
        #expect(DictationFnControlPreset.step(wanted: false, applied: true, current: preset, saved: other) == .write(key: other, saved: nil))
        #expect(DictationFnControlPreset.step(wanted: false, applied: false, current: other, saved: nil) == .none)
    }

    // MARK: CAP-2 recovery

    @Test func aRecordingLeftUnfinishedByACrashOpensOnTheNextStart() throws {
        let raw = FileManager.default.temporaryDirectory.appendingPathComponent("unfinished-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: raw, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: raw) }
        let resolved = try #require(realpath(raw.path, nil))
        defer { free(resolved) }
        let root = String(cString: resolved)
        let store = RecordlyCheckpointStore(mediaRoot: root, checkpointRoot: root + "/Checkpoints")
        let video = root + "/capture-2-fixture.mp4"
        let mic = root + "/capture-2-fixture-mic.aac"
        try Data("video".utf8).write(to: URL(fileURLWithPath: video))
        try Data("voice".utf8).write(to: URL(fileURLWithPath: mic))
        RecordlyUnfinishedCapture.mark(videoPath: video, audio: RecordlyAudioOptions(microphone: true), micLead: 0.25)

        var flow = RecordlyCheckpointFlow()
        let found = RecordlyUnfinishedCapture.found(inRoot: root).map(playing)
        guard case .restored(let project, _) = flow.restoreIfNeeded(store: store, cutOff: found) else {
            Issue.record("The unfinished recording did not come back.")
            return
        }
        #expect(project.rawMediaPath == video)
        #expect(project.micMediaPath == mic)
        #expect(project.micLeadSeconds == 0.25, "the voice stays in step with the picture")
        #expect(flow.recoveredUnfinished)

        var next = RecordlyCheckpointFlow()
        #expect(RecordlyUnfinishedCapture.found(inRoot: root).isEmpty)
        _ = next.restoreIfNeeded(store: store)
        #expect(!next.recoveredUnfinished, "a recovered recording is announced once")
        #expect(FileManager.default.fileExists(atPath: video) && FileManager.default.fileExists(atPath: mic))
    }

    @Test func aSavedRecordingLeavesNoUnfinishedMarker() throws {
        let raw = FileManager.default.temporaryDirectory.appendingPathComponent("unfinished-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: raw, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: raw) }
        let resolved = try #require(realpath(raw.path, nil))
        defer { free(resolved) }
        let root = String(cString: resolved)
        let store = RecordlyCheckpointStore(mediaRoot: root, checkpointRoot: root + "/Checkpoints")
        let video = root + "/capture-3-fixture.mp4"
        try Data("video".utf8).write(to: URL(fileURLWithPath: video))
        RecordlyUnfinishedCapture.mark(videoPath: video, audio: RecordlyAudioOptions())
        var flow = RecordlyCheckpointFlow()
        #expect(flow.finalize(project: RecordlyProject(source: .display(id: 1), rawMediaPath: video),
                              mediaURL: URL(fileURLWithPath: video), store: store) == .committed)
        #expect(try FileManager.default.contentsOfDirectory(atPath: root).filter { $0.hasSuffix(".unfinished") }.isEmpty)
    }

    private func playing(_ item: RecordlyUnfinishedCapture.Found) -> RecordlyUnfinishedCapture.Found {
        var item = item
        item.videoPlays = true
        item.microphonePlays = item.project.micMediaPath != nil
        return item
    }

    private func recordingsFolder() throws -> (root: String, store: RecordlyCheckpointStore) {
        let raw = FileManager.default.temporaryDirectory.appendingPathComponent("cutoff-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: raw, withIntermediateDirectories: true)
        let resolved = try #require(realpath(raw.path, nil))
        defer { free(resolved) }
        let root = String(cString: resolved)
        return (root, RecordlyCheckpointStore(mediaRoot: root, checkpointRoot: root + "/Checkpoints"))
    }

    private func write(_ path: String) throws {
        try Data("bytes".utf8).write(to: URL(fileURLWithPath: path))
    }

    /// A crash in the first seconds leaves bytes that are not a playable video.
    @Test func anEarlyCrashLeavesTheSavedProjectUntouched() throws {
        let (root, store) = try recordingsFolder()
        defer { try? FileManager.default.removeItem(atPath: root) }
        let good = root + "/capture-1-good.mp4"
        try write(good)
        try store.save(RecordlyProject(createdAt: Date(timeIntervalSinceNow: -100), source: .display(id: 1),
                                       rawMediaPath: good, trimStart: 2))
        let early = root + "/capture-2-early.mp4"
        let mic = root + "/capture-2-early-mic.aac"
        try write(early)
        try write(mic)
        RecordlyUnfinishedCapture.mark(videoPath: early, audio: RecordlyAudioOptions(microphone: true))
        var found = RecordlyUnfinishedCapture.found(inRoot: root)
        try #require(found.count == 1)
        found[0].microphonePlays = true

        var flow = RecordlyCheckpointFlow()
        guard case .restored(let project, _) = flow.restoreIfNeeded(store: store, cutOff: found) else {
            Issue.record("The saved project did not come back.")
            return
        }
        #expect(project.rawMediaPath == good && project.trimStart == 2)
        #expect(!flow.recoveredUnfinished)
        #expect(flow.cutOffNotice?.contains(mic) == true, "the person is told where the voice is")
        #expect(RecordlyUnfinishedCapture.found(inRoot: root).isEmpty, "told once, not at every start")
        #expect(FileManager.default.fileExists(atPath: early) && FileManager.default.fileExists(atPath: mic))
    }

    @Test func aBrokenNewestRecordingLetsTheOlderOneComeBack() throws {
        let (root, store) = try recordingsFolder()
        defer { try? FileManager.default.removeItem(atPath: root) }
        let older = root + "/capture-1-older.mp4"
        let newest = root + "/capture-2-newest.mp4"
        for path in [older, newest] {
            try write(path)
            RecordlyUnfinishedCapture.mark(videoPath: path, audio: RecordlyAudioOptions())
        }
        let found = RecordlyUnfinishedCapture.found(inRoot: root).map { item in
            item.project.rawMediaPath == older ? playing(item) : item
        }
        var flow = RecordlyCheckpointFlow()
        guard case .restored(let project, _) = flow.restoreIfNeeded(store: store, cutOff: found) else {
            Issue.record("The older recording did not come back.")
            return
        }
        #expect(project.rawMediaPath == older)
    }

    /// A marker left unread until after a later recording was saved must not replace that one.
    @Test func aCutOffRecordingOlderThanTheSavedProjectDoesNotReplaceIt() throws {
        let (root, store) = try recordingsFolder()
        defer { try? FileManager.default.removeItem(atPath: root) }
        let old = root + "/capture-1-old.mp4"
        try write(old)
        RecordlyUnfinishedCapture.mark(videoPath: old, audio: RecordlyAudioOptions())
        let later = root + "/capture-2-later.mp4"
        try write(later)
        try store.save(RecordlyProject(createdAt: Date(timeIntervalSinceNow: 100), source: .display(id: 1), rawMediaPath: later))
        var flow = RecordlyCheckpointFlow()
        guard case .restored(let project, _) = flow.restoreIfNeeded(
            store: store, cutOff: RecordlyUnfinishedCapture.found(inRoot: root).map(playing)) else {
            Issue.record("The saved project did not come back.")
            return
        }
        #expect(project.rawMediaPath == later)
        #expect(flow.cutOffNotice?.contains(old) == true)
    }
}
