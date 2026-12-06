import CoreGraphics
import Testing
@testable import ZeusCore

/// The Home bar has to clear the camera housing on every published point size, and the open capsule's
/// hit rectangle has to sit inside the notch window. Notch heights are the inputs the placement rule
/// is given. The 16-inch "about 64 panel pixels" figure is a derivation from a measured 38 pt housing
/// at 1329 pt (64 * height / 2234), and the 14-inch 1512 x 982 housing of 32 pt is a published
/// measurement. This test does not remeasure a panel, and it is not a laid-out window or device proof.
@Suite("Home bar below the notch")
struct HomeBarPlacementTests {
    /// 16-inch panel pixels and native height used only to derive a housing for modes that were not measured.
    private static let sixteenNotchPixels: CGFloat = 64
    private static let sixteenNativeHeight: CGFloat = 2234

    private struct Screen {
        var name: String
        var width: CGFloat
        var height: CGFloat
        var notch: CGFloat
    }

    private static func sixteen(_ name: String, _ width: CGFloat, _ height: CGFloat, notch: CGFloat? = nil) -> Screen {
        Screen(name: name, width: width, height: height, notch: notch ?? sixteenNotchPixels * height / sixteenNativeHeight)
    }

    /// Point sizes from the measured 16-inch mode list, the measured 14-inch default, a housing taller
    /// than the Glance row, and displays with no housing.
    private static let screens: [Screen] = [
        Screen(name: "16-inch More Space, measured", width: 2056, height: 1329, notch: 38),
        sixteen("16-inch default", 1728, 1117),
        sixteen("16-inch 1728 x 1080", 1728, 1080),
        sixteen("16-inch 2056 x 1285", 2056, 1285),
        sixteen("16-inch 1496 x 967", 1496, 967),
        sixteen("16-inch 1496 x 935", 1496, 935),
        sixteen("16-inch 1312 x 848", 1312, 848),
        sixteen("16-inch 1312 x 820", 1312, 820),
        sixteen("16-inch 1280 x 800", 1280, 800),
        sixteen("16-inch 1168 x 755", 1168, 755),
        sixteen("16-inch 1168 x 730", 1168, 730),
        sixteen("16-inch 960 x 600", 960, 600),
        Screen(name: "14-inch default, measured", width: 1512, height: 982, notch: 32),
        Screen(name: "housing taller than the Glance row", width: 1512, height: 982, notch: 44),
        Screen(name: "external 1920 x 1080", width: 1920, height: 1080, notch: 0),
        Screen(name: "external 2560 x 1440", width: 2560, height: 1440, notch: 0),
        Screen(name: "external 1440 x 900", width: 1440, height: 900, notch: 0),
        Screen(name: "external 1280 x 800", width: 1280, height: 800, notch: 0),
    ]

    @Test func theHomeBarClearsTheHousingByAboutTwoPercentOnEveryScreen() {
        for screen in Self.screens {
            let drop = HomeBarPlacement.drop(screenHeight: screen.height, notchHeight: screen.notch)
            let top = HomeBarPlacement.top(screenHeight: screen.height, notchHeight: screen.notch)
            let room = GlanceTopBar.windowHeight - GlanceTopBar.bodyHeight(home: false)
            #expect(drop <= room + 0.001, "\(screen.name): the page leaves the notch window")
            #expect(GlanceTopBar.bodyHeight(home: false, extra: drop) <= GlanceTopBar.windowHeight)
            let fitted = HomeBarPlacement.fitted(drop: drop, home: false, occupied: 0)
            #expect(fitted == drop, "\(screen.name): an empty tall page keeps the full drop")
            let frame = CGRect(x: 0, y: 0, width: screen.width, height: screen.height)
            let panel = GlanceTopBar.panelSize(home: true, extra: drop)
            #expect(HomeBarPlacement.capsuleHitsInsideWindow(centre: frame, windowScreen: frame, drop: drop),
                    "\(screen.name): the open capsule's hits leave the notch window")
            #expect(HomeBarPlacement.capsuleClearsHousing(centre: frame, notchHeight: screen.notch, drop: drop),
                    "\(screen.name): the housing still covers the capsule hits")
            #expect(HomeBarPlacement.capsuleShapeTakesTheHits(centre: frame, drop: drop, panelSize: panel),
                    "\(screen.name): the open shape does not take the capsule hits")
            if screen.notch <= 0 {
                #expect(drop == 0 && top == GlanceTopBar.tabRowTop, "\(screen.name): a display without a housing keeps the Glance row")
                continue
            }
            let anchor = max(screen.notch, GlanceTopBar.tabRowTop)
            let gap = top - anchor
            #expect(abs(gap / screen.height - HomeBarPlacement.dropFraction) < 0.000_001,
                    "\(screen.name): the bar is \(gap) pt under the housing, not about 2% of \(screen.height)")
            #expect(top >= screen.notch, "\(screen.name): the housing still covers the Home bar")
            #expect(top + GlanceTopBar.tabRowHeight > screen.notch)
        }
    }

    @Test func theMeasuredMenuBarDoesNotCoverTheHomeBar() {
        // A measured 2056 x 1329 mode: housing 38 pt, menu bar 39 pt.
        let top = HomeBarPlacement.top(screenHeight: 1329, notchHeight: 38)
        #expect(top >= 39)
        #expect(abs(top - (38 + 1329 * HomeBarPlacement.dropFraction)) < 0.001)
    }

    @Test func aMissingOrBrokenScreenDoesNotMoveTheBar() {
        #expect(HomeBarPlacement.drop(screenHeight: 0, notchHeight: 38) == 0)
        #expect(HomeBarPlacement.drop(screenHeight: 1117, notchHeight: 0) == 0)
        #expect(HomeBarPlacement.drop(screenHeight: -100, notchHeight: 38) == 0)
        #expect(HomeBarPlacement.drop(screenHeight: 1117, notchHeight: -4) == 0)
        #expect(HomeBarPlacement.drop(screenHeight: .nan, notchHeight: 38) == 0)
        #expect(HomeBarPlacement.drop(screenHeight: 1117, notchHeight: .infinity) == 0)
        #expect(HomeBarPlacement.top(screenHeight: .nan, notchHeight: .nan) == GlanceTopBar.tabRowTop)
        #expect(HomeBarPlacement.fitted(drop: .nan, home: true, occupied: 0) == 0)
        #expect(HomeBarPlacement.fitted(drop: 20, home: true, occupied: .infinity) == 0)
        let broken = CGRect(x: 0, y: 0, width: .nan, height: 1329)
        #expect(!HomeBarPlacement.capsuleHitsInsideWindow(centre: broken, windowScreen: broken, drop: 20))
        #expect(!HomeBarPlacement.capsuleClearsHousing(centre: broken, notchHeight: .nan, drop: 20))
        #expect(!HomeBarPlacement.capsuleShapeTakesTheHits(centre: broken, drop: .nan, panelSize: CGSize(width: 100, height: 100)))
    }

    @Test func anEnormousScreenStaysInsideTheWindowAndStillClearsTheHousing() {
        let drop = HomeBarPlacement.drop(screenHeight: 20_000, notchHeight: 38)
        let room = GlanceTopBar.windowHeight - GlanceTopBar.bodyHeight(home: false)
        #expect(drop == room)
        #expect(HomeBarPlacement.top(screenHeight: 20_000, notchHeight: 38) >= 38)
        #expect(drop < 20_000 * HomeBarPlacement.dropFraction)
        // A raw 2% drop on this screen pushes the capsule's bottom past the 470 pt window.
        let rawBottom = GlanceTopBar.tabRowTop + 20_000 * HomeBarPlacement.dropFraction + GlanceTopBar.tabRowHeight
        #expect(rawBottom > GlanceTopBar.windowHeight)
        let frame = CGRect(x: 0, y: 0, width: 20_000, height: 20_000)
        #expect(HomeBarPlacement.capsuleHitsInsideWindow(centre: frame, windowScreen: frame, drop: drop))
        #expect(!HomeBarPlacement.capsuleHitsInsideWindow(centre: frame, windowScreen: frame,
                                                          drop: 20_000 * HomeBarPlacement.dropFraction))
        #expect(HomeBarPlacement.capsuleClearsHousing(centre: frame, notchHeight: 38, drop: drop))
        let panel = GlanceTopBar.panelSize(home: false, extra: drop)
        #expect(panel.height <= GlanceTopBar.windowHeight)
        #expect(HomeBarPlacement.capsuleShapeTakesTheHits(centre: frame, drop: drop, panelSize: panel))
    }

    @Test func anApprovalCardKeepsThePageInsideTheWindow() {
        let wanted = HomeBarPlacement.drop(screenHeight: 1329, notchHeight: 38)
        let occupied: CGFloat = 126 + 8
        let fitted = HomeBarPlacement.fitted(drop: wanted, home: false, occupied: occupied)
        let height = GlanceTopBar.bodyHeight(home: false, extra: occupied + fitted)
        #expect(height <= GlanceTopBar.windowHeight)
        #expect(fitted < wanted)
        #expect(fitted >= 0)
        let home = HomeBarPlacement.fitted(drop: wanted, home: true, occupied: occupied)
        #expect(home == wanted, "Home is short enough to keep the full drop beside a plain approval")
        #expect(GlanceTopBar.bodyHeight(home: true, extra: occupied + home) <= GlanceTopBar.windowHeight)
        let frame = CGRect(x: 0, y: 0, width: 2056, height: 1329)
        let panel = GlanceTopBar.panelSize(home: false, extra: occupied + fitted)
        #expect(panel.height <= GlanceTopBar.windowHeight)
        #expect(HomeBarPlacement.capsuleHitsInsideWindow(centre: frame, windowScreen: frame, drop: fitted))
        #expect(HomeBarPlacement.capsuleShapeTakesTheHits(centre: frame, drop: fitted, panelSize: panel))
    }

    /// A display whose origin is not (0, 0) still keeps the capsule inside that display's window,
    /// clear of its housing, and inside the open shape.
    @Test func theOpenCapsuleHitsSitInsideTheWindow() {
        let placements: [(String, CGRect, CGFloat)] = [
            ("16-inch More Space", CGRect(x: 0, y: 0, width: 2056, height: 1329), 38),
            ("14-inch default", CGRect(x: 0, y: 0, width: 1512, height: 982), 32),
            ("second display", CGRect(x: 2056, y: -180, width: 1920, height: 1080), 0),
            ("shifted notched", CGRect(x: -400, y: 200, width: 1728, height: 1117), 32),
        ]
        for (name, frame, notch) in placements {
            let drop = HomeBarPlacement.fitted(
                drop: HomeBarPlacement.drop(screenHeight: frame.height, notchHeight: notch),
                home: true, occupied: 0)
            let panel = GlanceTopBar.panelSize(home: true, extra: drop)
            #expect(HomeBarPlacement.capsuleHitsInsideWindow(centre: frame, windowScreen: frame, drop: drop),
                    "\(name): capsule hits leave the window")
            #expect(HomeBarPlacement.capsuleClearsHousing(centre: frame, notchHeight: notch, drop: drop),
                    "\(name): the housing covers the capsule hits")
            #expect(HomeBarPlacement.capsuleShapeTakesTheHits(centre: frame, drop: drop, panelSize: panel),
                    "\(name): the open shape misses the capsule")
            #expect(panel.height <= GlanceTopBar.windowHeight, "\(name): the panel is taller than the window")
        }
    }
}
