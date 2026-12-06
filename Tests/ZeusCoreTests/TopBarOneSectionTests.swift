import CoreGraphics
import Foundation
import Testing
@testable import ZeusCore

/// Spacing, click-grow, gray selection, and the Home drop under a notch.
/// These lock the layout numbers. They do not draw the notch and they are not a tip-exact pass.
@Suite("Top bar one section")
struct TopBarOneSectionTests {
    @Test func equalGapsFillARealBarAndTheLastIconEndsOnTheTrailingEdge() {
        let placed = TopBarOneSection.distribute(slotWidths: [40, 40, 40], proposed: 600)
        #expect(placed.origins.count == 3)
        #expect(placed.slotWidths == [40, 40, 40])
        #expect(abs(Double(placed.gap) - 240) < 0.001)
        #expect(placed.origins == [0, 280, 560])
        #expect(placed.span.upperBound == 600)
        #expect(placed.width == 600)
    }

    @Test func anUnconstrainedOrNonFiniteWidthStaysCompactAndStillPlacesEveryIcon() {
        let slots: [CGFloat] = [19, 82, 19]
        let proposals: [CGFloat?] = [nil, .infinity, -.infinity, .nan, GlanceTopBar.bodyWidth + 1]
        for proposed in proposals {
            let placed = TopBarOneSection.distribute(slotWidths: slots, proposed: proposed)
            #expect(placed.origins.count == slots.count)
            #expect(placed.gap == TopBarOneSection.minimumGap)
            #expect(placed.origins == [0, 21, 105])
            #expect(placed.span.upperBound == placed.width)
        }
        let tight = TopBarOneSection.distribute(slotWidths: [40, 40], proposed: 30)
        #expect(tight.origins.count == 2)
        #expect(tight.gap == 0)
        #expect(abs(Double(tight.span.upperBound) - 30) < 0.001)
        let empty = TopBarOneSection.distribute(slotWidths: [], proposed: 400)
        #expect(empty.origins.isEmpty)
        #expect(empty.width == 0)
    }

    @Test func aClickGrowsToOnePointZeroEightAndReduceMotionStaysAtOne() {
        #expect(TopBarClickGrow.scale(pressed: true, reduceMotion: false) == 1.08)
        #expect(TopBarClickGrow.scale(pressed: false, reduceMotion: false) == 1)
        #expect(TopBarClickGrow.scale(pressed: true, reduceMotion: true) == 1)
        #expect(TopBarClickGrow.amount == 1.08)
        #expect(TopBarClickGrow.amount != CGFloat(MotionTokens.pressScale))
    }

    @Test func theFirstIconGrowsInwardAndTheLastGrowsBackIntoTheCapsule() {
        #expect(TopBarGrowAnchor.forIndex(0, count: 5) == .leading)
        #expect(TopBarGrowAnchor.forIndex(4, count: 5) == .trailing)
        #expect(TopBarGrowAnchor.forIndex(2, count: 5) == .center)
        #expect(TopBarGrowAnchor.forIndex(0, count: 1) == .center)
        #expect(TopBarGrowAnchor.forIndex(-1, count: 5) == .center)
        #expect(TopBarGrowAnchor.leading.unitX == 0)
        #expect(TopBarGrowAnchor.trailing.unitX == 1)
        #expect(TopBarGrowAnchor.center.unitX == 0.5)
    }

    @Test func musicAndTheDailyPagesUseTheGraySelection() {
        #expect(abs(TopBarGraySelection.red - 53.0 / 255) < 0.0001)
        #expect(abs(TopBarGraySelection.green - 53.0 / 255) < 0.0001)
        #expect(abs(TopBarGraySelection.blue - 55.0 / 255) < 0.0001)
        #expect(TopBarGraySelection.dailyPages == [.today, .music, .calendar, .todo, .weather])
        for tab in TopBarGraySelection.dailyPages {
            #expect(TopBarGraySelection.usesGrayPill(tab))
            #expect(TopBarGraySelection.showsPageWash(tab))
        }
        #expect(TopBarGraySelection.usesGrayPill(.home))
        #expect(!TopBarGraySelection.showsPageWash(.home))
        #expect(TopBarGraySelection.usesGrayPill(.notifications))
        #expect(!TopBarGraySelection.showsPageWash(.notifications))
    }

    @Test func aHardwareNotchDropsHomeByAboutTwoPercentAndThePanelStaysInTheWindow() {
        let home = HomeUnderNotch.fit(home: true, homeStrip: 0, approvalExtra: 0, screenHeight: 982, notchCoversTop: true)
        #expect(home.drop == 20)
        #expect(home.pageShrink == 0)
        #expect(home.tabRowTop == 58)
        #expect(home.tabRowTop > 38)
        #expect(home.cardTop - home.tabRowTop - GlanceTopBar.tabRowHeight == GlanceTopBar.cardTop - GlanceTopBar.tabRowTop - GlanceTopBar.tabRowHeight)
        #expect(home.panelHeight == 230)
        #expect(home.panelHeight <= GlanceTopBar.windowHeight)

        let crowded = HomeUnderNotch.fit(home: false, homeStrip: 0, approvalExtra: 134, screenHeight: 982, notchCoversTop: true)
        #expect(crowded.drop == 20)
        #expect(crowded.pageShrink == 16)
        #expect(crowded.panelHeight == GlanceTopBar.windowHeight)
        #expect(crowded.tabRowTop == GlanceTopBar.tabRowTop + crowded.drop)
    }

    @Test func aMissingHeightOrAPillStaysFlushWithTheMeasuredRow() {
        let pill = HomeUnderNotch.fit(home: true, homeStrip: 0, approvalExtra: 0, screenHeight: 982, notchCoversTop: false)
        #expect(pill.drop == 0)
        #expect(pill.tabRowTop == GlanceTopBar.tabRowTop)
        #expect(pill.panelHeight == GlanceTopBar.bodyHeight(home: true))
        for height in [CGFloat.zero, -20, .infinity, .nan] {
            let fit = HomeUnderNotch.fit(home: true, homeStrip: 12, approvalExtra: 0, screenHeight: height, notchCoversTop: true)
            #expect(fit.drop == 0)
            #expect(fit.pageShrink == 0)
            #expect(fit.panelHeight == GlanceTopBar.bodyHeight(home: true, extra: 12))
        }
        #expect(HomeUnderNotch.notchCoversTop(.hardware(CGSize(width: 220, height: 38))))
        #expect(HomeUnderNotch.notchCoversTop(.drawn(DrawnNotchShape(width: 180, height: 32, offset: 0))))
        #expect(!HomeUnderNotch.notchCoversTop(.pill))
    }
}
