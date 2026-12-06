import CoreGraphics
import Testing
@testable import ZeusCore

@Suite("Open island fit")
struct OpenIslandFitTests {
    private let macBook: CGFloat = 982

    @Test func anApprovalKeepsTheNotchClearAndTheCapsuleGlassHitsTheIcon() {
        let fit = OpenIslandFit.measure(screenHeight: macBook, hardwareNotch: true, home: false, hasApproval: true)
        let expectedDrop = (macBook * OpenIslandFit.fraction).rounded(.toNearestOrAwayFromZero)
        #expect(fit.drop == expectedDrop)
        #expect(fit.drop == 20)
        #expect(fit.capsuleTop == GlanceTopBar.tabRowTop + 20)
        #expect(fit.capsuleTop == 58)
        let gap = GlanceTopBar.cardTop - GlanceTopBar.tabRowTop - GlanceTopBar.tabRowHeight
        #expect(fit.pageTop - fit.capsuleTop - GlanceTopBar.tabRowHeight == gap)
        #expect(gap == 10)

        // A taller page plus the approval block is 466 pt. Adding the 20 pt drop would be 486, past the window.
        let uncapped = GlanceTopBar.bodyHeight(home: false, extra: 134) + fit.drop
        #expect(uncapped == 486)
        #expect(fit.pageShrink == 16)
        #expect(fit.pageFrameHeight == GlanceTopBar.pageHeight(home: false) - 16)
        #expect(fit.panelHeight == GlanceTopBar.windowHeight)
        #expect(fit.panelHeight < uncapped)

        let screen = CGRect(x: 0, y: 0, width: 1512, height: macBook)
        let size = CGSize(width: GlanceTopBar.panelSize(home: false).width, height: fit.panelHeight)
        let onGlass = GlanceTopBar.openShapeContains(
            CGPoint(x: screen.midX, y: screen.maxY - (fit.capsuleTop + 4)), screen: screen, size: size)
        #expect(onGlass)
        let belowTheWindow = GlanceTopBar.openShapeContains(
            CGPoint(x: screen.midX, y: screen.maxY - (GlanceTopBar.windowHeight + 8)), screen: screen, size: size)
        #expect(!belowTheWindow)
        // 480 is inside the uncapped 486 pt body and outside the fitted window.
        let oldOverflow = GlanceTopBar.openShapeContains(
            CGPoint(x: screen.midX, y: screen.maxY - 480), screen: screen, size: size)
        #expect(!oldOverflow)

        let inset = GlanceTopBar.capsuleInset
        let gap: CGFloat = 4
        let inks = [
            CGRect(x: inset.width, y: inset.height, width: 20, height: GlanceTopBar.selectedPill.height),
            CGRect(x: inset.width + 20 + gap, y: inset.height, width: 40, height: GlanceTopBar.selectedPill.height),
            CGRect(x: inset.width + 20 + gap + 40 + gap, y: inset.height, width: 20, height: GlanceTopBar.selectedPill.height),
        ]
        let first = IslandCapsuleHits.outset(index: 0, count: 3, gap: gap, horizontalInset: inset.width, verticalInset: inset.height)
        #expect(first == IslandCapsuleOutset(left: inset.width, right: gap / 2, top: inset.height, bottom: inset.height))
        let glass = CGPoint(x: inks[1].midX, y: 1)
        #expect(IslandCapsuleHits.owner(point: glass, inks: inks, gap: gap, horizontalInset: inset.width, verticalInset: inset.height) == 1)
        let nearerTheSecond = CGPoint(x: inks[0].maxX + gap / 2 + 0.5, y: inks[0].midY)
        #expect(IslandCapsuleHits.owner(point: nearerTheSecond, inks: inks, gap: gap, horizontalInset: inset.width, verticalInset: inset.height) == 1)
        let nearerTheFirst = CGPoint(x: inks[0].maxX + gap / 2 - 0.5, y: inks[0].midY)
        #expect(IslandCapsuleHits.owner(point: nearerTheFirst, inks: inks, gap: gap, horizontalInset: inset.width, verticalInset: inset.height) == 0)
        let leadingEdge = CGPoint(x: 0, y: inks[0].midY)
        #expect(IslandCapsuleHits.owner(point: leadingEdge, inks: inks, gap: gap, horizontalInset: inset.width, verticalInset: inset.height) == 0)
        let trailing = IslandCapsuleHits.hitRect(
            ink: inks[2],
            outset: IslandCapsuleHits.outset(index: 2, count: 3, gap: gap, horizontalInset: inset.width, verticalInset: inset.height))
        #expect(IslandCapsuleHits.owner(point: CGPoint(x: trailing.maxX, y: trailing.midY), inks: inks, gap: gap, horizontalInset: inset.width, verticalInset: inset.height) == 2)
        #expect(IslandCapsuleHits.owner(point: CGPoint(x: -1, y: 10), inks: inks, gap: gap, horizontalInset: inset.width, verticalInset: inset.height) == nil)
        #expect(IslandCapsuleHits.owner(point: CGPoint(x: 10, y: -1), inks: inks, gap: gap, horizontalInset: inset.width, verticalInset: inset.height) == nil)
        #expect(IslandCapsuleHits.outset(index: 4, count: 3, gap: gap, horizontalInset: 5, verticalInset: 3) == IslandCapsuleOutset(left: 0, right: 0, top: 0, bottom: 0))
    }

    @Test func aNotchlessDisplayAndHomeKeepTheMeasuredRow() {
        let plain = OpenIslandFit.measure(screenHeight: macBook, hardwareNotch: false, home: false, hasApproval: true)
        #expect(plain.drop == 0)
        #expect(plain.pageShrink == 0)
        #expect(plain.capsuleTop == GlanceTopBar.tabRowTop)
        #expect(plain.panelHeight == GlanceTopBar.bodyHeight(home: false, extra: 134))
        #expect(OpenIslandFit.measure(screenHeight: 0, hardwareNotch: true, home: false).drop == 0)
        #expect(OpenIslandFit.measure(screenHeight: .nan, hardwareNotch: true, home: false).drop == 0)
        #expect(OpenIslandFit.measure(screenHeight: -40, hardwareNotch: true, home: false).drop == 0)

        let home = OpenIslandFit.measure(screenHeight: macBook, hardwareNotch: true, home: true, hasApproval: true, homeStrip: 24)
        #expect(home.drop == 20)
        #expect(home.pageShrink == 0)
        #expect(home.pageFrameHeight == GlanceTopBar.pageHeight(home: true) + 24)
        #expect(home.panelHeight == GlanceTopBar.bodyHeight(home: true, extra: 134 + 24) + 20)
        #expect(home.panelHeight <= GlanceTopBar.windowHeight)

        let capped = OpenIslandFit.measure(screenHeight: 10_000, hardwareNotch: true, home: false)
        #expect(capped.drop == OpenIslandFit.idealDrop(screenHeight: 10_000, hardwareNotch: true))
        #expect(capped.pageShrink == 0)
        #expect(capped.panelHeight == GlanceTopBar.windowHeight)
        #expect(capped.panelHeight == GlanceTopBar.bodyHeight(home: false) + capped.drop)
    }
}
