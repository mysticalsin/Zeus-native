import CoreGraphics
import Testing
@testable import ZeusCore

@Suite("Open notch capsule")
struct OpenNotchCapsuleTests {
    @Test func dailyTabsSitOnTheRightAndWindowHitsOutsideTheCapsuleAreCleared() {
        let row = OpenNotchCapsule.row(primary: TopBarLayout.defaultRow, selected: .home, snapshot: false)
        #expect(row.primary == TopBarLayout.defaultRow)
        #expect(row.daily == [.today, .music, .calendar, .todo, .weather])
        #expect(row.ordered == row.primary + row.daily)
        #expect(row.primary.allSatisfy { !row.daily.contains($0) })
        #expect(row.ordered.suffix(row.daily.count) == row.daily)

        let window = CGRect(x: 0, y: 512, width: 1512, height: 470)
        let capsule = CGRect(x: 321, y: 900, width: 870, height: 34)
        let onCapsule = CGPoint(x: 400, y: 910)
        let inWindowOffCapsule = CGPoint(x: 12, y: 910)
        let outsideWindow = CGPoint(x: -8, y: 910)
        #expect(OpenNotchCapsule.accepts(onCapsule, capsule: capsule, window: window))
        #expect(!OpenNotchCapsule.accepts(inWindowOffCapsule, capsule: capsule, window: window))
        #expect(OpenNotchCapsule.clearsHitInWindow(inWindowOffCapsule, window: window, onCapsule: false))
        #expect(!OpenNotchCapsule.clearsHitInWindow(onCapsule, window: window, onCapsule: true))
        #expect(!OpenNotchCapsule.clearsHitInWindow(outsideWindow, window: window, onCapsule: false))

        let hanging = CGRect(x: 1400, y: 900, width: 200, height: 34)
        let live = OpenNotchCapsule.liveRect(capsule: hanging, window: window)
        #expect(live.maxX == window.maxX)
        #expect(live.minX == 1400)
        #expect(!OpenNotchCapsule.accepts(CGPoint(x: 1600, y: 910), capsule: hanging, window: window))
        #expect(OpenNotchCapsule.accepts(CGPoint(x: 1500, y: 910), capsule: hanging, window: window))
        #expect(OpenNotchCapsule.accepts(CGPoint(x: window.maxX, y: window.maxY), capsule: CGRect(x: 0, y: 512, width: 1512, height: 470), window: window))
    }

    @Test func aDailyTabAlreadyInTheRowIsNotRepeatedOnTheRight() {
        let primary: [TopBarTab] = [.home, .today, .chat]
        let row = OpenNotchCapsule.row(primary: primary, selected: .chat, snapshot: false)
        #expect(row.primary == primary)
        #expect(row.daily == [.music, .calendar, .todo, .weather])
        #expect(row.ordered.filter { $0 == .today }.count == 1)
    }

    @Test func snapshotsOmitTheDailySide() {
        let row = OpenNotchCapsule.row(primary: TopBarLayout.defaultRow, selected: .clipboard, snapshot: true)
        #expect(row.daily.isEmpty)
        #expect(row.primary == TopBarLayout.defaultRow)
        #expect(row.ordered == row.primary)
    }

    @Test func theSelectedTabPastTheCapStaysInThePrimaryRow() {
        let tabs = TopBarLayout.defaultRow + [.focus, .usage]
        let row = OpenNotchCapsule.row(primary: tabs, selected: .usage, snapshot: false)
        #expect(row.primary.count == GlanceTopBar.maxTabs)
        #expect(row.primary.contains(.usage))
        #expect(!row.daily.contains(.usage))
    }
}
