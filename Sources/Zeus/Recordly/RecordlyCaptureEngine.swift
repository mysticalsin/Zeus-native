import AppKit
import AVFoundation
import CoreGraphics
import CoreMedia
import Foundation
import os
import ScreenCaptureKit
import ZeusCore

enum RecordlyScreenCaptureCatalog {
    static func snapshot(from content: SCShareableContent) -> RecordlySourceSelection.CatalogSnapshot {
        RecordlySourceSelection.CatalogSnapshot(
            displays: content.displays.compactMap { display in
                guard display.displayID != 0 else { return nil }
                return .init(id: display.displayID, frame: display.frame)
            },
            windows: content.windows.compactMap { window in
                RecordlySourceSelection.windowBinding(
                    number: Int(window.windowID),
                    ownerProcessID: window.owningApplication?.processID,
                    title: window.title,
                    frame: window.frame,
                    isOnScreen: window.isOnScreen,
                    ownerName: window.owningApplication?.applicationName
                )
            }
        )
    }
}

struct RecordlyScreenCaptureCatalogProvider: RecordlySourceCatalogProvider {
    func loadCatalog() async -> RecordlySourceCatalogLoadResult {
        guard RecordlyPermissionGate.screenRecordingReady() else {
            return .denied(reason: RecordlyCaptureError.permissionDenied.localizedDescription)
        }
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            return .loaded(RecordlyScreenCaptureCatalog.snapshot(from: content))
        } catch {
            return .failed(reason: error.localizedDescription)
        }
    }
}

enum RecordlyCaptureError: LocalizedError {
    case permissionDenied
    case noSource(String)
    case writer(String)
    case stream(String)

    var errorDescription: String? {
        switch self {
        case .permissionDenied:
            "Screen Recording is off. Turn Zeus on in System Settings, Privacy and Security, Screen & System Audio Recording."
        case .noSource(let reason): reason
        case .writer(let message): message
        case .stream(let message): message
        }
    }
}

/// ScreenCaptureKit capture to MP4 via AVAssetWriter.
///
/// Everything a recording owns (stream, writer, inputs, file) lives in one `Active` value tagged with its attempt.
/// It is published under `stateLock` before the stream starts, so the sample and stop callbacks can check stream
/// identity, and every failure or cancel path unwinds exactly that attempt. One attempt owns the engine at a time;
/// the legacy `beginCapture`/`endCapture` pair uses attempt 0 and shares the same gate.
final class RecordlyCaptureEngine: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    private typealias StopHook = @Sendable (RecordlyRecordingAttempt, String) -> Void

    private struct Active {
        let attempt: RecordlyRecordingAttempt
        let stream: SCStream
        let writer: AVAssetWriter
        let videoInput: AVAssetWriterInput
        let audioInput: AVAssetWriterInput?
        let micRecorder: RecordlyMicRecorder?
        let url: URL
        let onUnexpectedStop: StopHook?
        /// Set once the stream's stop is expected or already reported, so the delegate reports at most once.
        var finishing = false
        var writerFailureReported = false
        var timeline = RecordlyCaptureTimeline()
        var micLeadMarked = false
    }

    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Zeus", category: "recordly")
    private static let legacyAttempt = RecordlyRecordingAttempt(id: 0)

    private let queue = DispatchQueue(label: "zeus.recordly.capture")
    private let stateLock = OSAllocatedUnfairLock()
    /// Latest system-audio peak (0...1) and when it arrived. Written on the capture queue, read by the page's meter.
    private let levelLock = OSAllocatedUnfairLock<(peak: Float, at: TimeInterval)>(initialState: (0, 0))
    /// Latest microphone peak (0...1) and when it arrived. Written by RecordlyMicRecorder, read by the page's meter.
    private let micLevelLock = OSAllocatedUnfairLock<(peak: Float, at: TimeInterval)>(initialState: (0, 0))
    private let micProblemLock = OSAllocatedUnfairLock<String?>(initialState: nil)
    // Guarded by stateLock.
    private var owner: RecordlyRecordingAttempt?
    private var beginInFlight = false
    private var cancelRequested = false
    private var active: Active?
    // Main actor only.
    private var cursorSamples: [RecordlyCursorSample] = []
    private var cursorTimer: Timer?

    @MainActor
    func record(
        intent: RecordlySourceSelection.SelectionIntent,
        audio: RecordlyAudioOptions,
        exclusions: RecordlyCaptureExclusions,
        duration: TimeInterval,
        to directory: URL
    ) async throws -> (URL, [RecordlyCursorSample], RecordlySourceSelection.ResolvedSource) {
        let (_, resolved) = try await beginCapture(intent: intent, audio: audio, exclusions: exclusions, directory: directory)
        do {
            try await Task.sleep(for: .seconds(duration))
        } catch {
            await cancelAttempt(Self.legacyAttempt)
            throw error
        }
        let (url, samples, _, _) = try await endAttempt(Self.legacyAttempt)
        return (url, samples, resolved)
    }

    /// Legacy/debug entry. Shares the engine's single-owner gate with the session port.
    @MainActor
    func beginCapture(
        intent: RecordlySourceSelection.SelectionIntent,
        audio: RecordlyAudioOptions,
        exclusions: RecordlyCaptureExclusions,
        directory: URL
    ) async throws -> (URL, RecordlySourceSelection.ResolvedSource) {
        try await startAttempt(
            intent: intent,
            systemAudio: audio.systemAudio,
            microphone: audio.microphone,
            regionCrop: nil,
            excludeZeusWindows: exclusions.excludeZeusWindows,
            directory: directory,
            attempt: Self.legacyAttempt,
            onUnexpectedStop: nil
        )
    }

    @MainActor
    func endCapture() async throws -> (URL, [RecordlyCursorSample]) {
        let (url, samples, _, _) = try await endAttempt(Self.legacyAttempt)
        return (url, samples)
    }

    // MARK: Ownership gate

    private func claim(_ attempt: RecordlyRecordingAttempt) throws {
        let busy = stateLock.withLockUnchecked { () -> Bool in
            if self.owner != nil { return true }
            self.owner = attempt
            self.beginInFlight = true
            self.cancelRequested = false
            return false
        }
        if busy { throw RecordlyCaptureError.stream("Another recording is already starting or running.") }
    }

    private func finishBegin(_ attempt: RecordlyRecordingAttempt, keepOwner: Bool) {
        stateLock.withLockUnchecked {
            guard self.owner == attempt else { return }
            self.beginInFlight = false
            if !keepOwner {
                self.owner = nil
                self.cancelRequested = false
            }
        }
    }

    private func isCancelled(_ attempt: RecordlyRecordingAttempt) -> Bool {
        stateLock.withLockUnchecked { () -> Bool in self.owner == attempt && self.cancelRequested }
    }

    private func release(_ attempt: RecordlyRecordingAttempt) {
        stateLock.withLockUnchecked {
            guard self.owner == attempt else { return }
            self.owner = nil
            self.beginInFlight = false
            self.cancelRequested = false
        }
    }

    private func takeActive(_ attempt: RecordlyRecordingAttempt) -> Active? {
        stateLock.withLockUnchecked { () -> Active? in
            guard let current = self.active, current.attempt == attempt else { return nil }
            self.active = nil
            return current
        }
    }

    // MARK: Start

    @MainActor
    private func startAttempt(
        intent: RecordlySourceSelection.SelectionIntent,
        systemAudio: Bool,
        microphone: Bool,
        regionCrop: RecordlyVerifiedRegionCrop?,
        excludeZeusWindows: Bool,
        directory: URL,
        attempt: RecordlyRecordingAttempt,
        onUnexpectedStop: StopHook?
    ) async throws -> (URL, RecordlySourceSelection.ResolvedSource) {
        try claim(attempt)
        do {
            let result = try await startOwned(
                intent: intent,
                systemAudio: systemAudio,
                microphone: microphone,
                regionCrop: regionCrop,
                excludeZeusWindows: excludeZeusWindows,
                directory: directory,
                attempt: attempt,
                onUnexpectedStop: onUnexpectedStop
            )
            finishBegin(attempt, keepOwner: true)
            return result
        } catch {
            finishBegin(attempt, keepOwner: false)
            throw error
        }
    }

    private func throwIfCancelled(_ attempt: RecordlyRecordingAttempt) throws {
        if isCancelled(attempt) { throw CancellationError() }
    }

    @MainActor
    private func startOwned(
        intent: RecordlySourceSelection.SelectionIntent,
        systemAudio: Bool,
        microphone: Bool,
        regionCrop: RecordlyVerifiedRegionCrop?,
        excludeZeusWindows: Bool,
        directory: URL,
        attempt: RecordlyRecordingAttempt,
        onUnexpectedStop: StopHook?
    ) async throws -> (URL, RecordlySourceSelection.ResolvedSource) {
        guard RecordlyPermissionGate.screenRecordingReady() else { throw RecordlyCaptureError.permissionDenied }
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        // Stop or Cancel may have landed while the catalog was loading; check before anything native starts.
        try throwIfCancelled(attempt)
        let catalog = RecordlyScreenCaptureCatalog.snapshot(from: content)
        let outcome = RecordlySourceSelection.resolve(intent: intent, in: catalog, permission: .granted)
        let validatedSource: RecordlySourceSelection.ResolvedSource
        switch outcome {
        case .ready(let value): validatedSource = value
        case .denied(let reason), .lostSource(let reason), .invalidIntent(let reason): throw RecordlyCaptureError.noSource(reason)
        }
        let source = validatedSource
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let ownApps = excludeZeusWindows ? content.applications.filter { $0.processID == ownPID } : []

        let filter: SCContentFilter
        let width: Int
        let height: Int
        var sourceRectToApply: CGRect?

        switch source.kind {
        case .display:
            guard let id = source.displayID else { throw RecordlyCaptureError.noSource("Choose a display explicitly.") }
            let matches = content.displays.filter { $0.displayID == id }
            guard matches.count == 1, let display = matches.first else {
                throw RecordlyCaptureError.noSource("The selected display is no longer available. Choose another display explicitly.")
            }
            filter = SCContentFilter(display: display, excludingApplications: ownApps, exceptingWindows: [])
            if let crop = regionCrop, crop.displayID == display.displayID {
                sourceRectToApply = crop.sourceRect
                width = crop.outputPixelWidth
                height = crop.outputPixelHeight
            } else {
                width = display.width
                height = display.height
            }
        case .window:
            guard let number = source.windowNumber, let token = source.windowIdentityToken else {
                throw RecordlyCaptureError.noSource("Choose a window explicitly.")
            }
            let matches = content.windows.filter { window in
                guard let binding = RecordlySourceSelection.windowBinding(number: Int(window.windowID), ownerProcessID: window.owningApplication?.processID, title: window.title, frame: window.frame, isOnScreen: window.isOnScreen) else { return false }
                return binding.number == number && binding.identityToken == token
            }
            guard matches.count == 1, let window = matches.first else { throw RecordlyCaptureError.noSource("The selected window is no longer available. Choose another window explicitly.") }
            filter = SCContentFilter(desktopIndependentWindow: window)
            width = Int(window.frame.width)
            height = Int(window.frame.height)
        case .region:
            throw RecordlyCaptureError.noSource("Region capture is unavailable until its coordinate-space contract is verified.")
        }

        let configuration = SCStreamConfiguration()
        configuration.width = max(width & ~1, 2)
        configuration.height = max(height & ~1, 2)
        if let sourceRectToApply {
            configuration.sourceRect = sourceRectToApply
        }
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: 30)
        // The export currently crops the recorded image; it does not render a replacement cursor.
        configuration.showsCursor = true
        configuration.capturesAudio = systemAudio
        configuration.excludesCurrentProcessAudio = true

        try Self.preparePrivateDirectory(directory)
        let baseName = "capture-\(Int(Date().timeIntervalSince1970))-\(UUID().uuidString)"
        let url = directory.appendingPathComponent("\(baseName).mp4")
        let micURL = Self.microphoneURL(in: directory, baseName: baseName)
        let writer = try Self.makeWriter(url: url)

        // From here on this attempt owns a writer (and soon a stream); any throw unwinds exactly that.
        // The stream is also held here, because a cancel can take the published copy while startCapture is still
        // pending; the stream must then be stopped again once startCapture has returned.
        var attemptStream: SCStream?
        var attemptMicRecorder: RecordlyMicRecorder?
        do {
            let videoSettings: [String: Any] = [
                AVVideoCodecKey: AVVideoCodecType.h264,
                AVVideoWidthKey: configuration.width,
                AVVideoHeightKey: configuration.height,
            ]
            let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
            videoInput.expectsMediaDataInRealTime = true
            guard writer.canAdd(videoInput) else { throw RecordlyCaptureError.writer("Video track unavailable.") }
            writer.add(videoInput)

            var audioInput: AVAssetWriterInput?
            if systemAudio {
                let audioSettings: [String: Any] = [
                    AVFormatIDKey: kAudioFormatMPEG4AAC,
                    AVSampleRateKey: 48_000,
                    AVNumberOfChannelsKey: 2,
                    AVEncoderBitRateKey: 128_000,
                ]
                let input = AVAssetWriterInput(mediaType: .audio, outputSettings: audioSettings)
                input.expectsMediaDataInRealTime = true
                guard writer.canAdd(input) else {
                    throw RecordlyCaptureError.writer("System audio could not be recorded. Turn off System Audio or try again.")
                }
                writer.add(input)
                audioInput = input
            }

            micProblemLock.withLock { $0 = nil }
            if microphone && AVCaptureDevice.authorizationStatus(for: .audio) == .authorized {
                let problem: @Sendable (String) -> Void = { [micProblemLock] text in micProblemLock.withLock { $0 = text } }
                let recorder = RecordlyMicRecorder(outputURL: micURL, onProblem: problem) { [weak self] peak in
                    guard let self else { return }
                    let now = ProcessInfo.processInfo.systemUptime
                    self.micLevelLock.withLock { $0 = (peak, now) }
                }
                if recorder.start() {
                    try? Self.restrictFile(micURL)
                    attemptMicRecorder = recorder
                }
            }

            guard writer.startWriting() else {
                throw RecordlyCaptureError.writer(writer.error?.localizedDescription ?? "Writer failed.")
            }
            try Self.restrictFile(url)
            RecordlyUnfinishedCapture.mark(videoPath: url.path, audio: RecordlyAudioOptions(
                microphone: attemptMicRecorder != nil, systemAudio: systemAudio))
            try throwIfCancelled(attempt)

            let stream = SCStream(filter: filter, configuration: configuration, delegate: self)
            attemptStream = stream
            // Published before any output is registered or capture starts, so callbacks can match this stream.
            stateLock.withLockUnchecked {
                self.active = Active(
                    attempt: attempt,
                    stream: stream,
                    writer: writer,
                    videoInput: videoInput,
                    audioInput: audioInput,
                    micRecorder: attemptMicRecorder,
                    url: url,
                    onUnexpectedStop: onUnexpectedStop
                )
            }
            try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
            if systemAudio {
                try stream.addStreamOutput(self, type: .audio, sampleHandlerQueue: queue)
            }
            try await stream.startCapture()

            // A cancel during the await already took the active value; never report success for it.
            let stillOwned = stateLock.withLockUnchecked { () -> Bool in
                self.active?.attempt == attempt && !(self.owner == attempt && self.cancelRequested)
            }
            guard stillOwned else { throw CancellationError() }
        } catch {
            attemptMicRecorder?.cancelAndDelete()
            await unwind(attempt, writer: writer, url: url)
            // Whether or not unwind found the published copy, a started stream must not outlive a failed attempt.
            if let attemptStream { try? await attemptStream.stopCapture() }
            throw error
        }

        cursorSamples = []
        startCursorLogging()
        return (url, validatedSource)
    }

    static func makeWriter(url: URL, fragmentSeconds: Double = 10) throws -> AVAssetWriter {
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        // The index is written as it goes, so a recording cut off by a crash or a kill still opens.
        writer.movieFragmentInterval = CMTime(seconds: fragmentSeconds, preferredTimescale: 600)
        return writer
    }

    /// AAC as a plain stream (ADTS): every packet carries its own header, so a file cut off by a crash still plays.
    /// An `.m4a` keeps its index to the end and is unreadable without it.
    static func microphoneURL(in directory: URL, baseName: String) -> URL {
        directory.appendingPathComponent("\(baseName)-mic.aac")
    }

    static func makeMicFile(url: URL, sampleRate: Double, channels: Int) throws -> AVAudioFile {
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: channels,
            AVEncoderBitRateKey: 128_000,
        ]
        return try AVAudioFile(forWriting: url, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
    }

    /// Removes the video of a recording that was cancelled or never started, and its unfinished marker.
    static func removeCapture(_ url: URL) {
        try? FileManager.default.removeItem(at: url)
        RecordlyUnfinishedCapture.clear(videoPath: url.path)
    }

    /// Tears down one attempt's native resources and removes its partial file. Safe to repeat; a published
    /// attempt is taken exactly once, otherwise the caller's local writer is cancelled.
    @MainActor
    private func unwind(_ attempt: RecordlyRecordingAttempt, writer: AVAssetWriter?, url: URL?) async {
        cursorTimer?.invalidate()
        cursorTimer = nil
        cursorSamples = []
        if let taken = takeActive(attempt) {
            taken.micRecorder?.cancelAndDelete()
            // Stopping a stream that never started throws; that is fine here.
            try? await taken.stream.stopCapture()
            Self.cancelIfLive(taken.writer)
            Self.removeCapture(taken.url)
        } else if let writer {
            Self.cancelIfLive(writer)
            if let url { Self.removeCapture(url) }
        }
    }

    private static func cancelIfLive(_ writer: AVAssetWriter) {
        if writer.status == .writing || writer.status == .unknown { writer.cancelWriting() }
    }

    // MARK: Private storage (privacy: owner-only media directory and files)

    private static func preparePrivateDirectory(_ directory: URL) throws {
        let fileManager = FileManager.default
        try fileManager.createDirectory(
            at: directory,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        let attributes = try fileManager.attributesOfItem(atPath: directory.path)
        guard (attributes[.type] as? FileAttributeType) == .typeDirectory,
              (attributes[.ownerAccountID] as? NSNumber)?.uint32Value == getuid()
        else {
            throw RecordlyCaptureError.writer("The recordings folder is not a private folder owned by you, so nothing was recorded.")
        }
        try fileManager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
    }

    /// The writer creates the file inside the 0700 folder; this narrows it to owner-only as well.
    private static func restrictFile(_ url: URL) throws {
        if chmod(url.path, 0o600) != 0, errno != ENOENT {
            throw RecordlyCaptureError.writer("The recording file could not be made private.")
        }
    }

    // MARK: Cursor

    /// Adds the microphone lead to the marker once both have started, so a cut-off recording reopens in step.
    @MainActor
    private func markMicLead() {
        let known = stateLock.withLockUnchecked { () -> (video: String, audio: RecordlyAudioOptions, lead: Double)? in
            guard let current = active, !current.micLeadMarked, let origin = current.timeline.origin,
                  let started = current.micRecorder?.firstSampleHostTime else { return nil }
            active?.micLeadMarked = true
            let audio = RecordlyAudioOptions(microphone: true, systemAudio: current.audioInput != nil)
            return (current.url.path, audio, origin - started)
        }
        if let known { RecordlyUnfinishedCapture.mark(videoPath: known.video, audio: known.audio, micLead: known.lead) }
    }

    private func startCursorLogging() {
        cursorTimer?.invalidate()
        cursorTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.markMicLead()
                let hostTime = CMClockGetTime(CMClockGetHostTimeClock()).seconds
                guard let t = self.stateLock.withLockUnchecked({
                    self.active?.timeline.elapsed(at: hostTime)
                }) else { return }
                let point = NSEvent.mouseLocation
                let flags = NSEvent.pressedMouseButtons
                let clicked = flags != 0
                RecordlyCursorLog.append(&self.cursorSamples, time: t, point: point, clicked: clicked)
            }
        }
    }

    // MARK: Callbacks

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard CMSampleBufferDataIsReady(sampleBuffer) else { return }
        let track = RecordlySampleRoute.track(for: sampleKind(for: type))
        if track == .audio {
            let peak = Self.peak(of: sampleBuffer)
            let now = ProcessInfo.processInfo.systemUptime
            levelLock.withLock { $0 = (peak, now) }
        }
        if track == .video {
            guard let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
                  let rawStatus = attachments.first?[.status] as? Int,
                  SCFrameStatus(rawValue: rawStatus) == .complete
            else { return }
        }
        // withLock is @Sendable. CMSampleBuffer and AVAssetWriterInput are not, so append stays here.
        let failure = stateLock.withLockUnchecked { () -> (RecordlyRecordingAttempt, StopHook, String)? in
            // Only the stream the current attempt owns may feed its writer; frames from an older stream are dropped.
            guard var current = self.active, current.stream === stream else { return nil }
            if current.writer.status == .failed, !current.writerFailureReported, let hook = current.onUnexpectedStop {
                current.writerFailureReported = true
                self.active = current
                return (current.attempt, hook, current.writer.error?.localizedDescription ?? "The recording could not be written.")
            }
            guard current.writer.status == .writing else { return nil }
            let input: AVAssetWriterInput?
            switch track {
            case .video: input = current.videoInput
            case .audio: input = current.audioInput
            case .drop: input = nil
            }
            guard let input, input.isReadyForMoreMediaData else { return nil }
            switch current.timeline.admit(presentationTime: sampleBuffer.presentationTimeStamp.seconds, isVideo: track == .video) {
            case .drop: return nil
            case .startSession: current.writer.startSession(atSourceTime: sampleBuffer.presentationTimeStamp)
            case .append: break
            }
            self.active = current
            guard !input.append(sampleBuffer), !current.writerFailureReported, let hook = current.onUnexpectedStop else { return nil }
            current.writerFailureReported = true
            self.active = current
            return (current.attempt, hook, current.writer.error?.localizedDescription ?? "A recording frame could not be written.")
        }
        if let (attempt, hook, message) = failure { hook(attempt, message) }
    }

    /// Linear peak (0...1) of the system audio the stream is delivering, or 0 once no audio arrived for 0.3 s.
    /// Read-only: it never touches the writer.
    func currentLevel() -> Float {
        let latest = levelLock.withLock { $0 }
        return ProcessInfo.processInfo.systemUptime - latest.at > 0.3 ? 0 : latest.peak
    }

    /// An attempt still owns native resources (starting, recording, or writing its file).
    var holdsAttempt: Bool { stateLock.withLockUnchecked { owner != nil } }

    /// What went wrong with the microphone during the current recording, if anything.
    var micProblem: String? { micProblemLock.withLock { $0 } }

    /// Linear peak (0...1) of the live microphone recorder, or 0 once no audio arrived for 0.3 s.
    func currentMicLevel() -> Float {
        let latest = micLevelLock.withLock { $0 }
        return ProcessInfo.processInfo.systemUptime - latest.at > 0.3 ? 0 : latest.peak
    }

    /// Peak of the first contiguous run of 32-bit float samples, which is what ScreenCaptureKit delivers.
    /// Any other layout reads as silence rather than guessing.
    private static func peak(of sampleBuffer: CMSampleBuffer) -> Float {
        guard let format = CMSampleBufferGetFormatDescription(sampleBuffer),
              let description = CMAudioFormatDescriptionGetStreamBasicDescription(format)?.pointee,
              description.mFormatID == kAudioFormatLinearPCM,
              description.mFormatFlags & kAudioFormatFlagIsFloat != 0,
              description.mBitsPerChannel == 32,
              let block = CMSampleBufferGetDataBuffer(sampleBuffer) else { return 0 }
        var length = 0
        var pointer: UnsafeMutablePointer<CChar>?
        guard CMBlockBufferGetDataPointer(block, atOffset: 0, lengthAtOffsetOut: &length, totalLengthOut: nil,
                                          dataPointerOut: &pointer) == kCMBlockBufferNoErr,
              let pointer, length >= MemoryLayout<Float>.size else { return 0 }
        let count = length / MemoryLayout<Float>.size
        return pointer.withMemoryRebound(to: Float.self, capacity: count) { samples in
            var peak: Float = 0
            for index in 0..<count {
                let value = abs(samples[index])
                if value.isFinite, value > peak { peak = value }
            }
            return min(peak, 1)
        }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        let report = stateLock.withLockUnchecked { () -> (attempt: RecordlyRecordingAttempt, hook: StopHook)? in
            guard var current = self.active, current.stream === stream, !current.finishing,
                  let hook = current.onUnexpectedStop else { return nil }
            current.finishing = true
            self.active = current
            return (current.attempt, hook)
        }
        guard let report else { return }
        report.hook(report.attempt, "Screen recording stopped unexpectedly: \(error.localizedDescription)")
    }

    private func sampleKind(for type: SCStreamOutputType) -> RecordlySampleKind {
        if #available(macOS 15.0, *), type == .microphone {
            return .microphone
        }
        switch type {
        case .screen: return .screen
        case .audio: return .systemAudio
        default: return .microphone
        }
    }

    // MARK: Finish and cancel

    @MainActor
    private func endAttempt(_ attempt: RecordlyRecordingAttempt) async throws -> (URL, [RecordlyCursorSample], URL?, Double?) {
        cursorTimer?.invalidate()
        cursorTimer = nil
        var streamAlreadyStopped = false
        let current = stateLock.withLockUnchecked { () -> Active? in
            guard var value = self.active, value.attempt == attempt else { return nil }
            streamAlreadyStopped = value.finishing
            value.finishing = true
            self.active = value
            return value
        }
        guard let current else {
            release(attempt)
            throw RecordlyCaptureError.writer("Nothing was written.")
        }

        var stopError: Error?
        // The stop callback already marked this stream finished; stopping a dead stream again could never return.
        if !streamAlreadyStopped {
            do {
                try await current.stream.stopCapture()
            } catch {
                stopError = error
            }
        }
        guard let taken = takeActive(attempt) else {
            release(attempt)
            throw RecordlyCaptureError.writer("The recording was cancelled before it finished.")
        }
        let micURL = taken.micRecorder?.stopAndFinalize()
        // How long the microphone had been running when the first video frame arrived.
        let micLead: Double? = if let origin = taken.timeline.origin, let started = taken.micRecorder?.firstSampleHostTime {
            origin - started
        } else {
            nil
        }
        if taken.writer.status == .writing, taken.timeline.origin != nil {
            taken.videoInput.markAsFinished()
            taken.audioInput?.markAsFinished()
            await taken.writer.finishWriting()
        } else {
            Self.cancelIfLive(taken.writer)
        }

        let samples = cursorSamples
        cursorSamples = []

        if taken.writer.status == .completed {
            if let stopError {
                Self.log.error("Recordly stream stop reported an error: \(stopError.localizedDescription, privacy: .public)")
            }
            do { try Self.restrictFile(taken.url) } catch {
                Self.log.error("Recordly could not restrict the finished recording's permissions.")
            }
            if let micURL {
                try? Self.restrictFile(micURL)
            }
            release(attempt)
            return (taken.url, samples, micURL, micLead)
        }

        let writerMessage = taken.writer.error?.localizedDescription
            ?? (taken.timeline.origin == nil ? "The recording stopped before a complete video frame arrived. Please try again." : "Export incomplete.")
        // Only a recording with no frame at all is removed.
        let kept = RecordlyPartialRecording.settle(framesWritten: taken.timeline.origin != nil, video: taken.url, mic: micURL)
        if kept == nil {
            RecordlyUnfinishedCapture.clear(videoPath: taken.url.path)
        } else {
            try? Self.restrictFile(taken.url)
            if let micURL { try? Self.restrictFile(micURL) }
        }
        release(attempt)
        var message = writerMessage
        if let stopError { message += " The capture stream also reported: \(stopError.localizedDescription)" }
        if let kept { message += " \(kept)" }
        throw RecordlyCaptureError.writer(message)
    }

    /// Marks the attempt cancelled and unwinds whatever it has published. A begin still in flight sees the mark at
    /// its next check and unwinds its own local resources before it returns.
    @MainActor
    private func cancelAttempt(_ attempt: RecordlyRecordingAttempt) async {
        let ownsAttempt = stateLock.withLockUnchecked { () -> Bool in
            guard self.owner == attempt else { return false }
            self.cancelRequested = true
            return true
        }
        guard ownsAttempt else { return }
        await unwind(attempt, writer: nil, url: nil)
        stateLock.withLockUnchecked {
            guard self.owner == attempt, !self.beginInFlight else { return }
            self.owner = nil
            self.cancelRequested = false
        }
    }

    private static func portFailure(_ error: RecordlyCaptureError) -> RecordlyPortFailure {
        switch error {
        case .permissionDenied: .permissionDenied(error.localizedDescription)
        case .noSource(let reason): .noSource(reason)
        case .writer(let message), .stream(let message): .engine(message)
        }
    }
}

/// Writes microphone buffers and says so the first time one cannot be written.
final class RecordlyMicSink: @unchecked Sendable {
    private let write: (AVAudioPCMBuffer) throws -> Void
    private let onProblem: @Sendable (String) -> Void

    init(write: @escaping (AVAudioPCMBuffer) throws -> Void, onProblem: @escaping @Sendable (String) -> Void) {
        self.write = write
        self.onProblem = onProblem
    }

    private let lock = NSLock()
    private var reported = false

    func handle(_ buffer: AVAudioPCMBuffer) {
        do {
            try write(buffer)
        } catch {
            report("The microphone audio could not be written, so your voice may be missing: \(error.localizedDescription)")
        }
    }

    func report(_ message: String) {
        let first = lock.withLock { () -> Bool in
            defer { reported = true }
            return !reported
        }
        if first { onProblem(message) }
    }
}

/// Separate microphone sidecar recorder using `AVAudioEngine` so mic audio stays independent
/// of ScreenCaptureKit's system audio track and can be muted/mixed independently in the Editor.
private final class RecordlyMicRecorder: @unchecked Sendable {
    private let outputURL: URL
    private let onPeak: (@Sendable (Float) -> Void)?
    private let lock = NSLock()
    private let engine = AVAudioEngine()
    private var file: AVAudioFile?
    private var converter: AVAudioConverter?
    private var active = false
    private var wroteFrames = false
    private var firstHostTime: Double?
    private var framesWritten: Int64 = 0
    /// Set after a restart: the next buffer is preceded by silence for the time the input was away.
    private var fillGap = false
    private var sink: RecordlyMicSink?
    private var configurationObserver: NSObjectProtocol?
    private let onProblem: @Sendable (String) -> Void

    init(outputURL: URL, onProblem: @escaping @Sendable (String) -> Void, onPeak: (@Sendable (Float) -> Void)? = nil) {
        self.outputURL = outputURL
        self.onProblem = onProblem
        self.onPeak = onPeak
    }

    /// Host-clock time of the first sample written to the file.
    var firstSampleHostTime: Double? { lock.withLock { firstHostTime } }

    private static func bufferPeak(_ buffer: AVAudioPCMBuffer) -> Float {
        let frames = Int(buffer.frameLength)
        guard frames > 0 else { return 0 }
        let channels = Int(buffer.format.channelCount)
        if let floatData = buffer.floatChannelData, channels > 0 {
            var peak: Float = 0
            for ch in 0..<channels {
                let ptr = floatData[ch]
                var i = 0
                while i < frames {
                    let v = abs(ptr[i])
                    if v.isFinite, v > peak { peak = v }
                    i += 2
                }
            }
            return min(peak, 1)
        }
        return 0
    }

    func start() -> Bool {
        lock.lock()
        if active {
            lock.unlock()
            return true
        }
        lock.unlock()

        let input = engine.inputNode
        let inputFormat = input.outputFormat(forBus: 0)
        guard inputFormat.sampleRate > 0, inputFormat.channelCount > 0 else { return false }
        let outChannels = AVAudioChannelCount(min(2, Int(inputFormat.channelCount)))
        guard let outFile = try? RecordlyCaptureEngine.makeMicFile(
            url: outputURL, sampleRate: inputFormat.sampleRate, channels: Int(outChannels)
        ) else {
            return false
        }
        lock.lock()
        guard !active else {
            lock.unlock()
            return true
        }
        self.file = outFile
        self.wroteFrames = false
        self.firstHostTime = nil
        self.framesWritten = 0
        self.fillGap = false
        self.sink = RecordlyMicSink(write: { [unowned self] buffer in try self.append(buffer) }, onProblem: onProblem)
        lock.unlock()

        installTap(on: input, format: inputFormat)
        do {
            try engine.start()
            lock.lock()
            active = true
            lock.unlock()
            // Unplugging or switching the input stops the engine; start it again on the new device.
            configurationObserver = NotificationCenter.default.addObserver(
                forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
                self?.restart()
            }
            return true
        } catch {
            input.removeTap(onBus: 0)
            lock.lock()
            active = false
            file = nil
            converter = nil
            lock.unlock()
            try? FileManager.default.removeItem(at: outputURL)
            return false
        }
    }

    /// Never holds `lock` across the tap install: CoreAudio tap callbacks acquire `lock`.
    private func installTap(on input: AVAudioInputNode, format: AVAudioFormat) {
        lock.lock()
        if let target = file?.processingFormat,
           format.channelCount != target.channelCount || format.sampleRate != target.sampleRate
            || format.commonFormat != target.commonFormat || format.isInterleaved != target.isInterleaved {
            converter = AVAudioConverter(from: format, to: target)
        } else {
            converter = nil
        }
        lock.unlock()
        let peakReporter = onPeak
        OffMainAudioCallbacks.installBufferTap(on: input, bufferSize: 2048, format: format) { [weak self] buffer in
            guard let self else { return }
            if let peakReporter {
                peakReporter(Self.bufferPeak(buffer))
            }
            self.lock.lock()
            defer { self.lock.unlock() }
            guard self.active else { return }
            self.sink?.handle(buffer)
        }
    }

    /// Writes one tap buffer. Called with `lock` held.
    private func append(_ buffer: AVAudioPCMBuffer) throws {
        guard let target = file else { return }
        let output: AVAudioPCMBuffer
        if let conv = converter {
            let ratio = target.processingFormat.sampleRate / max(1, buffer.format.sampleRate)
            let outCapacity = AVAudioFrameCount(max(1, Int((Double(buffer.frameLength) * ratio).rounded(.up)) + 16))
            guard let converted = AVAudioPCMBuffer(pcmFormat: target.processingFormat, frameCapacity: outCapacity) else {
                return
            }
            nonisolated(unsafe) let source = buffer
            nonisolated(unsafe) var consumed = false
            var error: NSError?
            let status = conv.convert(to: converted, error: &error) { _, outStatus in
                if consumed {
                    outStatus.pointee = .noDataNow
                    return nil
                }
                consumed = true
                outStatus.pointee = .haveData
                return source
            }
            if let error { throw error }
            guard status != .error, converted.frameLength > 0 else { return }
            output = converted
        } else {
            output = buffer
        }
        let start = CMClockGetTime(CMClockGetHostTimeClock()).seconds
            - Double(buffer.frameLength) / max(1, buffer.format.sampleRate)
        if fillGap, let firstHostTime {
            try writeSilence(RecordlyMicSync.silentFrames(firstSample: firstHostTime, bufferStart: start,
                                                          framesWritten: framesWritten,
                                                          sampleRate: target.processingFormat.sampleRate), to: target)
            fillGap = false
        }
        try target.write(from: output)
        framesWritten += Int64(output.frameLength)
        if firstHostTime == nil { firstHostTime = start }
        wroteFrames = true
    }

    private func writeSilence(_ frames: Int64, to target: AVAudioFile) throws {
        var left = frames
        let chunk = AVAudioFrameCount(max(1, target.processingFormat.sampleRate))
        while left > 0 {
            let count = AVAudioFrameCount(min(left, Int64(chunk)))
            guard let buffer = AVAudioPCMBuffer(pcmFormat: target.processingFormat, frameCapacity: count) else { return }
            buffer.frameLength = count
            for plane in UnsafeMutableAudioBufferListPointer(buffer.mutableAudioBufferList) {
                if let data = plane.mData { memset(data, 0, Int(plane.mDataByteSize)) }
            }
            try target.write(from: buffer)
            framesWritten += Int64(count)
            left -= Int64(count)
        }
    }

    private func restart() {
        guard lock.withLock({ active }) else { return }
        let input = engine.inputNode
        input.removeTap(onBus: 0)
        engine.stop()
        lock.withLock { fillGap = true }
        let format = input.outputFormat(forBus: 0)
        var started = false
        if format.sampleRate > 0, format.channelCount > 0 {
            installTap(on: input, format: format)
            started = (try? engine.start()) != nil
        }
        if !started {
            lock.withLock { sink }?.report("The microphone stopped when the input changed, so your voice is no longer recorded.")
        }
    }

    func stopAndFinalize() -> URL? {
        if let configurationObserver { NotificationCenter.default.removeObserver(configurationObserver) }
        configurationObserver = nil
        lock.lock()
        let wasActive = active
        active = false
        lock.unlock()

        // Never hold `lock` across `removeTap`/`stop`: CoreAudio synchronously waits for in-flight
        // tap callbacks that acquire `lock`, which would otherwise AB-BA deadlock the caller.
        if wasActive {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
        }

        lock.lock()
        let hasAudio = wroteFrames
        file = nil
        converter = nil
        sink = nil
        lock.unlock()

        guard hasAudio, FileManager.default.fileExists(atPath: outputURL.path) else {
            try? FileManager.default.removeItem(at: outputURL)
            return nil
        }
        return outputURL
    }

    func cancelAndDelete() {
        _ = stopAndFinalize()
        try? FileManager.default.removeItem(at: outputURL)
    }
}

extension RecordlyCaptureEngine: RecordlyRecordingPort {
    @MainActor
    func begin(
        request: RecordlyStartRequest,
        attempt: RecordlyRecordingAttempt,
        onUnexpectedStop: @escaping @Sendable (RecordlyRecordingAttempt, String) -> Void
    ) async throws -> RecordlySourceSelection.ResolvedSource {
        do {
            let (_, resolved) = try await startAttempt(
                intent: request.intent,
                systemAudio: request.systemAudio,
                microphone: request.microphone,
                regionCrop: request.regionCrop,
                excludeZeusWindows: request.excludeZeusWindows,
                directory: request.directory,
                attempt: attempt,
                onUnexpectedStop: onUnexpectedStop
            )
            return resolved
        } catch is CancellationError {
            throw RecordlyPortFailure.cancelled
        } catch let error as RecordlyCaptureError {
            throw Self.portFailure(error)
        } catch {
            throw RecordlyPortFailure.engine(error.localizedDescription)
        }
    }

    @MainActor
    func cancel(attempt: RecordlyRecordingAttempt) async {
        await cancelAttempt(attempt)
    }

    @MainActor
    func end(attempt: RecordlyRecordingAttempt) async throws -> RecordlyRecordingOutput {
        do {
            let (url, samples, micURL, micLead) = try await endAttempt(attempt)
            return RecordlyRecordingOutput(url: url, cursorSamples: samples, micAudioURL: micURL, micLeadSeconds: micLead)
        } catch let error as RecordlyCaptureError {
            throw Self.portFailure(error)
        }
    }
}
