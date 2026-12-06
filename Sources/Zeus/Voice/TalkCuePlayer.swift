import AppKit
import AVFoundation
import Foundation
import ZeusCore

/// Plays the talk / Murmur Cmd-hold start and end cues. Prefers the Superwhisper Classic
/// files bundled under Sounds/ (copied from Superwhisper StartClassic/StopClassic); falls
/// back to the Superwhisper.app install path, then the neutral system sound.
/// The bundled files are AAC in an m4a container. `AVAudioPlayer` decodes them. `NSSound`
/// by reference often returns nothing for that container, which left the hold silent.
/// Dictation's Command hold does not use this raw playback. It plays `MurmurHoldPlayer`,
/// which trims and levels the same files.
@MainActor
protocol TalkCuePlaying: AnyObject {
    func preload()
    func playStart()
    func playEnd()
}

@MainActor
final class InstalledTalkCuePlayer: TalkCuePlaying {
    static let shared = InstalledTalkCuePlayer()

    private enum Loaded {
        case file(AVAudioPlayer)
        case system(NSSound)

        func play() {
            switch self {
            case .file(let player):
                player.stop()
                player.currentTime = 0
                player.play()
            case .system(let sound):
                sound.stop()
                sound.currentTime = 0
                sound.play()
            }
        }
    }

    private var cached: [TalkCueKind: Loaded] = [:]
    private var logged: Set<TalkCueKind> = []

    func preload() {
        cached[.start] = load(.start)
        cached[.end] = load(.end)
    }

    func playStart() { play(.start) }
    func playEnd() { play(.end) }

    private func play(_ kind: TalkCueKind) {
        let sound = cached[kind] ?? load(kind)
        cached[kind] = sound
        sound?.play()
    }

    private func load(_ kind: TalkCueKind) -> Loaded? {
        var paths = TalkCueFiles.candidates(kind)
        // ZeusResources.bundle is the SPM resource bundle used by ZeusSound.
        let file = TalkCueFiles.fileName(kind)
        if let url = ZeusResources.bundle?.resourceURL?.appendingPathComponent("Sounds/\(file)") {
            paths.insert(url.path, at: 0)
        }
        var seen = Set<String>()
        paths = paths.filter { seen.insert($0).inserted }
        for path in paths where FileManager.default.isReadableFile(atPath: path) {
            let url = URL(fileURLWithPath: path)
            if let player = try? AVAudioPlayer(contentsOf: url) {
                player.prepareToPlay()
                return .file(player)
            }
            if let sound = NSSound(contentsOfFile: path, byReference: false) {
                return .system(sound)
            }
        }
        if !logged.contains(kind) {
            logged.insert(kind)
            NSLog("[ZEUS] talk cue %@ unreadable (tried %@); using %@",
                  kind.rawValue, paths.joined(separator: ", "), TalkCueFiles.fallbackSystemSound)
        }
        return NSSound(named: NSSound.Name(TalkCueFiles.fallbackSystemSound)).map { .system($0) }
    }
}
