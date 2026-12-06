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
        for tab in TopBarTab.allCases {
            #expect(SelectedPanelSurface.wrapsPage(tab) == daily.contains(tab))
            #expect(SelectedPanelSurface.usesHomeGray(tab) == (tab == .home || daily.contains(tab)))
        }
        #expect(SelectedPanelSurface.usesHomeGray(.home))
        #expect(!SelectedPanelSurface.wrapsPage(.home), "Home's cards already draw the surface")
        for tab in [TopBarTab.focus, .chat, .clipboard, .agents, .shelf, .notifications] {
            #expect(!SelectedPanelSurface.wrapsPage(tab))
            #expect(!SelectedPanelSurface.usesHomeGray(tab))
        }
    }
}
