import Testing
@testable import ZeusCore

@Suite struct MusicIconSelectionTests {
    @Test func aSelectedMusicIconStaysGrayInsideThePill() {
        let selected = MusicIconSelection.paint(selected: true)
        let idle = MusicIconSelection.paint(selected: false)
        #expect(MusicIconSelection.symbol == "music.note")
        #expect(selected.opacity == MusicIconSelection.selectedOpacity)
        #expect(selected.opacity == 0.62)
        #expect(selected.opacity < 0.75)
        #expect(selected.opacity > idle.opacity)
        #expect(selected.drawsSelectionPill)
        #expect(selected.accessibilityValue == "Selected")
        #expect(idle.opacity == MusicIconSelection.idleOpacity)
        #expect(idle.opacity == 0.42)
        #expect(idle.opacity > 0.3)
        #expect(!idle.drawsSelectionPill)
        #expect(idle.accessibilityValue.isEmpty)
        #expect(selected != idle)
    }

    @Test func anIdleMusicIconIsQuieterAndTheEmptyTileIsNotASelection() {
        let idle = MusicIconSelection.paint(selected: false)
        #expect(MusicIconSelection.placeholderOpacity == 0.46)
        #expect(MusicIconSelection.placeholderOpacity > 0.3)
        #expect(MusicIconSelection.placeholderOpacity < 0.75)
        #expect(MusicIconSelection.placeholderOpacity != idle.opacity)
        #expect(MusicIconSelection.placeholderOpacity != MusicIconSelection.selectedOpacity)
        #expect(MusicIconSelection.paint(selected: true) == MusicIconSelection.paint(selected: true))
        #expect(!MusicIconSelection.paint(selected: false).drawsSelectionPill)
    }
}
