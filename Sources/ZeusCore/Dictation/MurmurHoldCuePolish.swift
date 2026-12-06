import Foundation

/// When a Murmur Command hold may play the Superwhisper classic files.
///
/// Key-down only preloads. The start file plays at the microphone boundary, and the stop
/// file plays once after that start has begun. Press to start and stop stays on the page cue.
public struct MurmurHoldCueRequest: Equatable, Sendable {
    public var behavior: DictationBehavior
    public var dictationSounds: Bool
    public var soundFeedback: Bool
    public var meeting: Bool
    public var muted: Bool
    public var styleIsNone: Bool
    /// Accepted and ignored. A cue is not motion.
    public var reduceMotion: Bool

    public init(behavior: DictationBehavior, dictationSounds: Bool, soundFeedback: Bool, meeting: Bool,
                muted: Bool, styleIsNone: Bool, reduceMotion: Bool) {
        self.behavior = behavior
        self.dictationSounds = dictationSounds
        self.soundFeedback = soundFeedback
        self.meeting = meeting
        self.muted = muted
        self.styleIsNone = styleIsNone
        self.reduceMotion = reduceMotion
    }
}

public enum MurmurHoldCueMoment: Equatable, Sendable {
    /// Cache the files. Do not play them.
    case preload
    case start
    case stop
    case silent
}

/// Shapes `StartClassic` and `StopClassic` so a hold sounds like the Crystal chime.
///
/// The checkout files are a quiet gesture inside about 1.16 seconds of silence. This trims
/// that pad, removes a constant bias, fades the cut, and sets the loudest point to the Crystal
/// peak unless the lift would exceed `maxGain`. The result is no longer than the Crystal chime.
public enum MurmurHoldCuePolish {
    /// Sample peak of the bundled Crystal chimes, before the Settings volume slider.
    public static let crystalPeak: Float = 0.16
    /// Length of the bundled Crystal chimes.
    public static let crystalSeconds: Double = 0.26
    /// A nearly silent file is not amplified without a limit.
    public static let maxGain: Float = 6

    public static func keyDown(_ request: MurmurHoldCueRequest) -> MurmurHoldCueMoment {
        request.behavior == .holdToSpeak ? .preload : .silent
    }

    /// `willOpen` is false when the turn returns before the microphone is asked to start.
    public static func atMicrophone(_ request: MurmurHoldCueRequest, willOpen: Bool) -> MurmurHoldCueMoment {
        guard willOpen, audible(request) else { return .silent }
        return .start
    }

    /// Release, cancel, or a start that threw after the start file had already begun.
    public static func afterListening(_ request: MurmurHoldCueRequest, startBegan: Bool) -> MurmurHoldCueMoment {
        guard startBegan, audible(request) else { return .silent }
        return .stop
    }

    /// Reduce Motion does not silence the cue. The other gates do.
    public static func audible(_ request: MurmurHoldCueRequest) -> Bool {
        _ = request.reduceMotion
        guard request.behavior == .holdToSpeak else { return false }
        guard request.dictationSounds, request.soundFeedback else { return false }
        guard !request.meeting, !request.muted, !request.styleIsNone else { return false }
        return true
    }

    /// Settings volume, 0...100, as the gain `AVAudioPlayer` applies to a shaped buffer.
    public static func playbackGain(percent: Int) -> Float {
        Float(min(100, max(0, percent))) / 100
    }

    /// Average planar channels. A centred stereo file keeps its peak. One channel is copied.
    public static func downmix(planar: [[Float]]) -> [Float] {
        guard let first = planar.first, !first.isEmpty else { return [] }
        if planar.count == 1 { return first }
        let frames = planar.map(\.count).min() ?? 0
        guard frames > 0 else { return [] }
        var mono = [Float](repeating: 0, count: frames)
        let scale = 1 / Float(planar.count)
        for channel in planar {
            for frame in 0..<frames {
                mono[frame] += channel[frame] * scale
            }
        }
        return mono
    }

    /// Mono samples in -1...1. Empty when the input has no gesture.
    public static func shape(_ samples: [Float], sampleRate: Double) -> [Float] {
        guard sampleRate >= 8_000, sampleRate <= 192_000, !samples.isEmpty else { return [] }
        let limit = Int(5 * sampleRate)
        let window = samples.count > limit ? Array(samples.prefix(limit)) : samples
        let mean = Float(window.reduce(0.0) { $0 + Double($1) } / Double(window.count))
        let centered = window.map { $0 - mean }
        let incoming = centered.map { abs($0) }.max() ?? 0
        guard incoming > 0.000_01 else { return [] }
        let floor = max(incoming * 0.08, 0.004)
        guard let first = centered.firstIndex(where: { abs($0) >= floor }),
              let last = centered.lastIndex(where: { abs($0) >= floor }),
              last >= first else { return [] }
        var body = Array(centered[first...last])
        let maxCount = max(1, Int((crystalSeconds * sampleRate).rounded()))
        if body.count > maxCount { body.removeSubrange(maxCount...) }
        fade(&body, sampleRate: sampleRate)
        let loudest = body.map { abs($0) }.max() ?? 0
        guard loudest > 0 else { return [] }
        let gain = min(crystalPeak / loudest, maxGain)
        return body.map { $0 * gain }
    }

    /// A release while the start cue is still playing. The join fades across 12 ms instead of cutting.
    public static func handoff(start: [Float], played: Int, stop: [Float], sampleRate: Double) -> [Float] {
        let origin = min(max(played, 0), start.count)
        let remain = start.count - origin
        if remain == 0 { return stop }
        let fadeLength = max(1, Int((0.012 * max(sampleRate, 1)).rounded()))
        if stop.isEmpty {
            let count = min(remain, fadeLength)
            return (0..<count).map { index in
                let gain = count == 1 ? 0 : 1 - Float(index) / Float(count - 1)
                return start[origin + index] * gain
            }
        }
        let count = min(remain, fadeLength, stop.count)
        guard count > 0 else { return stop }
        var mixed = [Float]()
        mixed.reserveCapacity(stop.count)
        for index in 0..<count {
            let progress = Float(index) / Float(count)
            mixed.append(start[origin + index] * (1 - progress) + stop[index] * progress)
        }
        if count < stop.count { mixed.append(contentsOf: stop[count...]) }
        return mixed
    }

    /// 16-bit mono WAV of a shaped buffer. Nil when there is nothing to play.
    public static func wav(_ samples: [Float], sampleRate: Double) -> Data? {
        guard sampleRate >= 8_000, sampleRate <= 192_000, !samples.isEmpty else { return nil }
        let rate = UInt32(sampleRate.rounded())
        var pcm = Data(capacity: samples.count * 2)
        for sample in samples {
            let value = Int16((max(-1, min(1, sample)) * Float(Int16.max)).rounded())
            withUnsafeBytes(of: value.littleEndian) { pcm.append(contentsOf: $0) }
        }
        var data = Data()
        func put<T: FixedWidthInteger>(_ value: T) {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
        data.append(contentsOf: Array("RIFF".utf8))
        put(UInt32(36 + pcm.count))
        data.append(contentsOf: Array("WAVEfmt ".utf8))
        put(UInt32(16)); put(UInt16(1)); put(UInt16(1))
        put(rate); put(rate * 2); put(UInt16(2)); put(UInt16(16))
        data.append(contentsOf: Array("data".utf8))
        put(UInt32(pcm.count))
        data.append(pcm)
        return data
    }

    private static func fade(_ body: inout [Float], sampleRate: Double) {
        guard body.count > 1 else { return }
        var attack = Int((0.008 * sampleRate).rounded())
        var release = Int((0.012 * sampleRate).rounded())
        if attack + release >= body.count {
            let budget = body.count - 1
            attack = budget / 3
            release = budget - attack
        }
        if attack > 0 {
            for index in 0..<attack {
                body[index] *= Float(index) / Float(attack)
            }
        }
        if release > 0 {
            for index in 0..<release {
                body[body.count - 1 - index] *= Float(index) / Float(release)
            }
        }
    }
}
