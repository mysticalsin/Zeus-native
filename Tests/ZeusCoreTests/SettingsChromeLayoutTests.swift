import Testing
import ZeusCore

@Suite("Settings chrome, Close, and the window band")
struct SettingsChromeLayoutTests {
    @Test func theWindowBandStaysAboveTheSidebarMarkAndThePanel() {
        let band = SettingsChromeLayout.band()
        #expect(band.minY == 0)
        #expect(band.height == SettingsChromeLayout.bandHeight)
        #expect(band.width == SettingsChromeLayout.windowWidth)
        #expect(SettingsChromeLayout.showsTitlebarSeparator == false)
        #expect(SettingsChromeLayout.mark.minY >= band.maxY)
        #expect(SettingsChromeLayout.wordmark.y >= band.maxY)
        #expect(SettingsChromeLayout.panel.minY >= band.maxY)
        #expect(!SettingsChromeLayout.overlaps(band, SettingsChromeLayout.mark))
        #expect(!SettingsChromeLayout.overlaps(SettingsChromeLayout.closeButton, SettingsChromeLayout.mark))
        #expect(!SettingsChromeLayout.overlaps(SettingsChromeLayout.closeButton, SettingsChromeLayout.panel))
    }

    @Test func closeStaysInTheTrafficClusterAndOutOfTheDragBand() {
        let close = SettingsChromeLayout.closeButton
        let mini = SettingsChromeLayout.miniaturizeButton
        let zoom = SettingsChromeLayout.zoomButton
        #expect(close.maxX <= mini.minX)
        #expect(mini.maxX <= zoom.minX)
        #expect(zoom.maxX <= SettingsChromeLayout.trafficWidth)
        #expect(close.maxY <= SettingsChromeLayout.bandHeight)
        #expect(SettingsChromeLayout.band().contains(PointBox.center(close)))
        #expect(!SettingsChromeLayout.bandAcceptsDrag(at: PointBox.center(close)))
        #expect(!SettingsChromeLayout.bandAcceptsDrag(at: PointBox.center(zoom)))
        #expect(SettingsChromeLayout.bandAcceptsDrag(at: .init(x: SettingsChromeLayout.trafficWidth + 8, y: 12)))
        #expect(!SettingsChromeLayout.bandAcceptsDrag(at: .init(x: 400, y: SettingsChromeLayout.bandHeight)))
        #expect(!SettingsChromeLayout.bandAcceptsDrag(at: .init(x: -1, y: 12)))
    }

    @Test func chromeBackgroundIsThePaletteWindow() {
        #expect(SettingsChromeLayout.background(.dark) == WindowGlassPalette.tokens(.dark).window)
        #expect(SettingsChromeLayout.background(.light) == WindowGlassPalette.tokens(.light).window)
        #expect(SettingsChromeLayout.background(.light) != SettingsChromeLayout.background(.dark))
        #expect(WindowGlassPalette.contrast(
            WindowGlassPalette.tokens(.dark).text,
            SettingsChromeLayout.background(.dark)) >= 4.5)
        #expect(WindowGlassPalette.contrast(
            WindowGlassPalette.tokens(.light).text,
            SettingsChromeLayout.background(.light)) >= 4.5)
    }

    @Test func closeDiscIsBlackAndRimmedStrongerThanSettings() {
        let settings = SettingsChromeLayout.headerControl(.settings, crowded: false)
        let close = SettingsChromeLayout.headerControl(.close, crowded: false)
        let more = SettingsChromeLayout.headerControl(.more, crowded: false)
        #expect(settings.diameter == SettingsChromeLayout.openDiameter)
        #expect(close.diameter == settings.diameter)
        #expect(more.diameter == settings.diameter)
        #expect(settings.diameter == 30)
        #expect(settings.fillIsBlack && close.fillIsBlack && more.fillIsBlack)
        #expect(close.rimOpacity > settings.rimOpacity)
        #expect(settings.rimOpacity == more.rimOpacity)
        #expect(close.symbolOpacity > settings.symbolOpacity)
        let tight = SettingsChromeLayout.headerControl(.close, crowded: true)
        #expect(tight.diameter == SettingsChromeLayout.crowdedDiameter)
        #expect(tight.diameter == 28)
        #expect(tight.fillIsBlack)
        #expect(tight.rimOpacity == close.rimOpacity)
    }
}

private enum PointBox {
    static func center(_ rect: SettingsChromeLayout.Rect) -> SettingsChromeLayout.Point {
        .init(x: rect.x + rect.width / 2, y: rect.y + rect.height / 2)
    }
}
