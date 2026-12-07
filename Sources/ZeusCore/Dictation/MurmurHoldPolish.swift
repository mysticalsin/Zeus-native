import Foundation

/// One shaped Command-hold cue, still in the two ears the Classic file was recorded in.
///
/// `StartClassic.m4a` is stereo. The bright onset and the later note are not the same
/// on both sides, and a mono sum either cancels the opposed onset or buries the note
/// under the low body. Superwhisper plays that image. A hold keeps it.
public struct MurmurHoldFrames: Equatable, Sendable {
    public var left: [Float]
    public var right: [Float]
    public var sampleRate: Int

    public init(left: [Float], right: [Float], sampleRate: Int) {
        self.left = left
        self.right = right
        self.sampleRate = sampleRate
    }

    public var frameCount: Int { min(left.count, right.count) }

    /// The ears are not a copy of one summed buffer.
    public var earsDiffer: Bool {
        guard left.count == right.count, !left.isEmpty else { return false }
        for index in left.indices where left[index] != right[index] { return true }
        return false
    }

    public var peak: Float {
        var loudest: Float = 0
        for index in 0..<frameCount {
            loudest = max(loudest, abs(left[index]), abs(right[index]))
        }
        return loudest
    }

    /// 16-bit stereo WAV. Channel count lives at byte 22.
    public func wav() -> Data {
        let frames = frameCount
        let rate = sampleRate > 0 ? sampleRate : 44_100
        var pcm = Data(capacity: frames * 4)
        func append(_ sample: Float) {
            let clamped = max(-1, min(1, sample.isFinite ? sample : 0))
            let value = Int16((clamped * Float(Int16.max)).rounded())
            withUnsafeBytes(of: value.littleEndian) { pcm.append(contentsOf: $0) }
        }
        for index in 0..<frames {
            append(left[index])
            append(right[index])
        }
        var data = Data()
        func put<T: FixedWidthInteger>(_ value: T) {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
        data.append(contentsOf: Array("RIFF".utf8))
        put(UInt32(36 + pcm.count))
        data.append(contentsOf: Array("WAVEfmt ".utf8))
        put(UInt32(16))
        put(UInt16(1))
        put(UInt16(2))
        put(UInt32(rate))
        put(UInt32(rate * 4))
        put(UInt16(4))
        put(UInt16(16))
        data.append(contentsOf: Array("data".utf8))
        put(UInt32(pcm.count))
        data.append(pcm)
        return data
    }
}

/// The listen-start shape for a Command hold.
///
/// The checkout Classic files are a short stereo gesture inside about 1.16 seconds of
/// pad. Crystal, the default page cue, peaks near 0.16. A hold trims the pad from
/// either ear, drops a per-ear DC bias, fades the cut, and sets the louder ear to
/// that Crystal peak unless the lift would exceed `maxGain`. The quieter ear keeps
/// its share of that same gain, so the image stays. Anything past `maxSeconds` is tail.
public enum MurmurHoldPolish {
    /// Crystal's peak on `dictation_crystal_start.wav`, before the Settings volume slider.
    public static let targetPeak: Float = 0.16
    /// A near-silent file is not lifted into a noise blast.
    public static let maxGain: Float = 6
    /// Samples quieter than this, on both ears, are the pad around the gesture.
    public static let audibleFloor: Float = 0.008
    public static let leadPadSeconds = 0.004
    public static let releasePadSeconds = 0.020
    /// Short enough that the bright onset (the first tens of milliseconds) still arrives.
    public static let fadeInSeconds = 0.002
    public static let fadeOutSeconds = 0.012
    /// The audible Classic gesture is under a quarter second. A longer result would cover speech.
    public static let maxSeconds = 0.28

    /// Shapes the first two ears. One ear is centered. An empty buffer stays empty.
    public static func shape(channels: [[Float]], sampleRate: Int) -> MurmurHoldFrames {
        let pair = ears(channels)
        return shape(left: pair.left, right: pair.right, sampleRate: sampleRate)
    }

    public static func shape(left: [Float], right: [Float], sampleRate: Int) -> MurmurHoldFrames {
        let empty = MurmurHoldFrames(left: [], right: [], sampleRate: sampleRate)
        guard sampleRate > 0 else { return empty }
        let leftFinite = finite(left)
        let rightFinite = finite(right)
        let count = min(leftFinite.count, rightFinite.count)
        guard count > 0 else { return empty }
        guard let first = (0..<count).first(where: { audible(leftFinite[$0], rightFinite[$0]) }),
              let last = (0..<count).last(where: { audible(leftFinite[$0], rightFinite[$0]) }) else { return empty }
        let start = max(0, first - frames(leadPadSeconds, rate: sampleRate))
        let end = min(count - 1, last + frames(releasePadSeconds, rate: sampleRate))
        var leftClip = Array(leftFinite[start...end])
        var rightClip = Array(rightFinite[start...end])
        let cap = frames(maxSeconds, rate: sampleRate)
        if leftClip.count > cap {
            leftClip.removeSubrange(cap...)
            rightClip.removeSubrange(cap...)
        }
        removeMean(&leftClip)
        removeMean(&rightClip)
        let peak = zip(leftClip, rightClip).map { max(abs($0), abs($1)) }.max() ?? 0
        // A constant bias collapses to dust. It is not a cue.
        guard peak >= audibleFloor else { return empty }
        let gain = min(maxGain, targetPeak / peak)
        let fadeIn = min(leftClip.count / 2, frames(fadeInSeconds, rate: sampleRate))
        let fadeOut = min(leftClip.count / 2, frames(fadeOutSeconds, rate: sampleRate))
        for index in leftClip.indices {
            let envelope = fade(index, count: leftClip.count, fadeIn: fadeIn, fadeOut: fadeOut)
            leftClip[index] *= gain * envelope
            rightClip[index] *= gain * envelope
        }
        return MurmurHoldFrames(left: leftClip, right: rightClip, sampleRate: sampleRate)
    }

    /// Trims the silent pad, fades the cut, and sets the loudest point to `targetPeak`
    /// unless that would exceed `maxGain` (mono compatibility overload).
    public static func shape(_ samples: [Float], sampleRate: Int) -> [Float] {
        guard sampleRate > 0 else { return [] }
        let clean = finite(samples)
        guard let first = clean.firstIndex(where: { abs($0) >= audibleFloor }),
              let last = clean.lastIndex(where: { abs($0) >= audibleFloor }) else { return [] }
        let start = max(0, first - frames(leadPadSeconds, rate: sampleRate))
        let end = min(clean.count - 1, last + frames(releasePadSeconds, rate: sampleRate))
        var clip = Array(clean[start...end])
        let peak = clip.map { abs($0) }.max() ?? 0
        guard peak > 0 else { return [] }
        let gain = min(maxGain, targetPeak / peak)
        let fadeIn = min(clip.count / 2, frames(fadeInSeconds, rate: sampleRate))
        let fadeOut = min(clip.count / 2, frames(fadeOutSeconds, rate: sampleRate))
        for index in clip.indices {
            let envelope = fade(index, count: clip.count, fadeIn: fadeIn, fadeOut: fadeOut)
            clip[index] *= gain * envelope
        }
        return clip
    }

    private static func ears(_ channels: [[Float]]) -> (left: [Float], right: [Float]) {
        switch channels.count {
        case 0: return ([], [])
        case 1: return (channels[0], channels[0])
        default: return (channels[0], channels[1])
        }
    }

    private static func finite(_ samples: [Float]) -> [Float] {
        samples.map { $0.isFinite ? $0 : 0 }
    }

    private static func audible(_ left: Float, _ right: Float) -> Bool {
        abs(left) >= audibleFloor || abs(right) >= audibleFloor
    }

    private static func removeMean(_ samples: inout [Float]) {
        guard !samples.isEmpty else { return }
        let mean = samples.reduce(Float(0), +) / Float(samples.count)
        for index in samples.indices { samples[index] -= mean }
    }

    private static func fade(_ index: Int, count: Int, fadeIn: Int, fadeOut: Int) -> Float {
        var envelope: Float = 1
        if fadeIn > 0, index < fadeIn { envelope = Float(index) / Float(fadeIn) }
        let fromEnd = count - 1 - index
        if fadeOut > 0, fromEnd < fadeOut { envelope = min(envelope, Float(fromEnd) / Float(fadeOut)) }
        return envelope
    }

    private static func frames(_ seconds: Double, rate: Int) -> Int {
        Int((seconds * Double(rate)).rounded())
    }
}

/// Channel count of an ISO BMFF audio sample entry. Used to lock the checkout
/// Classic files as stereo without decoding AAC.
public enum MurmurHoldMedia {
    public static func channelCount(_ data: Data) -> Int? {
        guard let stsd = atomPayload(data, path: ["moov", "trak", "mdia", "minf", "stbl", "stsd"]) else { return nil }
        guard stsd.count >= 8 + 26 else { return nil }
        guard u32(stsd, 4) >= 1 else { return nil }
        let entry = 8
        let version = u16(stsd, entry + 16)
        guard version == 0 || version == 1 else { return nil }
        return Int(u16(stsd, entry + 24))
    }

    private static func atomPayload(_ data: Data, path: [String]) -> Data? {
        var start = 0
        var end = data.count
        for name in path {
            guard let found = child(data, start: start, end: end, name: name) else { return nil }
            start = found.payload
            end = found.end
        }
        guard start <= end, end <= data.count else { return nil }
        return data.subdata(in: start..<end)
    }

    private static func child(_ data: Data, start: Int, end: Int, name: String) -> (payload: Int, end: Int)? {
        let wanted = Array(name.utf8)
        guard wanted.count == 4 else { return nil }
        var index = start
        while index + 8 <= end {
            let size32 = Int(u32(data, index))
            let type = [data[index + 4], data[index + 5], data[index + 6], data[index + 7]]
            var header = 8
            var size = size32
            if size32 == 1 {
                guard index + 16 <= end else { return nil }
                size = int64(data, index + 8)
                header = 16
            } else if size32 == 0 {
                size = end - index
            }
            guard size >= header, index + size <= end else { return nil }
            if type == wanted { return (index + header, index + size) }
            index += size
        }
        return nil
    }

    private static func u32(_ data: Data, _ offset: Int) -> UInt32 {
        guard offset + 4 <= data.count else { return 0 }
        return UInt32(data[offset]) << 24 | UInt32(data[offset + 1]) << 16
            | UInt32(data[offset + 2]) << 8 | UInt32(data[offset + 3])
    }

    private static func u16(_ data: Data, _ offset: Int) -> UInt16 {
        guard offset + 2 <= data.count else { return 0 }
        return UInt16(data[offset]) << 8 | UInt16(data[offset + 1])
    }

    private static func int64(_ data: Data, _ offset: Int) -> Int {
        guard offset + 8 <= data.count else { return 0 }
        var value: UInt64 = 0
        for byte in data[offset..<(offset + 8)] { value = (value << 8) | UInt64(byte) }
        return Int(value)
    }
}
