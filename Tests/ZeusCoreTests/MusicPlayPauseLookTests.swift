import Foundation
import Testing
@testable import ZeusCore

@Suite("Music bar play and pause look") struct MusicPlayPauseLookTests {
    @Test func playingDrawsPauseWithNoNudge() {
        #expect(MusicPlayPauseLook.symbol(isPlaying: true) == "pause.fill")
        #expect(MusicPlayPauseLook.label(isPlaying: true) == "Pause")
        #expect(MusicPlayPauseLook.glyphNudge(isPlaying: true, glyph: 19) == 0)
        #expect(MusicPlayPauseLook.glyphNudge(isPlaying: true, glyph: 11.2) == 0)
    }

    @Test func pausedDrawsPlayAndNudgesTheTriangleRight() {
        #expect(MusicPlayPauseLook.symbol(isPlaying: false) == "play.fill")
        #expect(MusicPlayPauseLook.label(isPlaying: false) == "Play")
        #expect(MusicPlayPauseLook.glyphNudge(isPlaying: false, glyph: 6) == 1)
        #expect(MusicPlayPauseLook.glyphNudge(isPlaying: false, glyph: 3) == 0.5)
        #expect(MusicPlayPauseLook.glyphNudge(isPlaying: false, glyph: 12) == MusicPlayPauseLook.nudgeCap)
        #expect(MusicPlayPauseLook.glyphNudge(isPlaying: false, glyph: 19) == MusicPlayPauseLook.nudgeCap)
    }

    @Test func aGlyphThatCannotBeDrawnIsNotNudged() {
        for glyph in [0.0, -4, Double.nan, Double.infinity, -Double.infinity] {
            #expect(MusicPlayPauseLook.glyphNudge(isPlaying: false, glyph: glyph) == 0)
            #expect(MusicPlayPauseLook.glyphNudge(isPlaying: true, glyph: glyph) == 0)
        }
    }

    @Test func theMusicPageKeepsTheSkipButtonHitSize() {
        #expect(MusicPlayPauseLook.diameter(glyph: 19) == 35)
        #expect(MusicPlayPauseLook.diameter(glyph: 4) == 28)
        for glyph in [0.0, -1, Double.nan, Double.infinity] {
            #expect(MusicPlayPauseLook.diameter(glyph: glyph) == 28)
        }
    }

    @Test func aHomeDiscUsesFortyPercentOfItsDiameter() {
        #expect(MusicPlayPauseLook.glyphScale == 0.40)
        #expect(MusicPlayPauseLook.glyph(diameter: 30) == 30 * MusicPlayPauseLook.glyphScale)
        #expect(MusicPlayPauseLook.glyph(diameter: 28) == 28 * MusicPlayPauseLook.glyphScale)
        for diameter in [0.0, -8, Double.nan, Double.infinity] {
            #expect(MusicPlayPauseLook.glyph(diameter: diameter) == 0)
        }
    }

    @Test func reducedMotionSwapsTheGlyphInPlace() {
        #expect(MusicPlayPauseLook.animatesSymbol(reduceMotion: true) == false)
        #expect(MusicPlayPauseLook.animatesSymbol(reduceMotion: false) == true)
    }
}
