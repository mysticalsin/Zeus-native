import AppKit
import Testing
import ZeusCore
@testable import Zeus

/// Own-process panels only. The synthetic display does not require a physical screen.
/// Nothing is captured and nothing is sent.
@MainActor
@Suite("Composer outline overlay")
struct ComposerOutlineOverlayTests {
    @Test func theFullScreenPanelIsClickThroughAndTheHitPanelIsOnlyItsRect() {
        let controller = GuidanceOverlayController()
        let screen = GuidanceDisplay(id: 1, frame: CGRect(x: 0, y: 0, width: 800, height: 600), backingScale: 2)
        let layout = GuidanceDisplayLayout(displays: [screen])
        var store = GuidanceMarkStore()
        store.upsert(GuidanceFrameMark(
            id: "composer-frame", scope: .turn, displayID: 1,
            overlayRect: CGRect(x: 40, y: 500, width: 300, height: 44),
            cornerRadiusPt: 15, strokeWidthPt: 2, color: .composerRed,
            accessibilityLabel: ComposerOutlineFixture.frameAccessibility))
        controller.replaceTurn(with: store, policy: .passive(), screens: [screen], reduceMotion: true, announcement: nil)
        defer { controller.clearAll() }
        #expect(controller.passiveWindows.count == 1)
        #expect(controller.hitWindows.isEmpty)
        let panel = controller.passiveWindows[0]
        #expect(panel.ignoresMouseEvents)
        #expect(!panel.isOpaque)
        #expect(panel.backgroundColor?.alphaComponent == 0)
        #expect(panel.contentView?.isOpaque == false)
        #expect(!panel.canBecomeKey && !panel.canBecomeMain)
        #expect(panel.styleMask.contains(.nonactivatingPanel))
        #expect(panel.sharingType == .none)
        #expect(panel.frame == screen.frame)

        let hit = GuidanceHitTarget(id: "close", displayID: 1, overlayRect: CGRect(x: 10, y: 10, width: 44, height: 22),
                                    accessibilityLabel: "Close outline", role: .close)
        controller.replaceTurn(with: store, policy: .bounded(hits: [hit]), screens: [screen], reduceMotion: true, announcement: nil)
        #expect(controller.passiveWindows[0].ignoresMouseEvents)
        #expect(controller.hitWindows.count == 1)
        let hitPanel = controller.hitWindows[0]
        #expect(!hitPanel.ignoresMouseEvents)
        #expect(!hitPanel.canBecomeKey && !hitPanel.canBecomeMain)
        let expected = GuidanceCoordinates.convert(rect: hit.overlayRect, from: .overlay, to: .desktop,
                                                   layout: layout, context: GuidanceMapContext(displayID: 1))
        #expect(hitPanel.frame == expected)
        controller.clearAll()
        #expect(controller.passiveWindows.isEmpty && controller.hitWindows.isEmpty)
    }

    @Test func theComposerCornerRadiusMatchesTheFixtureConstant() {
        #expect(Double(Theme.cardRadius) == ComposerOutlineFixture.controlCornerRadiusPt)
    }
}
