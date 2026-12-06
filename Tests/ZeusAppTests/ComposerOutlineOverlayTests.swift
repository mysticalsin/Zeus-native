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
        #expect(panel.backgroundColor?.cgColor.alpha == 0)
        #expect(panel.contentView?.isOpaque == false)
        #expect(!panel.canBecomeKey && !panel.canBecomeMain)
        #expect(panel.styleMask.contains(.nonactivatingPanel))
        #expect(panel.sharingType == .none)
        #expect(panel.frame == screen.frame)
        #expect(panel.collectionBehavior.contains(.moveToActiveSpace))
        #expect(!panel.collectionBehavior.contains(.canJoinAllSpaces))
        #expect(panel.accessibilityHitTest(NSPoint(x: 20, y: 20)) == nil)

        controller.replaceTurn(with: store, policy: .passive(space: .allSpaces), screens: [screen], reduceMotion: true, announcement: nil)
        let parked = controller.passiveWindows[0]
        #expect(parked.collectionBehavior.contains(.canJoinAllSpaces))
        #expect(parked.collectionBehavior.contains(.stationary))
        #expect(!parked.collectionBehavior.contains(.moveToActiveSpace))
        #expect(parked.ignoresMouseEvents)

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

        let neighbor = GuidanceDisplay(id: 2, frame: CGRect(x: 800, y: 0, width: 800, height: 600), backingScale: 1)
        let spill = GuidanceHitTarget(id: "approve", displayID: 1, overlayRect: CGRect(x: 760, y: 10, width: 80, height: 22),
                                      accessibilityLabel: "Approve", role: .approve)
        controller.replaceTurn(with: store, policy: .bounded(hits: [spill]), screens: [screen, neighbor], reduceMotion: true, announcement: nil)
        #expect(controller.hitWindows.count == 1)
        #expect(controller.hitWindows[0].frame.maxX <= screen.frame.maxX)
        #expect(abs(controller.hitWindows[0].frame.width - 40) < 0.001)
        #expect(!GuidanceGeometry.overlaps(controller.hitWindows[0].frame, neighbor.frame))
        controller.clearAll()
        #expect(controller.passiveWindows.isEmpty && controller.hitWindows.isEmpty)
    }

    @Test func theComposerCornerRadiusMatchesTheFixtureConstant() {
        #expect(Double(Theme.cardRadius) == ComposerOutlineFixture.controlCornerRadiusPt)
    }
}
