import CoreGraphics
import Testing
@testable import ZeusCore

@Suite("Top bar header chrome")
struct TopBarHeaderChromeTests {
    /// The open body minus the tab-row insets. Same numbers as `GlanceTopBar`.
    private var contentWidth: CGFloat {
        GlanceTopBar.bodyWidth - GlanceTopBar.tabRowInset - GlanceTopBar.rowTrailing
    }

    @Test func settingsAndCloseStayInsideTheOpenNotch() {
        let open = TopBarHeaderChrome.placement(
            contentWidth: contentWidth, button: GlanceTopBar.moreSize, buttonSpacing: 6, clusterGap: 6, accessoryWidth: 0)
        #expect(TopBarHeaderChrome.controlsFit(open, minimumHit: 30))
        #expect(open.origin(.settings) < open.origin(.close))
        #expect(open.origin(.close) < open.origin(.more))
        #expect(open.origin(.more) + open.button == contentWidth)
        #expect(TopBarHeaderChrome.Control.settings.symbol == "gearshape")
        #expect(TopBarHeaderChrome.Control.close.symbol == "xmark")
        #expect(TopBarHeaderChrome.Control.settings.identifier == "notch.settings")
        #expect(TopBarHeaderChrome.Control.close.identifier == "notch.close")
        #expect(TopBarHeaderChrome.Control.settings.command == .openSettings)
        #expect(TopBarHeaderChrome.Control.close.command == .closePanel)
        #expect(TopBarHeaderChrome.Control.allCases.map(\.rawValue) == ["settings", "close", "more"])

        // Earbud readout at its widest, and the tighter circles used when the row is crowded.
        let crowded = TopBarHeaderChrome.placement(
            contentWidth: contentWidth, button: 28, buttonSpacing: 4, clusterGap: 4, accessoryWidth: 148)
        #expect(TopBarHeaderChrome.controlsFit(crowded, minimumHit: 28))
        #expect(crowded.capsuleMaxWidth > 200)
        #expect(crowded.origin(.settings) >= crowded.capsuleMaxWidth)
    }

    @Test func settingsWindowCloseStaysBelowTheNotch() {
        let visible = CGRect(x: 0, y: 38, width: 1728, height: 1040)
        let size = CGSize(width: 1080, height: 780)
        let origin = SettingsWindowPlacement.origin(size: size, visible: visible, topOffset: 0, notchBand: 6)
        #expect(origin == CGPoint(x: 324, y: 159))
        #expect(SettingsWindowPlacement.closeIsBelowNotch(origin: origin, height: size.height, visible: visible, topOffset: 0, notchBand: 6))

        let lowered = SettingsWindowPlacement.origin(size: size, visible: visible, topOffset: 40, notchBand: 6)
        #expect(SettingsWindowPlacement.closeIsBelowNotch(origin: lowered, height: size.height, visible: visible, topOffset: 40, notchBand: 6))
        let loweredClearance = SettingsWindowPlacement.clearance(topOffset: 40, notchBand: 6)
        #expect(lowered.y + size.height <= visible.maxY - loweredClearance + 0.01)

        // Shorter than the window: the close button stays on the safe line instead of sliding under the notch.
        let short = CGRect(x: 0, y: 0, width: 1280, height: 500)
        let squeezed = SettingsWindowPlacement.origin(size: size, visible: short, topOffset: 0, notchBand: 6)
        #expect(SettingsWindowPlacement.closeIsBelowNotch(origin: squeezed, height: size.height, visible: short, topOffset: 0, notchBand: 6))
        let safeTop = short.maxY - SettingsWindowPlacement.clearance(topOffset: 0, notchBand: 6)
        #expect(abs(Double(squeezed.y + size.height - safeTop)) < 0.01)
    }
}
