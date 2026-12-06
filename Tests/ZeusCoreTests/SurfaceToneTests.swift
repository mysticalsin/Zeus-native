import Testing
import ZeusCore

@Suite("Surface tone")
struct SurfaceToneTests {
    @Test func quietMurmurWashStaysBehindTheRecordingMark() {
        let quiet = SurfaceTone.murmurPaint(capturing: false)
        let capturing = SurfaceTone.murmurPaint(capturing: true)
        #expect(quiet.wash == SurfaceTone.quietMurmurWash)
        #expect(quiet.mark == nil)
        #expect(capturing.wash == SurfaceTone.quietMurmurWash)
        #expect(capturing.mark == SurfaceTone.recordingMark)
        #expect(SurfaceTone.quietMurmurWash != SurfaceTone.recordingMark)
        #expect(SurfaceTone.quietMurmurWash != 0xEC4899)
        #expect(SurfaceTone.quietMurmurWashName == "Quiet Murmur wash")
        #expect(SurfaceTone.rgb(SurfaceTone.quietMurmurWash) == SurfaceTone.RGB(red: 32, green: 34, blue: 38))
    }

    @Test func grayMusicNoteSelectionIsTheSelectedNoteOnly() {
        #expect(SurfaceTone.grayMusicNoteSelection(symbol: "music.note", selected: true))
        #expect(!SurfaceTone.grayMusicNoteSelection(symbol: "music.note", selected: false))
        #expect(!SurfaceTone.grayMusicNoteSelection(symbol: "water.waves", selected: true))
        #expect(!SurfaceTone.grayMusicNoteSelection(symbol: "mic.fill", selected: true))
        #expect(SurfaceTone.musicNoteSelection != 0xEC4899)
        #expect(SurfaceTone.musicNoteSelection != SurfaceTone.recordingMark)
        #expect(SurfaceTone.musicNoteGlyph != SurfaceTone.musicNoteSelection)
        #expect(SurfaceTone.grayMusicNoteSelectionName == "Gray Music note selection")
        #expect(SurfaceTone.rgb(SurfaceTone.musicNoteSelection) == SurfaceTone.RGB(red: 53, green: 53, blue: 55))
        #expect(SurfaceTone.rgb(SurfaceTone.musicNoteGlyph) == SurfaceTone.RGB(red: 176, green: 178, blue: 182))
    }

    @Test func theWashAndTheNoteClearContrast() {
        let glyph = palette(SurfaceTone.musicNoteGlyph)
        let fill = palette(SurfaceTone.musicNoteSelection)
        let wash = palette(SurfaceTone.quietMurmurWash)
        let mark = palette(SurfaceTone.recordingMark)
        #expect(WindowGlassPalette.contrast(glyph, fill) >= 4.5)
        #expect(WindowGlassPalette.contrast(mark, wash) >= 4.5)
        #expect(wash != fill)
    }

    private func palette(_ token: UInt32) -> WindowGlassPalette.RGB {
        let rgb = SurfaceTone.rgb(token)
        return WindowGlassPalette.RGB(rgb.red, rgb.green, rgb.blue)
    }
}
