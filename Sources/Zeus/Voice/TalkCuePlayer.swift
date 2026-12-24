import AppKit
import AVFoundation
import Foundation
import ZeusCore

/// Plays the talk / Murmur hold start and end cues, and the quiet ambient bed while a hold listens.
/// Prefers the Superwhisper Classic files bundled under Sounds/; falls back to the Superwhisper.app
/// install path, then the neutral system sound. The bed is `running_loop.m4a` at half the dictation
/// cue volume. The bundled files are AAC in an m4a container. `AVAudioPlayer` decodes them.
/// Dictation's Command hold plays `MurmurHoldPlayer` for shaped edges and uses this player's ambient bed.
@MainActor
protocol TalkCuePlaying: AnyObject {
    func preload()
    func playStart()
    func playEnd()
    func startAmbient(volume: Float)
    func stopAmbient()
}

@MainActor
final class InstalledTalkCuePlayer: TalkCuePlaying {
    static let shared = InstalledTalkCuePlayer()

    @MainActor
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
    private var loggedAmbient = false
    private var ambient: AVAudioPlayer?

    /// For tests: the object that plays a cue, and the one that plays the bed.
    func heldPlayer(_ kind: TalkCueKind) -> AnyObject? {
        switch cached[kind] {
        case .file(let player): player
        case .system(let sound): sound
        case nil: nil
        }
    }
    var heldAmbientPlayer: AnyObject? { ambient }

    /// Loads each cue once and keeps its player. AVFAudio reports a player's state changes with a perform on
    /// the main thread that it schedules from the audio queue's thread, so a player released while it plays
    /// can be messaged after it is freed, which ends the process. Every talk press calls this.
    func preload() {
        for kind in [TalkCueKind.start, .end] where cached[kind] == nil { cached[kind] = load(kind) }
    }

    func playStart() { play(.start) }
    func playEnd() { play(.end) }

    /// Loops the ambient bed. A second call while it is already playing only updates the volume.
    func startAmbient(volume: Float) {
        guard volume > 0 else { return }
        if let ambient, ambient.isPlaying {
            ambient.volume = volume
            return
        }
        guard let player = ambient ?? loadAmbient() else { return }
        player.numberOfLoops = -1
        player.volume = volume
        player.currentTime = 0
        ambient = player
        guard !ZeusSound.isMutedForTesting else { return }
        player.play()
    }

    /// The player stays for the next hold (see `preload`).
    func stopAmbient() { ambient?.stop() }

    private func play(_ kind: TalkCueKind) {
        let sound = cached[kind] ?? load(kind)
        cached[kind] = sound
        sound?.play()
    }

    private func load(_ kind: TalkCueKind) -> Loaded? {
        let paths = lookupPaths(TalkCueFiles.fileName(kind), extra: TalkCueFiles.candidates(kind))
        for path in paths where Self.mayOpen(path, approved: paths) {
            let url = URL(fileURLWithPath: path)
            if let player = try? AVAudioPlayer(contentsOf: url) {
                player.volume = 0
                player.prepareToPlay()
                return .file(player)
            }
            if let sound = NSSound(contentsOfFile: path, byReference: false) {
                sound.volume = 0
                return .system(sound)
            }
        }
        if !logged.contains(kind) {
            logged.insert(kind)
            NSLog("[ZEUS] talk cue %@ unreadable; using %@", kind.rawValue, TalkCueFiles.fallbackSystemSound)
        }
        return NSSound(named: NSSound.Name(TalkCueFiles.fallbackSystemSound)).map { $0.volume = 0; return .system($0) }
    }

    private func loadAmbient() -> AVAudioPlayer? {
        let file = MurmurHoldCue.ambientFileName
        for path in lookupPaths(file, extra: []) where FileManager.default.isReadableFile(atPath: path) {
            if let player = try? AVAudioPlayer(contentsOf: URL(fileURLWithPath: path)) {
                player.prepareToPlay()
                return player
            }
        }
        if !loggedAmbient {
            loggedAmbient = true
            NSLog("[ZEUS] murmur ambient %@ unreadable", file)
        }
        return nil
    }

    /// ZeusResources first, then the caller's list, then the app bundle's Sounds folder.
    private func lookupPaths(_ file: String, extra: [String]) -> [String] {
        var paths: [String] = []
        if let url = ZeusResources.bundle?.resourceURL?.appendingPathComponent("Sounds/\(file)") {
            paths.append(url.path)
        }
        paths.append(contentsOf: extra)
        if let resource = Bundle.main.resourceURL {
            paths.append(resource.appendingPathComponent("Sounds/\(file)").path)
        }
        var seen = Set<String>()
        return paths.filter { seen.insert($0).inserted }
    }

    /// The cue is one path this load already listed, a regular file, and not a symlink to a different path.
    private static func mayOpen(_ path: String, approved: [String]) -> Bool {
        let url = URL(fileURLWithPath: path)
        let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        let regular = values?.isRegularFile == true && values?.isSymbolicLink != true
        let resolved = url.resolvingSymlinksInPath().path
        return TalkCueFiles.mayOpen(path, approved: approved, isRegularFile: { _ in regular }, resolvedPath: { _ in resolved })
    }
}
