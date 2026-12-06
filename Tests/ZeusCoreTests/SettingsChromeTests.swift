import CoreGraphics
import Testing
@testable import ZeusCore

@Suite("Settings chrome")
struct SettingsChromeTests {
    private var contentWidth: CGFloat { SettingsChrome.openContentWidth }

    @Test func settingsAndCloseKeepAFullHitAndOneOpticalRow() {
        #expect(GlanceTopBar.bodyWidth == 870)
        #expect(GlanceTopBar.tabRowInset == 24)
        #expect(GlanceTopBar.rowTrailing == 13)
        #expect(contentWidth == 833)
        #expect(GlanceTopBar.tabRowHeight == 34)
        #expect(SettingsChrome.hit == 30)
        #expect(MotionTokens.pressScale == 0.98)

        let open = SettingsChrome.cluster(contentWidth: contentWidth, rowHeight: GlanceTopBar.tabRowHeight, accessoryWidth: 0)
        #expect(SettingsChrome.controlsFit(open))
        #expect(open.capsuleMaxWidth == 725)
        #expect(open.frame(.settings) == CGRect(x: 731, y: 2, width: 30, height: 30))
        #expect(open.frame(.close) == CGRect(x: 767, y: 2, width: 30, height: 30))
        #expect(open.frame(.more) == CGRect(x: 803, y: 2, width: 30, height: 30))
        #expect(open.frame(.more).maxX == contentWidth)

        let crowded = SettingsChrome.cluster(
            contentWidth: contentWidth, rowHeight: GlanceTopBar.tabRowHeight, accessoryWidth: SettingsChrome.earbudWide)
        #expect(SettingsChrome.controlsFit(crowded))
        #expect(crowded.hit == 30)
        #expect(crowded.capsuleMaxWidth == 571)
        #expect(crowded.frame(.settings).minX == open.frame(.settings).minX)
        #expect(crowded.frame(.close).minX > crowded.frame(.settings).maxX)

        #expect(SettingsChrome.Control.allCases.map(\.rawValue) == ["settings", "close", "more"])
        #expect(SettingsChrome.Control.settings.symbol == "gearshape")
        #expect(SettingsChrome.Control.close.symbol == "xmark")
        #expect(SettingsChrome.Control.more.symbol == "ellipsis")
        #expect(SettingsChrome.Control.settings.identifier == "notch.settings")
        #expect(SettingsChrome.Control.close.identifier == "notch.close")
        #expect(SettingsChrome.Control.more.identifier == "notch.more")
        #expect(SettingsChrome.Control.settings.command == .openSettings)
        #expect(SettingsChrome.Control.close.command == .closePanel)
        #expect(SettingsChrome.Control.more.command == .showMore)
        #expect(SettingsChrome.Control.settings.glyph == SettingsChrome.Glyph(pointSize: 13, opticalY: 0.5))
        #expect(SettingsChrome.Control.close.glyph == SettingsChrome.Glyph(pointSize: 11, opticalY: 0.25))
        #expect(SettingsChrome.Control.more.glyph == SettingsChrome.Glyph(pointSize: 13, opticalY: -1))
        for control in SettingsChrome.Control.allCases {
            #expect(abs(control.glyph.opticalY) <= 1.5)
            #expect(SettingsChrome.glyphFits(control.glyph))
        }
        #expect(SettingsChrome.focusRingFits())
        #expect(SettingsChrome.rimWidth == 1)
        #expect(SettingsChrome.inkOpacity == 0.85)

        let pressed = SettingsChrome.press(reducedMotion: false, enabled: true, pressed: true)
        #expect(pressed == SettingsChrome.Press(scale: 0.98, opacity: 0.7))
        let reduced = SettingsChrome.press(reducedMotion: true, enabled: true, pressed: true)
        #expect(reduced == SettingsChrome.Press(scale: 1, opacity: 0.7))
        let resting = SettingsChrome.press(reducedMotion: false, enabled: true, pressed: false)
        #expect(resting == SettingsChrome.Press(scale: 1, opacity: 1))
        let disabled = SettingsChrome.press(reducedMotion: false, enabled: false, pressed: true)
        #expect(disabled == SettingsChrome.Press(scale: 1, opacity: 0.45))
    }

    @Test func theWindowCloseStaysReachableBelowTheNotch() {
        #expect(NotchClosedBodyLayout.belowNotch == 6)
        let visible = CGRect(x: 0, y: 38, width: 1728, height: 1040)
        let size = CGSize(width: 1080, height: 780)
        let origin = SettingsWindowChrome.origin(size: size, visible: visible, topOffset: 0, notchBand: 6)
        #expect(origin == CGPoint(x: 324, y: 159))
        #expect(SettingsWindowChrome.closeIsReachable(
            origin: origin, windowSize: size, visible: visible, topOffset: 0, notchBand: 6))

        let lowered = SettingsWindowChrome.origin(size: size, visible: visible, topOffset: 40, notchBand: 6)
        #expect(lowered == CGPoint(x: 324, y: 139))
        #expect(SettingsWindowChrome.closeIsReachable(
            origin: lowered, windowSize: size, visible: visible, topOffset: 40, notchBand: 6))

        // Shorter than the window. Holding the window inside the visible frame puts Close above the screen.
        let short = CGRect(x: 0, y: 0, width: 1280, height: 500)
        let squeezed = SettingsWindowChrome.origin(size: size, visible: short, topOffset: 0, notchBand: 6)
        #expect(squeezed == CGPoint(x: 100, y: -298))
        #expect(SettingsWindowChrome.closeIsReachable(
            origin: squeezed, windowSize: size, visible: short, topOffset: 0, notchBand: 6))
        let pulledUp = CGPoint(x: squeezed.x, y: short.minY)
        #expect(!SettingsWindowChrome.closeIsReachable(
            origin: pulledUp, windowSize: size, visible: short, topOffset: 0, notchBand: 6))

        // Wider than the screen. Centring would park Close past the left edge.
        let narrow = CGRect(x: 0, y: 0, width: 800, height: 1200)
        let parked = SettingsWindowChrome.origin(size: size, visible: narrow, topOffset: 0, notchBand: 6)
        #expect(parked == CGPoint(x: 0, y: 201))
        #expect(SettingsWindowChrome.closeIsReachable(
            origin: parked, windowSize: size, visible: narrow, topOffset: 0, notchBand: 6))
    }

    @Test func theSidebarIdentityClearsTheTrafficLightBand() {
        #expect(SettingsWindowChrome.bandHeight == 40)
        #expect(SettingsWindowChrome.identityClearsBand(originY: SettingsWindowChrome.mascotY))
        #expect(SettingsWindowChrome.identityClearsBand(originY: SettingsWindowChrome.wordmarkY))
        #expect(SettingsWindowChrome.mascotY == 48)
        #expect(SettingsWindowChrome.wordmarkY == 51)
        #expect(!SettingsWindowChrome.mascotFrame.intersects(SettingsWindowChrome.closeFrame))
        #expect(SettingsWindowChrome.intersectsClose(CGRect(x: 0, y: 0, width: 1080, height: 780)))

        let window = CGSize(width: 1080, height: 780)
        let frames = SettingsWindowChrome.buttonFrames(in: window)
        #expect(frames.count == 3)
        #expect(frames[0] == SettingsWindowChrome.closeFrame)
        #expect(SettingsWindowChrome.yields(point: CGPoint(x: 24, y: 24), frames: frames))
        #expect(!SettingsWindowChrome.yields(point: CGPoint(x: 50, y: 72), frames: frames))
        // AppKit's origin is the bottom-left. The close button's centre is up at the top of the window.
        #expect(SettingsWindowChrome.yields(viewPoint: CGPoint(x: 24, y: 756), viewSize: window))
        #expect(!SettingsWindowChrome.yields(viewPoint: CGPoint(x: 50, y: 708), viewSize: window))
        #expect(SettingsWindowChrome.buttonFrames(in: CGSize(width: 40, height: 20)).isEmpty)
    }
}
