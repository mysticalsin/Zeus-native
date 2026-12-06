import Testing
import ZeusCore

@Suite("Settings close and dismiss")
struct SettingsDismissTests {
    @Test func escapePeelsTheFrontLayerAndThenCloses() {
        #expect(SettingsDismiss.plan(request: .escape, layers: [.reset, .search, .field, .shortcut, .sheet]) == [.dismissSheet])
        #expect(SettingsDismiss.plan(request: .escape, layers: [.field, .shortcut, .shortcut]) == [.cancelShortcut])
        #expect(SettingsDismiss.plan(request: .escape, layers: [.search, .field]) == [.endFieldEditing])
        #expect(SettingsDismiss.plan(request: .escape, layers: [.reset, .search]) == [.clearSearch])
        #expect(SettingsDismiss.plan(request: .escape, layers: [.reset]) == [.cancelReset])
        #expect(SettingsDismiss.plan(request: .escape, layers: []) == [.closeWindow])
        #expect(SettingsDismiss.peelOrder == [.sheet, .shortcut, .field, .search, .reset])
    }

    @Test func theRedButtonAndCommandWReleaseEveryLayerThenClose() {
        let layers: [SettingsDismiss.Layer] = [.reset, .search, .field, .shortcut, .sheet]
        #expect(SettingsDismiss.plan(request: .systemClose, layers: layers) == [
            .dismissSheet, .cancelShortcut, .endFieldEditing, .clearSearch, .cancelReset, .closeWindow,
        ])
        #expect(SettingsDismiss.plan(request: .systemClose, layers: []) == [.closeWindow])
        #expect(SettingsDismiss.plan(request: .systemClose, layers: [.sheet, .sheet]).count == 2)
    }

    @Test func closePressStaysVisibleWhenMotionIsReduced() {
        let rest = SettingsDismiss.Press(opacity: 1, scale: 1)
        #expect(SettingsDismiss.closePress(pressed: false, reduceMotion: false) == rest)
        #expect(SettingsDismiss.closePress(pressed: false, reduceMotion: true) == rest)
        let moving = SettingsDismiss.closePress(pressed: true, reduceMotion: false)
        #expect(moving.opacity == SettingsDismiss.pressedOpacity)
        #expect(moving.opacity < 1)
        #expect(moving.scale == MotionTokens.pressScale)
        #expect(moving.scale < 1)
        let still = SettingsDismiss.closePress(pressed: true, reduceMotion: true)
        #expect(still.opacity == moving.opacity)
        #expect(still.scale == 1)
    }
}
