import AVFoundation
import Foundation
import ZeusCore

/// Plays the shaped Superwhisper classic files for a Murmur Command hold.
///
/// Talk (Control+Option) keeps `InstalledTalkCuePlayer` and the raw files. This player decodes
/// with `AVAudioFile`, shapes the samples, and plays the result with `AVAudioPlayer`.
@MainActor
final class MurmurHoldPlayer {
    static let shared = MurmurHoldPlayer()

    private var startSamples: [Float] = []
    private var stopSamples: [Float] = []
    private var sampleRate: Double = 44_100
    private var startPlayer: AVAudioPlayer?
    private var stopPlayer: AVAudioPlayer?
    private var handoffPlayer: AVAudioPlayer?

    func preload() {
        guard startPlayer == nil, stopPlayer == nil else { return }
        if let loaded = load(.start) {
            startSamples = loaded.samples
            sampleRate = loaded.rate
            startPlayer = loaded.player
        }
        if let loaded = load(.end) {
            stopSamples = loaded.samples
            if startPlayer == nil { sampleRate = loaded.rate }
            stopPlayer = loaded.player
        }
    }

    @discardableResult
    func playStart(volumePercent: Int) -> Bool {
        preload()
        guard let startPlayer else { return false }
        handoffPlayer?.stop()
        stopPlayer?.stop()
        startPlayer.volume = MurmurHoldCuePolish.playbackGain(percent: volumePercent)
        startPlayer.currentTime = 0
        guard startPlayer.play() else { return false }
        FlightRecorder.shared.record("sound", "murmur hold start", TalkCueFiles.startFileName)
        return true
    }

    func playStop(volumePercent: Int) {
        preload()
        let gain = MurmurHoldCuePolish.playbackGain(percent: volumePercent)
        if let startPlayer, startPlayer.isPlaying, !stopSamples.isEmpty {
            let played = Int((startPlayer.currentTime * sampleRate).rounded(.down))
            startPlayer.stop()
            let mixed = MurmurHoldCuePolish.handoff(start: startSamples, played: played, stop: stopSamples, sampleRate: sampleRate)
            if play(mixed, volume: gain) {
                FlightRecorder.shared.record("sound", "murmur hold stop", TalkCueFiles.endFileName)
                return
            }
        }
        startPlayer?.stop()
        guard let stopPlayer else { return }
        stopPlayer.volume = gain
        stopPlayer.currentTime = 0
        guard stopPlayer.play() else { return }
        FlightRecorder.shared.record("sound", "murmur hold stop", TalkCueFiles.endFileName)
    }

    private struct Loaded {
        var samples: [Float]
        var rate: Double
        var player: AVAudioPlayer
    }

    private func load(_ kind: TalkCueKind) -> Loaded? {
        guard let url = url(kind) else { return nil }
        if let shaped = shapedSamples(url),
           let wav = MurmurHoldCuePolish.wav(shaped.samples, sampleRate: shaped.rate),
           let player = try? AVAudioPlayer(data: wav) {
            player.prepareToPlay()
            return Loaded(samples: shaped.samples, rate: shaped.rate, player: player)
        }
        guard let player = try? AVAudioPlayer(contentsOf: url) else { return nil }
        player.prepareToPlay()
        return Loaded(samples: [], rate: 44_100, player: player)
    }

    private func shapedSamples(_ url: URL) -> (samples: [Float], rate: Double)? {
        guard let file = try? AVAudioFile(forReading: url) else { return nil }
        let rate = file.processingFormat.sampleRate
        guard rate > 0 else { return nil }
        let capped = min(file.length, Int64(rate * 5))
        let frames = AVAudioFrameCount(capped)
        guard frames > 0, let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: frames) else { return nil }
        do { try file.read(into: buffer) } catch { return nil }
        let count = Int(buffer.frameLength)
        let channels = Int(buffer.format.channelCount)
        guard count > 0, channels > 0, let data = buffer.floatChannelData else { return nil }
        var planar: [[Float]] = []
        planar.reserveCapacity(channels)
        for channel in 0..<channels {
            planar.append(Array(UnsafeBufferPointer(start: data[channel], count: count)))
        }
        let shaped = MurmurHoldCuePolish.shape(MurmurHoldCuePolish.downmix(planar: planar), sampleRate: rate)
        guard !shaped.isEmpty else { return nil }
        return (shaped, rate)
    }

    private func play(_ samples: [Float], volume: Float) -> Bool {
        guard let wav = MurmurHoldCuePolish.wav(samples, sampleRate: sampleRate),
              let player = try? AVAudioPlayer(data: wav) else { return false }
        player.volume = volume
        player.prepareToPlay()
        handoffPlayer = player
        return player.play()
    }

    private func url(_ kind: TalkCueKind) -> URL? {
        var paths = TalkCueFiles.candidates(kind)
        let file = TalkCueFiles.fileName(kind)
        if let bundled = ZeusResources.bundle?.resourceURL?.appendingPathComponent("Sounds/\(file)").path {
            paths.insert(bundled, at: 0)
        }
        var seen = Set<String>()
        for path in paths where seen.insert(path).inserted && FileManager.default.isReadableFile(atPath: path) {
            return URL(fileURLWithPath: path)
        }
        return nil
    }
}
