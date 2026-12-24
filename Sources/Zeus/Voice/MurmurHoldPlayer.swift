import AVFoundation
import Foundation
import ZeusCore

/// Plays the shaped Murmur hold cue. The Classic file is decoded, trimmed, and leveled
/// by `MurmurHoldPolish`, then played at the Settings volume. The raw file stays on disk
/// for talk (Control+Option), which uses `InstalledTalkCuePlayer`.
@MainActor
final class MurmurHoldPlayer {
    static let shared = MurmurHoldPlayer()

    private var cached: [TalkCueKind: AVAudioPlayer] = [:]
    private var cachedPath: [TalkCueKind: String] = [:]
    private var logged: Set<TalkCueKind> = []

    func preload() {
        _ = load(.start)
        _ = load(.end)
    }

    /// Starts the cue from the beginning and stops the other one, so a release cuts the start tail.
    @discardableResult
    func play(_ kind: TalkCueKind, volumePercent: Int) -> Bool {
        let other: TalkCueKind = kind == .start ? .end : .start
        cached[other]?.stop()
        guard let player = load(kind) else { return false }
        player.volume = ZeusSound.audible(Float(DictationCueSynth.clampedVolume(volumePercent)) / 100)
        player.stop()
        player.currentTime = 0
        return player.play()
    }

    private func load(_ kind: TalkCueKind) -> AVAudioPlayer? {
        guard let path = Self.readablePath(kind) else {
            logMissing(kind, paths: Self.paths(kind))
            return nil
        }
        if let existing = cached[kind], cachedPath[kind] == path { return existing }
        let url = URL(fileURLWithPath: path)
        let shaped = Self.shapedPlayer(url)
        let player = shaped ?? (try? AVAudioPlayer(contentsOf: url))
        guard let player else {
            logMissing(kind, paths: [path])
            return nil
        }
        if shaped == nil {
            NSLog("[ZEUS] murmur hold cue %@ played raw; shaping the file failed", kind.rawValue)
        }
        player.prepareToPlay()
        cached[kind] = player
        cachedPath[kind] = path
        return player
    }

    private func logMissing(_ kind: TalkCueKind, paths: [String]) {
        guard !logged.contains(kind) else { return }
        logged.insert(kind)
        NSLog("[ZEUS] murmur hold cue %@ unreadable (tried %@)", kind.rawValue, paths.joined(separator: ", "))
    }

    private static func readablePath(_ kind: TalkCueKind) -> String? {
        paths(kind).first { FileManager.default.isReadableFile(atPath: $0) }
    }

    private static func paths(_ kind: TalkCueKind) -> [String] {
        var paths = TalkCueFiles.candidates(kind)
        let file = TalkCueFiles.fileName(kind)
        if let url = ZeusResources.bundle?.resourceURL?.appendingPathComponent("Sounds/\(file)") {
            paths.insert(url.path, at: 0)
        }
        var seen = Set<String>()
        return paths.filter { seen.insert($0).inserted }
    }

    /// Shaped stereo WAV of the file, or nil when the file cannot be read as samples.
    private static func shapedPlayer(_ url: URL) -> AVAudioPlayer? {
        guard let pcm = MurmurHoldPCM.read(url) else { return nil }
        let shaped = MurmurHoldPolish.shape(channels: pcm.channels, sampleRate: pcm.rate)
        guard shaped.frameCount > 0 else { return nil }
        return try? AVAudioPlayer(data: shaped.wav())
    }
}

/// Float ears from an audio file, at the file's own sample rate.
/// A stereo file stays stereo. A mono file is one ear, which the shaper centers.
enum MurmurHoldPCM {
    nonisolated static func read(_ url: URL) -> (channels: [[Float]], rate: Int)? {
        guard let file = try? AVAudioFile(forReading: url), file.length > 0 else { return nil }
        let rate = file.processingFormat.sampleRate
        let sourceChannels = Int(file.processingFormat.channelCount)
        guard rate > 0, rate.isFinite, sourceChannels > 0 else { return nil }
        let want = min(2, sourceChannels)
        guard let planar = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: rate,
                                         channels: AVAudioChannelCount(want), interleaved: false),
              let source = AVAudioPCMBuffer(pcmFormat: file.processingFormat,
                                            frameCapacity: AVAudioFrameCount(file.length)),
              (try? file.read(into: source)) != nil,
              source.frameLength > 0 else { return nil }
        let buffer: AVAudioPCMBuffer
        if source.format.sampleRate == planar.sampleRate,
           source.format.channelCount == planar.channelCount,
           source.format.commonFormat == .pcmFormatFloat32,
           !source.format.isInterleaved {
            buffer = source
        } else if let converted = convert(source, to: planar) {
            buffer = converted
        } else {
            return nil
        }
        guard let data = buffer.floatChannelData else { return nil }
        let count = Int(buffer.frameLength)
        guard count > 0 else { return nil }
        var channels: [[Float]] = []
        for channel in 0..<Int(buffer.format.channelCount) {
            let pointer = data[channel]
            var samples = [Float](repeating: 0, count: count)
            for index in 0..<count { samples[index] = pointer[index] }
            channels.append(samples)
        }
        return (channels, Int(rate.rounded()))
    }

    private nonisolated static func convert(_ source: AVAudioPCMBuffer, to format: AVAudioFormat) -> AVAudioPCMBuffer? {
        guard let converter = AVAudioConverter(from: source.format, to: format) else { return nil }
        let ratio = format.sampleRate / source.format.sampleRate
        let capacity = AVAudioFrameCount(Double(source.frameLength) * ratio) + 32
        guard let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return nil }
        nonisolated(unsafe) let input = source
        nonisolated(unsafe) var supplied = false
        var failure: NSError?
        let status = converter.convert(to: output, error: &failure) { _, inputStatus in
            if supplied { inputStatus.pointee = .endOfStream; return nil }
            supplied = true
            inputStatus.pointee = .haveData
            return input
        }
        guard failure == nil, status != .error, output.frameLength > 0 else { return nil }
        return output
    }
}
