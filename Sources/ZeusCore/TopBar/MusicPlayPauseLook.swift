import Foundation

/// How the music bar draws Play and Pause.
///
/// Play and pause are the primary control: a filled disc and a dark glyph.
/// Skip stays a rimmed glyph. The play triangle's weight sits left of its box,
/// so it is nudged right until it looks centered. Pause needs no nudge.
/// Reduced motion swaps the glyph in place. Nothing here starts or stops a player.
public enum MusicPlayPauseLook {
    /// Glyph point size as a fraction of a home-card disc. The music page can pass its own glyph.
    public static let glyphScale = 0.40
    /// Largest optical shift of the play triangle, in points.
    public static let nudgeCap = 2.0
    /// The play triangle's centroid sits one sixth of the glyph width left of the box center.
    public static let playCentroidBias = 6.0

    public static func symbol(isPlaying: Bool) -> String {
        isPlaying ? "pause.fill" : "play.fill"
    }

    public static func label(isPlaying: Bool) -> String {
        isPlaying ? "Pause" : "Play"
    }

    /// Point size of the glyph inside a disc of `diameter`.
    public static func glyph(diameter: Double) -> Double {
        guard diameter.isFinite, diameter > 0 else { return 0 }
        return diameter * glyphScale
    }

    /// Hit size of the music-page control for a glyph drawn at `glyph` points.
    /// Same rule as the skip buttons: at least 28, otherwise the glyph plus 16.
    public static func diameter(glyph: Double) -> Double {
        guard glyph.isFinite, glyph > 0 else { return 28 }
        return max(28, glyph + 16)
    }

    /// Points to the right. Zero while the glyph is pause, and zero for a glyph that cannot be drawn.
    public static func glyphNudge(isPlaying: Bool, glyph: Double) -> Double {
        guard !isPlaying, glyph.isFinite, glyph > 0 else { return 0 }
        return min(glyph / playCentroidBias, nudgeCap)
    }

    /// A crossfade is allowed only when Reduce Motion is off.
    public static func animatesSymbol(reduceMotion: Bool) -> Bool {
        !reduceMotion
    }
}
