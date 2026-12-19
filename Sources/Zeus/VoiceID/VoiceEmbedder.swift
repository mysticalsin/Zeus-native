import AVFoundation
import Foundation
import os
import ZeusCore

/// Turns a clip of 16 kHz mono speech into a speaker embedding. A protocol so the gate and the enrolment are tested
/// with a fake: tests never load or download a model.
protocol VoiceEmbedder: Sendable {
    /// A 256 value vector, or nil when the clip is too short for the model. Throws when the model fails.
    func embedding(samples: [Float]) throws -> [Float]?
}

/// WeSpeaker ResNet34 (VoxCeleb) through FluidAudio's Core ML `DiarizerModels`, loaded by Scribe's `SpeakerModelStore`
/// and run through `DiarizerManager.extractSpeakerEmbedding(from:)`. The model is the one Settings › Speaker
/// recognition offers; Voice ID adds no second copy. `DiarizerManager` is not thread safe, so one lock serialises
/// the wake path, the approval path and the enrolment.
final class FluidVoiceIDEmbedder: VoiceEmbedder, @unchecked Sendable {
    private let lock = NSLock()
    private let inner: FluidVoiceEmbedder

    init(_ inner: FluidVoiceEmbedder) { self.inner = inner }

    func embedding(samples: [Float]) throws -> [Float]? {
        lock.withLock { inner.embedding(samples: samples)?.vector }
    }
}

enum VoiceEmbedderLoader {
    /// An embedder over the model already on disk, or nil. It never downloads: only a click does (enrolment, or the
    /// Download button under Settings › Speaker recognition, which fetches the same model).
    static func loadIfDownloaded() async -> (any VoiceEmbedder)? {
        guard SpeakerModelStore.isDownloaded, let inner = await SpeakerModelStore.loadEmbedder() else { return nil }
        return FluidVoiceIDEmbedder(inner)
    }

    /// Fetches the model. Reached only from the enrolment the user started.
    static func downloadModel() async throws {
        try await SpeakerModelStore.download { _ in }
    }
}

/// Whether the wake listener's tap may keep audio: a voice is enrolled and the switch is on. The switch is read live
/// from the stored setting, so turning Voice ID off by any path (a toggle, a reset, an import) stops buffering at the
/// next buffer, with no call back into the gate. Thread safe: the audio thread reads it.
final class VoiceIDCollecting: Sendable {
    /// The app's own: reads the stored switch from the defaults, which is safe off the main thread.
    static let shared = VoiceIDCollecting(switchIsOn: {
        UserDefaults.standard.string(forKey: "opt." + VoiceIDSetting.id) == "true"
    })

    private let enrolled = OSAllocatedUnfairLock(initialState: false)
    private let switchIsOn: @Sendable () -> Bool

    init(switchIsOn: @escaping @Sendable () -> Bool) { self.switchIsOn = switchIsOn }

    func setEnrolled(_ on: Bool) { enrolled.withLock { $0 = on } }
    var isCollecting: Bool { enrolled.withLock { $0 } && switchIsOn() }
}

/// The wake listener's last few seconds of audio as 16 kHz mono samples, kept in memory only and only while Voice ID
/// is on and a voice is enrolled. It rides on the microphone the wake word already has open: it opens nothing, and
/// when Voice ID is off `append` returns before it copies a sample.
final class VoiceIDAudioTap: @unchecked Sendable {
    /// Wake phrase plus a short request fits well inside this.
    static let maxSamples = 6 * 16_000

    private let collecting: VoiceIDCollecting
    private let lock = NSLock()
    private var samples: [Float] = []
    /// Samples appended since the last reset, counting the ones that rolled off the front.
    private var appended = 0
    /// Where the recognition window began, in `appended` terms. Nil until a window opens.
    private var windowMark: Int?
    private var resampler: AudioSamples.Resampler?
    private var resamplerFormat: AVAudioFormat?

    init(collecting: VoiceIDCollecting = .shared) { self.collecting = collecting }

    /// One microphone buffer, converted to 16 kHz mono.
    func append(_ buffer: AVAudioPCMBuffer) {
        guard collecting.isCollecting else { return }
        let converter = lock.withLock { () -> AudioSamples.Resampler in
            if let resampler, let resamplerFormat, resamplerFormat == buffer.format { return resampler }
            let fresh = AudioSamples.Resampler(from: buffer.format)
            resampler = fresh
            resamplerFormat = buffer.format
            return fresh
        }
        append(samples: converter.convert(buffer))
    }

    func append(samples chunk: [Float]) {
        guard collecting.isCollecting, !chunk.isEmpty else { return }
        lock.withLock {
            samples += chunk
            appended += chunk.count
            if samples.count > Self.maxSamples { samples.removeFirst(samples.count - Self.maxSamples) }
        }
    }

    /// The recognition window just opened, `prerollSeconds` of audio after it started. The wake phrase is in what
    /// follows; what came before is the room.
    func markWindowStart(prerollSeconds: Double) {
        guard collecting.isCollecting else { return }
        lock.withLock { windowMark = max(0, appended - Int(prerollSeconds * 16_000)) }
    }

    /// The wake phrase's audio (the recognition window, trimmed to its voiced stretch plus a pad), or nil when Voice ID
    /// is not collecting or nothing was heard.
    func snapshot() -> [Float]? {
        guard collecting.isCollecting else { return nil }
        let (audio, start) = lock.withLock { () -> ([Float], Int?) in
            (samples, windowMark.map { $0 - (appended - samples.count) })
        }
        let trimmed = VoiceIDTrim.window(samples: audio, windowStart: start)
        return trimmed.isEmpty ? nil : trimmed
    }

    func reset() {
        lock.withLock { samples = []; appended = 0; windowMark = nil }
    }
}
