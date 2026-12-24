import AVFoundation
import Foundation
import Testing
import ZeusCore
@testable import Zeus

/// Recording durability in the app target. Inert capture, synthetic media, temporary folders only.
@MainActor @Suite("Data safety app")
struct DataSafetyAppTests {
    private final class Capture: ScribeCaptureProvider, @unchecked Sendable {
        private let lock = NSLock()
        private var callback: (@Sendable (ScribeCaptureEvent) -> Void)?
        func start(session: ScribeSessionID, frames: @escaping @Sendable (ScribeAudioFrame) -> Void,
                   events: @escaping @Sendable (ScribeCaptureEvent) -> Void) {
            lock.withLock { callback = events }
        }
        func stop(session: ScribeSessionID) {}
        func send(_ event: ScribeCaptureEvent) { lock.withLock { callback }?(event) }
    }

    private struct Fixture {
        let root: URL
        let suite: String
        let defaults: UserDefaults
        let store: ScribeMeetingStore
        func remove() {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: root)
        }
    }

    private func fixture() throws -> Fixture {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("safety-app-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let suite = root.appendingPathComponent("prefs").path
        return Fixture(root: root, suite: suite, defaults: try #require(UserDefaults(suiteName: suite)),
                       store: ScribeMeetingStore(directory: root.appendingPathComponent("meetings")))
    }

    private func recording(_ controller: ScribeController, _ capture: Capture) async throws -> ScribeSessionID {
        controller.start(context: nil)
        let id = try #require(controller.phase.sessionID)
        capture.send(.captureAcknowledged(id))
        for _ in 0..<400 where !controller.isRecording { try await Task.sleep(for: .milliseconds(5)) }
        #expect(controller.isRecording)
        return id
    }

    private func segment(_ id: ScribeSessionID, final: Bool = true) -> ScribeTranscriptSegment {
        ScribeTranscriptSegment(id: "s1", session: id, speaker: .participant("Fixture"), start: 0, end: 1,
                                text: "Synthetic sentence heard while recording.", isFinal: final)
    }

    // MARK: CAP-1

    @Test(arguments: [false, true])
    func aLiveMeetingIsOnDiskAndDiscardRemovesIt(bySession: Bool) async throws {
        let f = try fixture(); defer { f.remove() }
        let capture = Capture()
        let controller = ScribeController(provider: capture, store: f.store, cancellationDefaults: f.defaults, optInDefaults: f.defaults)
        let id = try await recording(controller, capture)
        controller.receive(segment(id))
        let saved = try #require(f.store.load(id: id.rawValue))
        #expect(saved.transcript.map(\.text) == ["Synthetic sentence heard while recording."])
        #expect(saved.inProgress == true)
        if bySession { controller.cancel(session: id) } else { controller.cancel() }
        #expect(f.store.load(id: id.rawValue) == nil)
    }

    @Test func aMeetingLeftInProgressByACrashComesBackAsAMeeting() throws {
        let f = try fixture(); defer { f.remove() }
        let session = ScribeSessionID()
        var record = ScribeMeetingRecord(id: session.rawValue, title: "Cut off", endedAt: Date(), duration: 5,
                                         notes: ScribeMeetingNotes(), transcript: [segment(session)])
        record.inProgress = true
        try f.store.save(record)
        let controller = ScribeController(store: f.store, cancellationDefaults: f.defaults, optInDefaults: f.defaults)
        #expect(controller.recaps.map(\.title) == ["Cut off"])
        #expect(f.store.load(id: session.rawValue)?.inProgress == nil)
    }

    // MARK: CAP-8

    @Test func aRemovedMeetingCanBeListedRestoredAndDeleted() throws {
        let f = try fixture(); defer { f.remove() }
        let session = ScribeSessionID()
        try f.store.save(ScribeMeetingRecord(id: session.rawValue, title: "Old one", endedAt: Date(), duration: 5,
            notes: ScribeMeetingNotes(), transcript: [segment(session)], attendees: ["Ana Fixture"]))
        let controller = ScribeController(store: f.store, cancellationDefaults: f.defaults, optInDefaults: f.defaults)
        controller.dismissRecap(session)
        #expect(controller.recaps.isEmpty)
        #expect(controller.removedRecaps.map(\.title) == ["Old one"])
        controller.restoreRecap(session)
        #expect(controller.recaps.map(\.title) == ["Old one"])
        #expect(f.store.load(id: session.rawValue)?.dismissedAt == nil)
        #expect(f.store.load(id: session.rawValue)?.attendees == ["Ana Fixture"])
        controller.dismissRecap(session)
        let relaunched = ScribeController(store: f.store, cancellationDefaults: f.defaults, optInDefaults: f.defaults)
        #expect(relaunched.removedRecaps.map(\.title) == ["Old one"])
        relaunched.deletePermanently(session)
        #expect(relaunched.removedRecaps.isEmpty)
        #expect(f.store.load(id: session.rawValue) == nil)
    }

    // MARK: CAP-2

    /// A real recording cut off without finishing: the bytes on disk mid-write must open and hold the video.
    @Test func aRecordingCutOffWithoutFinishingStillOpens() async throws {
        let f = try fixture(); defer { f.remove() }
        let url = f.root.appendingPathComponent("live.mp4")
        let writer = try RecordlyCaptureEngine.makeWriter(url: url, fragmentSeconds: 1)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 64, AVVideoHeightKey: 64,
        ])
        input.expectsMediaDataInRealTime = true
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: 64, kCVPixelBufferHeightKey as String: 64,
        ])
        writer.add(input)
        #expect(writer.startWriting())
        writer.startSession(atSourceTime: .zero)
        for frame in 0..<180 {
            var buffer: CVPixelBuffer?
            CVPixelBufferCreate(nil, 64, 64, kCVPixelFormatType_32BGRA, nil, &buffer)
            let pixels = try #require(buffer)
            CVPixelBufferLockBaseAddress(pixels, [])
            memset(CVPixelBufferGetBaseAddress(pixels), Int32(frame % 251), CVPixelBufferGetDataSize(pixels))
            CVPixelBufferUnlockBaseAddress(pixels, [])
            for _ in 0..<500 where !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(2)) }
            #expect(adaptor.append(pixels, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: 30)))
        }
        try await Task.sleep(for: .seconds(1))
        let cut = f.root.appendingPathComponent("cut.mp4")
        try FileManager.default.copyItem(at: url, to: cut)
        writer.cancelWriting()
        let asset = AVURLAsset(url: cut)
        let tracks = (try? await asset.loadTracks(withMediaType: .video)) ?? []
        #expect(tracks.count == 1)
        let seconds = (try? await asset.load(.duration).seconds) ?? 0
        #expect(seconds > 3)

        // The recovery asks the same question through the editor's loader, of this file and of a few stray bytes.
        let resolved = try #require(realpath(f.root.path, nil))
        defer { free(resolved) }
        let root = String(cString: resolved)
        RecordlyUnfinishedCapture.mark(videoPath: root + "/cut.mp4", audio: RecordlyAudioOptions())
        try Data("\0\0\0\u{18}ftypmp42\0\0\0\0mp42isom".utf8).write(to: URL(fileURLWithPath: root + "/early.mp4"))
        RecordlyUnfinishedCapture.mark(videoPath: root + "/early.mp4", audio: RecordlyAudioOptions())
        let found = await RecordlyCutOffCheck.run(RecordlyCheckpointStore(mediaRoot: root, checkpointRoot: root + "/Checkpoints"))
        #expect(found.map(\.videoPlays) == [false, true], "newest name first: early, then cut")
    }

    @Test func aCancelledRecordingLeavesNoMarker() throws {
        let f = try fixture(); defer { f.remove() }
        let url = f.root.appendingPathComponent("capture-1-cancelled.mp4")
        try Data("bytes".utf8).write(to: url)
        RecordlyUnfinishedCapture.mark(videoPath: url.path, audio: RecordlyAudioOptions())
        RecordlyCaptureEngine.removeCapture(url)
        #expect(try FileManager.default.contentsOfDirectory(atPath: f.root.path).filter { $0.hasPrefix("capture-1-") }.isEmpty)
    }

    /// The microphone file is read the way the editor and the export read it, from a copy taken mid-write.
    @Test func aMicrophoneFileCutOffWithoutFinishingStillPlays() async throws {
        let f = try fixture(); defer { f.remove() }
        let resolved = try #require(realpath(f.root.path, nil))
        defer { free(resolved) }
        let root = URL(fileURLWithPath: String(cString: resolved), isDirectory: true)
        let url = RecordlyCaptureEngine.microphoneURL(in: root, baseName: "live")
        let cut = RecordlyCaptureEngine.microphoneURL(in: root, baseName: "cut")
        let file = try RecordlyCaptureEngine.makeMicFile(url: url, sampleRate: 48_000, channels: 1)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 4_800))
        buffer.frameLength = 4_800
        let samples = try #require(buffer.floatChannelData)
        for index in 0..<4_800 { samples[0][index] = sinf(Float(index) * 0.05) * 0.5 }
        for _ in 0..<100 { try file.write(from: buffer) }
        try FileManager.default.copyItem(at: url, to: cut)
        withExtendedLifetime(file) {}

        let store = RecordlyCheckpointStore(mediaRoot: root.path, checkpointRoot: root.path + "/Checkpoints")
        let media = try store.openValidatedMedia(rawPath: cut.path)
        defer { media.close() }
        let loader = try #require(RecordlyMediaResourceLoader(media: media, purpose: .export))
        defer { loader.invalidate() }
        let asset = loader.makeAsset()
        let track = try #require(try await asset.loadTracks(withMediaType: .audio).first)
        let seconds = try await track.load(.timeRange).duration.seconds
        #expect(seconds > 8, "ten seconds were written before the cut")
        #expect(seconds < 12)
    }

    // MARK: CAP-7

    @Test func theFirstMicrophoneWriteFailureIsReportedOnce() throws {
        struct Full: LocalizedError { var errorDescription: String? { "disk full" } }
        let problems = Box()
        let sink = RecordlyMicSink(write: { _ in throw Full() }, onProblem: { problems.add($0) })
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1))
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 64))
        buffer.frameLength = 64
        sink.handle(buffer)
        sink.handle(buffer)
        #expect(problems.all.count == 1)
        #expect(problems.all.first?.contains("disk full") == true)
    }

    private final class Box: @unchecked Sendable {
        private let lock = NSLock()
        private var values: [String] = []
        var all: [String] { lock.withLock { values } }
        func add(_ value: String) { lock.withLock { values.append(value) } }
    }
}
