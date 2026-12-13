import Foundation
import Observation
import ZeusCore

/// On-demand Up Next queue bridge for Apple Music and Spotify inside the Notch Music drawer.
/// Runs zero background timers; refreshes only when the user opens the Queue panel.
@MainActor
@Observable
final class NotchQueueController {
    static let shared = NotchQueueController()

    private(set) var tracks: [NotchQueuePolicy.Track] = []
    private(set) var isLoading = false
    private(set) var statusNote: String?
    private(set) var activePlayer: NowPlaying.Player?

    @ObservationIgnored private var loadGeneration: UInt64 = 0

    func refresh(for playing: NowPlaying?) {
        guard !TopBarStyle.isSnapshot, !StartupPolicy.current.isQA else { return }
        let resolvedPlayer: NowPlaying.Player?
        if let source = playing?.source {
            switch source {
            case .player(let player):
                resolvedPlayer = player
            case .browser:
                resolvedPlayer = nil
            }
        } else {
            resolvedPlayer = .music
        }
        activePlayer = resolvedPlayer
        loadGeneration &+= 1
        let gen = loadGeneration
        guard let player = resolvedPlayer else {
            isLoading = false
            tracks = []
            statusNote = "Up Next queue is available for Apple Music and Spotify."
            return
        }
        isLoading = true
        statusNote = nil
        Task { @MainActor [weak self] in
            let outcome = await Task.detached(priority: .userInitiated) { () async -> (tracks: [NotchQueuePolicy.Track], note: String?) in
                switch player {
                case .music:
                    return await Self.fetchAppleMusicQueue()
                case .spotify:
                    return await Self.fetchSpotifyQueue()
                }
            }.value
            guard let self, self.loadGeneration == gen else { return }
            self.isLoading = false
            self.tracks = outcome.tracks
            self.statusNote = outcome.note
        }
    }

    func playTrack(_ track: NotchQueuePolicy.Track, topBar: TopBarModel) {
        guard !TopBarStyle.isSnapshot, !StartupPolicy.current.isQA else { return }
        guard activePlayer == .music, track.index > 0 else {
            topBar.musicCommand(.open)
            return
        }
        let targetIndex = track.index
        Task.detached(priority: .userInitiated) {
            let script = """
            tell application "Music"
                if it is running then
                    try
                        play track \(targetIndex) of current playlist
                    end try
                end if
            end tell
            """
            _ = await Self.runOsascript(script)
        }
    }

    private nonisolated static func fetchAppleMusicQueue() async -> ([NotchQueuePolicy.Track], String?) {
        let script = """
        tell application "Music"
            if not (it is running) then return ""
            try
                set curIdx to index of current track
                set pl to current playlist
                set totalCount to count of tracks of pl
                if totalCount is 0 then return ""
                set startIdx to curIdx + 1
                if startIdx > totalCount then return ""
                set endIdx to startIdx + 14
                if endIdx > totalCount then set endIdx to totalCount
                set outLines to ""
                repeat with i from startIdx to endIdx
                    set t to track i of pl
                    set rowLine to (i as string) & tab & (name of t) & tab & (artist of t) & tab & (album of t) & tab & ((duration of t) as string)
                    set outLines to outLines & rowLine & linefeed
                end repeat
                return outLines
            on error
                return ""
            end try
        end tell
        """
        guard let output = await runOsascript(script) else {
            return ([], "Allow Automation for Music in System Settings to view Up Next.")
        }
        let parsed = NotchQueuePolicy.parseAppleScriptRows(output, limit: 15)
        if parsed.isEmpty {
            return ([], "No upcoming tracks in current Music playlist.")
        }
        return (parsed, nil)
    }

    private nonisolated static func fetchSpotifyQueue() async -> ([NotchQueuePolicy.Track], String?) {
        let script = """
        tell application "Spotify"
            if not (it is running) then return ""
            try
                set t to current track
                return "1" & tab & (name of t) & tab & (artist of t) & tab & (album of t) & tab & (((duration of t) / 1000) as string)
            on error
                return ""
            end try
        end tell
        """
        guard let output = await runOsascript(script) else {
            return ([], "Allow Automation for Spotify to inspect playback.")
        }
        let parsed = NotchQueuePolicy.parseAppleScriptRows(output, limit: 1)
        if parsed.isEmpty {
            return ([], "Start a Spotify playlist to see playback details.")
        }
        return (parsed, "Spotify exposes the current track via AppleScript; click to open Spotify queue.")
    }

    private nonisolated static func runOsascript(_ source: String) async -> String? {
        guard let result = await TopBarProcessRunner.run(
            executable: "/usr/bin/osascript",
            arguments: ["-e", source],
            captureStdout: true,
            timeoutSeconds: 15
        ), result.status == 0 else { return nil }
        return String(data: result.data, encoding: .utf8)
    }
}
