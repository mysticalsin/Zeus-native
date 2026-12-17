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
    /// An embedder over the model already on disk, or nil. It never downloads: only enrolment does, from a click.
    static func loadIfDownloaded() async -> (any VoiceEmbedder)? {
        guard SpeakerModelStore.isDownloaded, let inner = await SpeakerModelStore.loadEmbedder() else { return nil }
        return FluidVoiceIDEmbedder(inner)
    }

    /// Fetches the model. Reached only from the enrolment the user started.
    static func downloadModel() async throws {
        try await SpeakerModelStore.download { _ in }
    }
}

/// The wake listener's last few seconds of audio as 16 kHz mono samples, kept in memory only and only while Voice ID
/// is on and a voice is enrolled. It rides on the microphone the wake word already has open: it opens nothing, and
/// when Voice ID is off `append` returns before it copies a sample.
final class VoiceIDAudioTap: @unchecked Sendable {
    /// Wake phrase plus a short request fits well inside this.
    static let maxSamples = 6 * 16_000

    private static let collecting = OSAllocatedUnfairLock(initialState: false)
    static var isCollecting: Bool { collecting.withLock { $0 } }
    static func setCollecting(_ on: Bool) { collecting.withLock { $0 = on } }

    private let lock = NSLock()
    private var samples: [Float] = []
    private var resampler: AudioSamples.Resampler?
    private var resamplerFormat: AVAudioFormat?

    /// One microphone buffer, converted to 16 kHz mono.
    func append(_ buffer: AVAudioPCMBuffer) {
        guard Self.isCollecting else { return }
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
        guard Self.isCollecting, !chunk.isEmpty else { return }
        lock.withLock {
            samples += chunk
            if samples.count > Self.maxSamples { samples.removeFirst(samples.count - Self.maxSamples) }
        }
    }

    /// The audio so far, or nil when Voice ID is not collecting or nothing was heard.
    func snapshot() -> [Float]? {
        guard Self.isCollecting else { return nil }
        return lock.withLock { samples.isEmpty ? nil : samples }
    }

    func reset() {
        lock.withLock { samples = [] }
    }
}
