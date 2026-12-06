import Foundation

/// Where a music-bar transport command goes, and whether the bar may flip the entry it asked about.
///
/// A running scriptable player is told directly, and the bar flips that entry. A player that is not
/// running must not flip a card for a command that landed on someone else. A pin never sends the
/// press to the other player.
public enum MusicCommandRoute: Equatable, Sendable {
    case script(NowPlaying.Player, reportsToRequester: Bool)
    case mediaKey(reportsToRequester: Bool)
    /// The pinned player is not running. Nothing is sent, and the bar does not flip.
    case withheld
}

public enum MusicCommandRouting {
    public static func route(
        requested: NowPlaying.Player,
        requestedRunning: Bool,
        requestedScriptable: Bool,
        followPinned: Bool,
        otherScriptable: NowPlaying.Player?
    ) -> MusicCommandRoute {
        if requestedRunning {
            if requestedScriptable { return .script(requested, reportsToRequester: true) }
            return .mediaKey(reportsToRequester: true)
        }
        if followPinned { return .withheld }
        if let other = otherScriptable, other != requested {
            return .script(other, reportsToRequester: false)
        }
        return .mediaKey(reportsToRequester: false)
    }
}
