import CoreGraphics
import Testing
@testable import ZeusCore

@Suite("Open panel fit")
struct OpenPanelFitTests {
    private func approvalExtra() -> CGFloat { OpenCapsuleClearance.approvalStack(hasApproval: true, extra: 0) }

    @Test func theOpenCapsuleDropsTwoPercentBelowAHardwareNotch() {
        let macBook: CGFloat = 982
        let fit = OpenCapsuleClearance.fit(home: false, homeStrip: 0, approvalExtra: 0, screenHeight: macBook, hardwareNotch: true)
        let expected = (macBook * OpenCapsuleClearance.fraction).rounded(.toNearestOrAwayFromZero)
        #expect(fit.drop == expected)
        #expect(abs(Double(fit.drop / macBook) - 0.02) < 0.001)
        #expect(fit.pageShrink == 0)
        #expect(OpenCapsuleClearance.rawDrop(screenHeight: 1000, hardwareNotch: true) == 20)
        #expect(OpenCapsuleClearance.rawDrop(screenHeight: 1117, hardwareNotch: true) == 22)

        let row = OpenCapsuleClearance.tabRowTop(drop: fit.drop)
        #expect(row == GlanceTopBar.tabRowTop + fit.drop)
        #expect(row == 58, "a 982 pt MacBook moves Home from y 38 to y 58")
        let cards = OpenCapsuleClearance.cardTop(drop: fit.drop)
        #expect(cards >= row + GlanceTopBar.tabRowHeight)
        #expect(cards - row - GlanceTopBar.tabRowHeight == GlanceTopBar.cardTop - GlanceTopBar.tabRowTop - GlanceTopBar.tabRowHeight)
        #expect(fit.panelHeight == GlanceTopBar.bodyHeight(home: false) + fit.drop)
        #expect(fit.panelHeight <= GlanceTopBar.windowHeight)

        let home = OpenCapsuleClearance.fit(home: true, homeStrip: 0, approvalExtra: 0, screenHeight: macBook, hardwareNotch: true)
        #expect(home.drop == fit.drop, "Home drops with the capsule")
        #expect(home.pageShrink == 0)
    }

    @Test func anApprovalStillFitsTheNotchWindow() {
        let macBook: CGFloat = 982
        let extra = approvalExtra()
        #expect(extra == 134)
        let bare = GlanceTopBar.bodyHeight(home: false, extra: extra)
        let drop = OpenCapsuleClearance.rawDrop(screenHeight: macBook, hardwareNotch: true)
        #expect(bare + drop > GlanceTopBar.windowHeight, "the old stack plus the drop left the window")
        let fit = OpenCapsuleClearance.fit(home: false, homeStrip: 0, approvalExtra: extra, screenHeight: macBook, hardwareNotch: true)
        #expect(fit.drop == drop, "the approval does not put Home back under the notch")
        #expect(fit.pageShrink == bare + drop - GlanceTopBar.windowHeight)
        #expect(fit.panelHeight == GlanceTopBar.windowHeight)
        #expect(fit.panelHeight <= GlanceTopBar.windowHeight)

        let home = OpenCapsuleClearance.fit(home: true, homeStrip: 40, approvalExtra: extra, screenHeight: macBook, hardwareNotch: true)
        #expect(home.drop == drop)
        #expect(home.panelHeight <= GlanceTopBar.windowHeight)

        let huge = OpenCapsuleClearance.fit(home: false, homeStrip: 0, approvalExtra: extra, screenHeight: 10_000, hardwareNotch: true)
        #expect(huge.panelHeight <= GlanceTopBar.windowHeight)
        #expect(huge.drop > 0)
        #expect(huge.pageShrink >= 0)
        #expect(huge.pageShrink <= GlanceTopBar.pageHeight(home: false))
    }

    @Test func aNotchlessDisplayAndAMissingHeightDoNotDropTheCapsule() {
        let flush = OpenCapsuleClearance.fit(home: false, homeStrip: 0, approvalExtra: 0, screenHeight: 982, hardwareNotch: false)
        #expect(flush.drop == 0)
        #expect(flush.pageShrink == 0)
        #expect(flush.panelHeight == GlanceTopBar.bodyHeight(home: false))
        #expect(OpenCapsuleClearance.rawDrop(screenHeight: 0, hardwareNotch: true) == 0)
        #expect(OpenCapsuleClearance.rawDrop(screenHeight: .nan, hardwareNotch: true) == 0)
        #expect(OpenCapsuleClearance.rawDrop(screenHeight: -40, hardwareNotch: true) == 0)
        #expect(!OpenCapsuleClearance.isHardware(.pill))
        #expect(OpenCapsuleClearance.isHardware(.hardware(CGSize(width: 200, height: 38))))
        let shape = DrawnNotchShape(width: 180, height: 32, offset: 0)
        #expect(!OpenCapsuleClearance.isHardware(.drawn(shape)))
        let drawn = OpenCapsuleClearance.fit(home: true, homeStrip: 0, approvalExtra: 0, screenHeight: 982, hardwareNotch: false)
        #expect(drawn.drop == 0)
        #expect(OpenCapsuleClearance.tabRowTop(drop: 0) == GlanceTopBar.tabRowTop)
    }

    @Test func musicAndTheLastFourUseHomesGrayedSelection() {
        let daily: Set<TopBarTab> = [.today, .music, .calendar, .todo, .weather]
        #expect(Set(SelectedPanelSurface.dailyPages) == daily)
        let lastFour: Set<TopBarTab> = [.today, .calendar, .todo, .weather]
        #expect(lastFour.isSubset(of: daily))
        #expect(daily.contains(.music))
        for tab in TopBarTab.allCases {
            #expect(SelectedPanelSurface.wrapsPage(tab) == daily.contains(tab))
            #expect(SelectedPanelSurface.usesHomeGray(tab) == (tab == .home || daily.contains(tab)))
        }
        #expect(SelectedPanelSurface.usesHomeGray(.home))
        #expect(!SelectedPanelSurface.wrapsPage(.home), "Home's cards already draw the surface")
        #expect(!SelectedPanelSurface.clipsPage, "the daily page is not clipped a second time")
        #expect(SelectedPanelSurface.insetHorizontal == 15)
        #expect(SelectedPanelSurface.insetVertical == 13)
        #expect(SelectedPanelSurface.cornerRadius == GlanceTopBar.cardRadius)
        for tab in [TopBarTab.focus, .chat, .clipboard, .agents, .shelf, .notifications] {
            #expect(!SelectedPanelSurface.wrapsPage(tab))
            #expect(!SelectedPanelSurface.usesHomeGray(tab))
        }
    }
}
