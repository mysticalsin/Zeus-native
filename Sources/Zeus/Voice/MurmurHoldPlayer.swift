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
        player.volume = Float(DictationCueSynth.clampedVolume(volumePercent)) / 100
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

    /// Shaped WAV of the file, or nil when the file cannot be read as samples.
    private static func shapedPlayer(_ url: URL) -> AVAudioPlayer? {
        guard let pcm = MurmurHoldPCM.read(url) else { return nil }
        let shaped = MurmurHoldPolish.shape(pcm.samples, sampleRate: pcm.rate)
        guard !shaped.isEmpty else { return nil }
        let wav = PCM16.wav(shaped, sampleRate: pcm.rate)
        guard let player = try? AVAudioPlayer(data: wav) else { return nil }
        return player
    }
}

/// One mono float buffer from an audio file, at the file's own sample rate.
enum MurmurHoldPCM {
    nonisolated static func read(_ url: URL) -> (samples: [Float], rate: Int)? {
        guard let file = try? AVAudioFile(forReading: url), file.length > 0 else { return nil }
        let rate = file.processingFormat.sampleRate
        guard rate > 0,
              let mono = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: rate, channels: 1, interleaved: false),
              let source = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)),
              (try? file.read(into: source)) != nil,
              source.frameLength > 0 else { return nil }
        let buffer: AVAudioPCMBuffer
        if source.format.sampleRate == mono.sampleRate, source.format.channelCount == 1,
           source.format.commonFormat == .pcmFormatFloat32, !source.format.isInterleaved {
            buffer = source
        } else if let converted = convert(source, to: mono) {
            buffer = converted
        } else {
            return nil
        }
        guard let channels = buffer.floatChannelData else { return nil }
        let count = Int(buffer.frameLength)
        guard count > 0 else { return nil }
        let pointer = channels[0]
        var samples = [Float](repeating: 0, count: count)
        for index in 0..<count { samples[index] = pointer[index] }
        return (samples, Int(rate.rounded()))
    }

    private nonisolated static func convert(_ source: AVAudioPCMBuffer, to format: AVAudioFormat) -> AVAudioPCMBuffer? {
        guard let converter = AVAudioConverter(from: source.format, to: format) else { return nil }
        let capacity = AVAudioFrameCount(Double(source.frameLength) * format.sampleRate / source.format.sampleRate) + 32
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
