import CoreGraphics
import Testing
@testable import ZeusCore

@Suite("Open panel fit")
struct OpenPanelFitTests {
    @Test func theOpenCapsuleDropsTwoPercentBelowAHardwareNotch() {
        let macBook: CGFloat = 982
        let drop = OpenCapsuleClearance.drop(screenHeight: macBook, hardwareNotch: true)
        let expected = (macBook * OpenCapsuleClearance.fraction).rounded(.toNearestOrAwayFromZero)
        #expect(drop == expected)
        #expect(abs(Double(drop / macBook) - 0.02) < 0.001)
        #expect(OpenCapsuleClearance.drop(screenHeight: 1000, hardwareNotch: true) == 20)
        #expect(OpenCapsuleClearance.drop(screenHeight: 1117, hardwareNotch: true) == 22)

        let row = OpenCapsuleClearance.tabRowTop(screenHeight: macBook, hardwareNotch: true)
        #expect(row == GlanceTopBar.tabRowTop + drop)
        #expect(row > GlanceTopBar.tabRowTop, "the capsule stays on the measured row and runs under the notch")
        let cards = OpenCapsuleClearance.cardTop(screenHeight: macBook, hardwareNotch: true)
        #expect(cards >= row + GlanceTopBar.tabRowHeight, "the page overlaps the lowered capsule")
        #expect(cards - row - GlanceTopBar.tabRowHeight == GlanceTopBar.cardTop - GlanceTopBar.tabRowTop - GlanceTopBar.tabRowHeight)
        #expect(GlanceTopBar.bodyHeight(home: false) + drop <= GlanceTopBar.windowHeight)

        let capped = OpenCapsuleClearance.drop(screenHeight: 10_000, hardwareNotch: true)
        #expect(capped == OpenCapsuleClearance.room)
        #expect(GlanceTopBar.bodyHeight(home: false) + capped <= GlanceTopBar.windowHeight)

        let withApproval = OpenCapsuleClearance.drop(screenHeight: macBook, hardwareNotch: true, reservedHeight: GlanceTopBar.windowHeight)
        #expect(withApproval == 0, "drop yields when an approval fills the window height")
    }

    @Test func aNotchlessDisplayAndAMissingHeightDoNotDropTheCapsule() {
        #expect(OpenCapsuleClearance.drop(screenHeight: 982, hardwareNotch: false) == 0)
        #expect(OpenCapsuleClearance.drop(screenHeight: 0, hardwareNotch: true) == 0)
        #expect(OpenCapsuleClearance.drop(screenHeight: .nan, hardwareNotch: true) == 0)
        #expect(OpenCapsuleClearance.drop(screenHeight: -40, hardwareNotch: true) == 0)
        #expect(OpenCapsuleClearance.drop(screenHeight: 982, footprint: .pill) == 0)
        #expect(OpenCapsuleClearance.drop(screenHeight: 982, footprint: .hardware(CGSize(width: 200, height: 38))) == 20)
        let shape = DrawnNotchShape(width: 180, height: 32, offset: 0)
        #expect(OpenCapsuleClearance.drop(screenHeight: 982, footprint: .drawn(shape)) == 0)
        #expect(OpenCapsuleClearance.tabRowTop(screenHeight: 982, hardwareNotch: false) == GlanceTopBar.tabRowTop)
    }

    @Test func musicAndTheTrailingDailyPagesUseHomesGrayedPanel() {
        let daily: Set<TopBarTab> = [.today, .music, .calendar, .todo, .weather]
        #expect(Set(SelectedPanelSurface.dailyPages) == daily)
        let strip = TopBarIconStripLayout.orderedTabs(primary: TopBarLayout.defaultRow, daily: TopBarIconStripLayout.dailyOrder)
        for tab in TopBarTab.allCases {
            #expect(!SelectedPanelSurface.wrapsPage(tab), "pages render without an unpadded outer wrapper that clips controls")
            #expect(SelectedPanelSurface.usesHomeGray(tab) == (tab == .home || daily.contains(tab)))
        }
        // Home and all five trailing daily tabs render in the same StripIconButton pill with identical selection width/motion rules.
        for tab in [TopBarTab.home] + SelectedPanelSurface.dailyPages {
            let index = strip.firstIndex(of: tab)
            #expect(index != nil, "\(tab.rawValue) must be present on the unified strip")
            #expect(TopBarIconStripLayout.slotWidth(selected: true, title: tab.title) == GlanceTopBar.selectedPillWidth(title: tab.title))
            if let index {
                let motion = TopBarIconMotionPlan.plan(index: index, count: strip.count, reduceMotion: false)
                #expect(motion.participates && motion.animates)
            }
        }
        for tab in [TopBarTab.focus, .chat, .clipboard, .agents, .shelf, .notifications] {
            #expect(!SelectedPanelSurface.usesHomeGray(tab))
        }
    }

    @Test func anApprovalShrinksThePageBeforeYieldingTheNotchDropAndStaysInsideTheWindow() {
        let macBook: CGFloat = 982
        let tallWithApproval = OpenCapsuleClearance.measure(
            screenHeight: macBook, hardwareNotch: true, home: false, hasApproval: true)
        #expect(tallWithApproval.drop == 20)
        #expect(tallWithApproval.pageShrink > 0)
        #expect(tallWithApproval.pageFrameHeight >= OpenCapsuleClearance.minimumPageFrame)
        #expect(tallWithApproval.panelHeight <= GlanceTopBar.windowHeight)
        #expect(tallWithApproval.capsuleTop == GlanceTopBar.tabRowTop + tallWithApproval.drop)
        #expect(tallWithApproval.pageTop == GlanceTopBar.cardTop + tallWithApproval.drop)

        let hugeApproval = OpenCapsuleClearance.measure(
            screenHeight: macBook, hardwareNotch: true, home: false, hasApproval: true, approvalDetail: 120)
        #expect(hugeApproval.panelHeight <= GlanceTopBar.windowHeight)
        #expect(hugeApproval.pageFrameHeight == OpenCapsuleClearance.minimumPageFrame)

        let home = OpenCapsuleClearance.measure(
            screenHeight: macBook, hardwareNotch: true, home: true, hasApproval: true, homeStrip: 24)
        #expect(home.drop == 20)
        #expect(home.pageShrink == 0)
        #expect(home.pageFrameHeight == GlanceTopBar.pageHeight(home: true) + 24)
        #expect(home.panelHeight <= GlanceTopBar.windowHeight)

        let plain = OpenCapsuleClearance.measure(
            screenHeight: macBook, hardwareNotch: false, home: false, hasApproval: true)
        #expect(plain.drop == 0)
        #expect(plain.pageShrink == 0)
        #expect(plain.panelHeight <= GlanceTopBar.windowHeight)
    }
}
