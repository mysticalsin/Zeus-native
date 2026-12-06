import CoreGraphics
import Testing
import ZeusCore

@Suite struct IslandCapsuleChromeTests {
    @Test func theHairlineIsOnePixelAtTwoX() {
        #expect(IslandCapsuleChrome.hairline * 2 == 1)
        #expect(IslandCapsuleChrome.symbolPoints == 12.5)
    }

    /// A 1 pt stroke drawn inside the 34 pt row left a 2 pt gap. The centered half-point hairline keeps more.
    @Test func thePillKeepsAGapInsideTheHairline() {
        #expect(GlanceTopBar.tabRowHeight == 34)
        #expect(GlanceTopBar.selectedPill.height == 28)
        #expect(GlanceTopBar.capsuleInset.height == 3)
        #expect(IslandCapsuleChrome.innerGap > 2.5)
        #expect(IslandCapsuleChrome.innerGap < GlanceTopBar.capsuleInset.height)
    }

    @Test func aSelectedDailyIconUsesTheSamePill() {
        #expect(IslandCapsuleChrome.usesSelectedPill(selected: true))
        #expect(!IslandCapsuleChrome.usesSelectedPill(selected: false))
    }

    @Test func unselectedIconsStayAtTheMeasuredWhite() {
        #expect(IslandCapsuleChrome.unselectedIcon == 0.85)
        #expect(IslandCapsuleChrome.selectedIcon == 1)
        #expect(IslandCapsuleChrome.rimTop == 0.22)
        #expect(IslandCapsuleChrome.rimBottom == 0.08)
        #expect(IslandCapsuleChrome.rimTop > IslandCapsuleChrome.rimBottom)
    }
}
