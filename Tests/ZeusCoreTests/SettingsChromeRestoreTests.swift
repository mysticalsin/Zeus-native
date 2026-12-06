#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import Testing
import ZeusCore

@Suite struct SettingsChromeRestoreTests {
    private let window = CGSize(width: 1080, height: 780)
    private let notchBand: CGFloat = 6

    @Test func circlesStayFullSizeBesideTheWidestEarbudReadout() {
        let width = SettingsChrome.openContentWidth
        #expect(width == 833)
        let wide = SettingsChrome.cluster(contentWidth: width, rowHeight: SettingsChrome.rowHeight,
                                          accessoryWidth: SettingsChrome.earbudWide)
        let narrow = SettingsChrome.cluster(contentWidth: width, rowHeight: SettingsChrome.rowHeight,
                                            accessoryWidth: SettingsChrome.earbudNarrow)
        let bare = SettingsChrome.cluster(contentWidth: width, rowHeight: SettingsChrome.rowHeight, accessoryWidth: 0)
        for cluster in [wide, narrow, bare] {
            #expect(SettingsChrome.controlsFit(cluster))
            #expect(cluster.hit == SettingsChrome.hit)
            for control in SettingsChrome.Control.allCases {
                #expect(cluster.frame(control).width == SettingsChrome.hit)
                #expect(cluster.frame(control).height == SettingsChrome.hit)
            }
        }
        #expect(wide.frame(.settings).maxX <= wide.frame(.close).minX)
        #expect(wide.frame(.close).maxX <= wide.frame(.more).minX)
        #expect(abs(wide.frame(.more).maxX - width) < 0.01)
        #expect(wide.frame(.settings).minY == wide.frame(.more).minY)
        #expect(SettingsChrome.reservedAccessory(SettingsChrome.earbudWide, contentWidth: width) == SettingsChrome.earbudWide)
        #expect(SettingsChrome.reservedAccessory(SettingsChrome.earbudWide, contentWidth: 200) == 0)
        let squeezed = SettingsChrome.cluster(contentWidth: 200, rowHeight: SettingsChrome.rowHeight,
                                              accessoryWidth: SettingsChrome.reservedAccessory(SettingsChrome.earbudWide, contentWidth: 200))
        #expect(squeezed.accessoryWidth == 0)
        #expect(squeezed.frame(.more).width == SettingsChrome.hit)
        #expect(SettingsChrome.Control.settings.identifier == "notch.settings")
        #expect(SettingsChrome.Control.close.identifier == "notch.close")
        #expect(SettingsChrome.Control.more.identifier == "notch.more")
    }

    @Test func glyphsShareOneOpticalRowAndTheFocusRingStaysInsideTheHit() {
        #expect(SettingsChrome.focusRingFits())
        for control in SettingsChrome.Control.allCases {
            #expect(SettingsChrome.glyphFits(control.glyph))
        }
        let row = SettingsChrome.cluster(contentWidth: SettingsChrome.openContentWidth,
                                         rowHeight: SettingsChrome.rowHeight,
                                         accessoryWidth: SettingsChrome.earbudWide)
        #expect(row.frame(.settings).minY == row.frame(.close).minY)
        #expect(row.frame(.close).minY == row.frame(.more).minY)
        let pressed = SettingsChrome.press(reducedMotion: false, enabled: true, pressed: true)
        #expect(pressed.scale == CGFloat(MotionTokens.pressScale))
        #expect(pressed.opacity == 0.7)
        let reduced = SettingsChrome.press(reducedMotion: true, enabled: true, pressed: true)
        #expect(reduced.scale == 1)
        #expect(reduced.opacity == 0.7)
        let resting = SettingsChrome.press(reducedMotion: false, enabled: true, pressed: false)
        #expect(resting.scale == 1 && resting.opacity == 1)
        let disabled = SettingsChrome.press(reducedMotion: false, enabled: false, pressed: true)
        #expect(disabled.scale == 1 && disabled.opacity == 0.45)
    }

    @Test func closeStaysBelowTheNotchOnAShortDisplay() {
        let visible = CGRect(x: 0, y: 0, width: 1440, height: 700)
        let offset: CGFloat = 24
        let origin = SettingsWindowChrome.origin(size: window, visible: visible, topOffset: offset, notchBand: notchBand)
        let clearance = SettingsWindowChrome.clearance(topOffset: offset, notchBand: notchBand)
        let safeTop = visible.maxY - clearance
        #expect(SettingsWindowChrome.closeIsReachable(origin: origin, windowSize: window, visible: visible,
                                                      topOffset: offset, notchBand: notchBand))
        let buttonTop = origin.y + window.height - SettingsWindowChrome.closeFrame.minY
        #expect(buttonTop <= safeTop + 0.01)
        // Lifting the window so its bottom stays in the frame puts Close under the notch.
        let lifted = CGPoint(x: origin.x, y: visible.minY)
        #expect(!SettingsWindowChrome.closeIsReachable(origin: lifted, windowSize: window, visible: visible,
                                                       topOffset: offset, notchBand: notchBand))
        let tall = CGRect(x: 0, y: 0, width: 1512, height: 944)
        for sample: CGFloat in [0, 8, 24] {
            let placed = SettingsWindowChrome.origin(size: window, visible: tall, topOffset: sample, notchBand: notchBand)
            let room = SettingsWindowChrome.clearance(topOffset: sample, notchBand: notchBand)
            #expect(placed.y + window.height <= tall.maxY - room + 1)
            #expect(placed.y >= tall.minY)
        }
    }

    @Test func closeStaysOnANarrowDisplayAndTheSidebarClearsTheTrafficLights() {
        let visible = CGRect(x: 0, y: 0, width: 800, height: 1200)
        let origin = SettingsWindowChrome.origin(size: window, visible: visible, topOffset: 0, notchBand: notchBand)
        #expect(origin.x == visible.minX)
        #expect(origin.x >= 0)
        #expect(SettingsWindowChrome.closeIsReachable(origin: origin, windowSize: window, visible: visible,
                                                      topOffset: 0, notchBand: notchBand))
        let centredOffScreen = visible.minX + (visible.width - window.width) / 2
        #expect(centredOffScreen < visible.minX)
        #expect(SettingsWindowChrome.identityClearsBand(originY: SettingsWindowChrome.mascotY))
        #expect(SettingsWindowChrome.identityClearsBand(originY: SettingsWindowChrome.wordmarkY))
        #expect(!SettingsWindowChrome.intersectsClose(SettingsWindowChrome.mascotFrame))
        let lights = SettingsWindowChrome.buttonFrames(in: window)
        #expect(lights.count == 3)
        #expect(lights.allSatisfy { !SettingsWindowChrome.mascotFrame.intersects($0) })
        let onClose = CGPoint(x: SettingsWindowChrome.closeFrame.midX, y: SettingsWindowChrome.closeFrame.midY)
        #expect(SettingsWindowChrome.yields(point: onClose, frames: lights, slop: 0))
        let onMascot = CGPoint(x: SettingsWindowChrome.mascotFrame.midX, y: SettingsWindowChrome.mascotFrame.midY)
        #expect(!SettingsWindowChrome.yields(point: onMascot, frames: lights, slop: SettingsWindowChrome.liveButtonSlop))
        let localClose = CGPoint(x: onClose.x, y: window.height - onClose.y)
        #expect(SettingsWindowChrome.yields(viewPoint: localClose, viewSize: window, slop: 0))
    }
}
