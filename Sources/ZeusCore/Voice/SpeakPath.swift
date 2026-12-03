import Foundation

/// Echo plugs a processor in here. The default leaves every sample as it arrived.
public protocol SpeechOutputProcessing: Sendable {
    func process(_ samples: [Float], sampleRate: Double) -> [Float]
}

public struct IdentitySpeechOutput: SpeechOutputProcessing {
    public init() {}
    public func process(_ samples: [Float], sampleRate: Double) -> [Float] {
        _ = sampleRate
        return samples
    }
}

/// Valid single-segment voice ids the speak path may send to a provider (including saved custom
/// ElevenLabs voice ids, stock ElevenLabs/Google Cloud voice names, and `zeus.synthetic`).
public enum VoiceSpeakAllowlist {
    public static let syntheticID = "zeus.synthetic"
    public static let maxLength = 128

    public static func accepts(_ voiceID: String) -> Bool {
        guard !voiceID.isEmpty, voiceID.count <= maxLength else { return false }
        guard !voiceID.contains(".."), !voiceID.hasPrefix("."), !voiceID.hasSuffix(".") else { return false }
        return voiceID.unicodeScalars.allSatisfy { scalar in
            let v = scalar.value
            return (v >= 0x30 && v <= 0x39) // 0-9
                || (v >= 0x41 && v <= 0x5A) // A-Z
                || (v >= 0x61 && v <= 0x7A) // a-z
                || v == 0x2D // -
                || v == 0x5F // _
                || v == 0x2E // .
        }
    }
}

/// The live first-audio abort. A silent provider is aborted when this budget elapses, and not before.
/// It does not change the 8 s provider HTTP timeout, or the 20 s and 45 s ceilings.
public enum ProviderSpeakAbort {
    public static let milliseconds = 1_400

    public static func shouldAbort(elapsedMs: Int, heardAudio: Bool, budgetMs: Int = milliseconds) -> Bool {
        !heardAudio && elapsedMs >= budgetMs
    }
}

public struct SpeechPCMFrame: Equatable, Sendable {
    public static let sampleRate = 24_000
    public static let sampleCount = 3_200
    public static var byteCount: Int { sampleCount * 2 }
    public var samples: [Float]
    public var sampleRate: Int { Self.sampleRate }
}

/// Splits little-endian 16-bit mono PCM into 24 kHz frames of 3,200 samples.
public struct PCM24kAssembler: Equatable, Sendable {
    private var pending = Data()

    public init() {}

    public mutating func append(_ pcm16: Data) -> [SpeechPCMFrame] {
        pending.append(pcm16)
        var frames: [SpeechPCMFrame] = []
        while pending.count >= SpeechPCMFrame.byteCount {
            let chunk = pending.prefix(SpeechPCMFrame.byteCount)
            pending.removeFirst(SpeechPCMFrame.byteCount)
            var samples = [Float]()
            samples.reserveCapacity(SpeechPCMFrame.sampleCount)
            chunk.withUnsafeBytes { raw in
                for index in 0..<SpeechPCMFrame.sampleCount {
                    let sample = Int16(littleEndian: raw.loadUnaligned(fromByteOffset: index * 2, as: Int16.self))
                    samples.append(Float(sample) / 32_768)
                }
            }
            frames.append(SpeechPCMFrame(samples: samples))
        }
        return frames
    }
}

/// Local voice, then the Mac voice. The reference-clip engine is never in this list.
public enum SyntheticFallbackOrder {
    public static let engines = ["kokoro", "system"]
}

/// Shared by the speak watchdog and the audio stream task.
final class AbortFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var _value = false
    private var _fired = false
    var value: Bool {
        get { lock.withLock { _value } }
        set { lock.withLock { _value = newValue } }
    }
    var fired: Bool {
        get { lock.withLock { _fired } }
        set { lock.withLock { _fired = newValue } }
    }
    /// Marks the timeout fired only if audio has not arrived yet. Returns true when it fired.
    func tryFire() -> Bool {
        lock.withLock {
            guard !_value else { return false }
            _fired = true
            return true
        }
    }
}
