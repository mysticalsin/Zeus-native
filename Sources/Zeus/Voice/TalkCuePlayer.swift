import AppKit
import Foundation
import ZeusCore

/// Plays the talk / Murmur Cmd-hold start and end cues. Prefers the Superwhisper Classic
/// files bundled under Sounds/ (copied from Superwhisper StartClassic/StopClassic); falls
/// back to the Superwhisper.app install path, then the neutral system sound.
@MainActor
protocol TalkCuePlaying: AnyObject {
    func preload()
    func playStart()
    func playEnd()
}

@MainActor
final class InstalledTalkCuePlayer: TalkCuePlaying {
    static let shared = InstalledTalkCuePlayer()

    private var cached: [TalkCueKind: NSSound] = [:]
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
        sound?.stop()
        sound?.currentTime = 0
        sound?.play()
    }

    private func load(_ kind: TalkCueKind) -> NSSound? {
        var paths = TalkCueFiles.candidates(kind)
        // ZeusResources.bundle is the SPM resource bundle used by ZeusSound.
        let file = TalkCueFiles.fileName(kind)
        if let url = ZeusResources.bundle?.resourceURL?.appendingPathComponent("Sounds/\(file)") {
            paths.insert(url.path, at: 0)
        }
        var seen = Set<String>()
        paths = paths.filter { seen.insert($0).inserted }
        for path in paths where Self.mayOpen(path) {
            if let sound = NSSound(contentsOfFile: path, byReference: true) {
                return sound
            }
        }
        let fallbackPath = TalkCueFiles.path(kind)
        if !logged.contains(kind) {
            logged.insert(kind)
            NSLog("[ZEUS] talk cue %@ unreadable (tried %@); using %@",
                  kind.rawValue, paths.joined(separator: ", "), TalkCueFiles.fallbackSystemSound)
        }
        _ = fallbackPath
        return NSSound(named: NSSound.Name(TalkCueFiles.fallbackSystemSound))
    }

    /// The cue is one approved file, a regular file, and not a symlink to a different path.
    private static func mayOpen(_ path: String) -> Bool {
        let url = URL(fileURLWithPath: path)
        let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        let regular = values?.isRegularFile == true && values?.isSymbolicLink != true
        let resolved = url.resolvingSymlinksInPath().path
        return TalkCueFiles.mayOpen(path, isRegularFile: { _ in regular }, resolvedPath: { _ in resolved })
    }
}
