import AVFoundation
import Foundation
import ZeusObjCGuard

/// Records one enrolment clip. Used only while the owner has started an enrolment: nothing else in Voice ID opens a
/// microphone. A protocol so tests use a fake and never touch the microphone.
protocol VoiceClipRecorder: AnyObject {
    func start() throws
    /// Stops and returns the clip as 16 kHz mono samples. The audio is not kept anywhere else.
    func stop() -> [Float]
}

enum VoiceClipRecorderError: Error {
    case notAllowed
    case inputUnavailable
}

/// The real recorder: its own short-lived `AVAudioEngine`, 10 seconds at most, no file, no recognition.
final class MicClipRecorder: VoiceClipRecorder, @unchecked Sendable {
    private static let maxSamples = 10 * 16_000
    private let lock = NSLock()
    private var engine: AVAudioEngine?
    private var samples: [Float] = []

    func start() throws {
        // Asking is the Enroll button's job (VoicePermissions.ensureMicrophoneOnly); this only checks.
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else { throw VoiceClipRecorderError.notAllowed }
        _ = stop()
        let engine = AVAudioEngine()
        var invalid = false
        let raised = ZeusCatchObjCException {
            let input = engine.inputNode
            let format = input.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0 else { invalid = true; return }
            input.removeTap(onBus: 0)
            let resampler = AudioSamples.Resampler(from: format)
            input.installTap(onBus: 0, bufferSize: 4096, format: format) { [weak self] buffer, _ in
                self?.append(resampler.convert(buffer))
            }
            engine.prepare()
        }
        if invalid || raised != nil {
            _ = ZeusCatchObjCException { engine.inputNode.removeTap(onBus: 0) }
            throw VoiceClipRecorderError.inputUnavailable
        }
        var failure: Error?
        let startRaised = ZeusCatchObjCException {
            do { try engine.start() } catch { failure = error }
        }
        if failure != nil || startRaised != nil {
            _ = ZeusCatchObjCException { engine.inputNode.removeTap(onBus: 0) }
            throw failure ?? VoiceClipRecorderError.inputUnavailable
        }
        lock.withLock { self.engine = engine; samples = [] }
    }

    private func append(_ chunk: [Float]) {
        lock.withLock {
            guard samples.count < Self.maxSamples else { return }
            samples += chunk.prefix(Self.maxSamples - samples.count)
        }
    }

    func stop() -> [Float] {
        let (engine, clip) = lock.withLock { () -> (AVAudioEngine?, [Float]) in
            defer { self.engine = nil; samples = [] }
            return (self.engine, samples)
        }
        if let engine {
            _ = ZeusCatchObjCException {
                if engine.isRunning { engine.stop() }
                engine.inputNode.removeTap(onBus: 0)
            }
        }
        return clip
    }
}
