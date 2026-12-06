import Foundation
import Testing
@testable import ZeusCore

@Suite("One top-bar section")
struct TopBarSectionTests {
    private let leading = [
        "home", "tiling", "agents", "chat", "notifications", "clipboard", "shelf",
        "dictation", "teleprompter", "insomnia", "polyglot", "recordly", "scribe",
    ]

    @Test func calendarMusicTodoAndWeatherSitOnTheRight() {
        let row = TopBarSection.ordered(primary: leading, selected: "home", includeDaily: true)
        #expect(Array(row.suffix(4)) == TopBarSection.rightCluster)
        #expect(row[row.count - 5] == TopBarSection.today)
        #expect(row.first == "home")
        #expect(Set(row).count == row.count)
        let saved = leading + ["music", "todo"]
        let parked = TopBarSection.ordered(primary: saved, selected: "music", includeDaily: true)
        #expect(Array(parked.suffix(4)) == ["calendar", "music", "todo", "weather"])
        #expect(parked.filter { $0 == "music" }.count == 1)
        #expect(!parked.dropLast(4).contains("music"))
    }

    @Test func selectingMusicKeepsTheLeadingTabs() {
        let extra = leading + ["usage", "focus"]
        let row = TopBarSection.ordered(primary: extra, selected: "music", includeDaily: true)
        #expect(row.filter { !TopBarSection.rightCluster.contains($0) && $0 != "today" }.count == 14)
        #expect(row.contains("home"))
        #expect(row.contains("scribe"))
        #expect(Array(row.suffix(4)) == TopBarSection.rightCluster)
        let snapshot = TopBarSection.ordered(primary: leading, selected: "home", includeDaily: false)
        #expect(snapshot == leading)
    }

    @Test func theFirstLogosAreNotLookalikes() {
        let ids = ["home", "tiling", "agents", "calendar", "music"]
        let symbols = [
            "home": "applelogo",
            "tiling": "mac.logo",
            "agents": "applelogo",
            "calendar": "calendar",
            "music": "music.note",
        ]
        let marks = TopBarSection.marks(ids: ids, symbols: symbols)
        #expect(marks.count == ids.count)
        #expect(marks[3] == "calendar")
        #expect(marks[4] == "music.note")
        let leadingMarks = Array(marks.prefix(3))
        #expect(Set(leadingMarks).count == leadingMarks.count)
        for mark in leadingMarks {
            #expect(!TopBarSection.isLookalikeLogo(mark))
            #expect(!mark.lowercased().contains("logo"))
        }
        let distinct = TopBarSection.marks(ids: ["home", "chat"], symbols: ["home": "bolt.fill", "chat": "bubble.left.fill"])
        #expect(distinct == ["bolt.fill", "bubble.left.fill"])
    }

    @Test func iconsSpanTheFullBarWithoutDroppingAny() {
        let widths = Array(repeating: 22.0, count: 18)
        let bar = 640.0
        let placed = TopBarSection.place(widths: widths, bar: bar)
        #expect(placed.slots.count == 18)
        #expect(placed.slots.first?.x == 0)
        let last = placed.slots[placed.slots.count - 1]
        #expect(abs((last.x + last.width) - bar) < 0.001)
        #expect(placed.gap > TopBarSection.minimumGap)
        for pair in zip(placed.slots, placed.slots.dropFirst()) {
            #expect(pair.1.x + 0.001 >= pair.0.x + pair.0.width)
        }
        let crowded = TopBarSection.place(widths: Array(repeating: 16.0, count: 100), bar: 400)
        #expect(crowded.slots.count == 100)
        let tail = crowded.slots[crowded.slots.count - 1]
        #expect(abs((tail.x + tail.width) - 400) < 0.001)
        let one = TopBarSection.place(widths: [18], bar: 200)
        #expect(one.slots.count == 1)
        #expect(abs(one.slots[0].x - 91) < 0.001)
        let probe = TopBarSection.place(widths: [20, 20], bar: nil)
        #expect(probe.slots.count == 2)
        #expect(probe.gap == TopBarSection.minimumGap)
        #expect(probe.width.isFinite)
        #expect(TopBarSection.place(widths: [], bar: 100).slots.isEmpty)
        #expect(TopBarSection.place(widths: [10, 10], bar: .nan).width.isFinite)
        #expect(TopBarSection.place(widths: [10], bar: .infinity).width.isFinite)
    }

    @Test func everyIconUsesTheSameClickGrow() {
        let symbols = ["square.grid.2x2.fill", "music.note", "calendar", "checklist", "cloud.sun.fill", "gearshape", "xmark", "ellipsis"]
        let samples = [0.0, TopBarClickGrow.rise / 2, TopBarClickGrow.rise, TopBarClickGrow.rise + TopBarClickGrow.settle / 2, TopBarClickGrow.duration, TopBarClickGrow.duration + 1]
        for elapsed in samples {
            let scales = symbols.map { TopBarClickGrow.scale(symbol: $0, elapsed: elapsed, reduceMotion: false) }
            #expect(scales.allSatisfy { $0 == scales[0] })
            #expect(scales[0] >= 1)
        }
        #expect(TopBarClickGrow.scale(elapsed: 0, reduceMotion: false) == 1)
        #expect(abs(TopBarClickGrow.scale(elapsed: TopBarClickGrow.rise, reduceMotion: false) - TopBarClickGrow.peak) < 0.000_001)
        #expect(TopBarClickGrow.peak > 1)
        #expect(TopBarClickGrow.scale(elapsed: TopBarClickGrow.duration, reduceMotion: false) == 1)
        #expect(TopBarClickGrow.scale(elapsed: TopBarClickGrow.rise, reduceMotion: true) == 1)
        #expect(TopBarClickGrow.scale(elapsed: -1, reduceMotion: false) == 1)
        #expect(TopBarClickGrow.scale(elapsed: .nan, reduceMotion: false) == 1)
        let midway = TopBarClickGrow.scale(elapsed: TopBarClickGrow.rise / 2, reduceMotion: false)
        #expect(midway > 1 && midway < TopBarClickGrow.peak)
    }

    @Test func musicAndTheLastFourUseHomesGrayPill() {
        let row = TopBarSection.ordered(primary: leading, selected: "home", includeDaily: true)
        let lastFour = Array(row.suffix(4))
        #expect(lastFour == ["calendar", "music", "todo", "weather"])
        #expect(TopBarSection.sharesHomeGray(id: "home", row: row))
        #expect(TopBarSection.sharesHomeGray(id: "music", row: row))
        for id in lastFour {
            #expect(TopBarSection.sharesHomeGray(id: id, row: row))
            #expect(TopBarSection.usesHomeGrayPill(id: id, selected: id, row: row))
            #expect(!TopBarSection.showsTitle(id: id, selected: id))
        }
        #expect(TopBarSection.usesHomeGrayPill(id: "home", selected: "home", row: row))
        #expect(TopBarSection.showsTitle(id: "home", selected: "home"))
        #expect(TopBarSection.usesHomeGrayPill(id: "music", selected: "music", row: row))
        #expect(TopBarSection.isHomePill(red: TopBarSection.homePillRed, green: TopBarSection.homePillGreen, blue: TopBarSection.homePillBlue))
        #expect(!TopBarSection.isHomePill(red: 1, green: 1, blue: 1))
        #expect(!TopBarSection.usesHomeGrayPill(id: "music", selected: "home", row: row))
        #expect(TopBarSection.showsTitle(id: "chat", selected: "chat"))
    }
}

@Suite("Home bar below the notch")
struct HomeBarPlacementTests {
    private struct Screen {
        var name: String
        var height: Double
        var notch: Double
    }

    /// 16-inch panel pixels and native height used only to derive a housing for modes that were not measured.
    private static let sixteenNotchPixels = 64.0
    private static let sixteenNativeHeight = 2234.0

    private static func sixteen(_ name: String, _ height: Double, notch: Double? = nil) -> Screen {
        Screen(name: name, height: height, notch: notch ?? sixteenNotchPixels * height / sixteenNativeHeight)
    }

    private static let screens: [Screen] = [
        Screen(name: "16-inch More Space, measured", height: 1329, notch: 38),
        sixteen("16-inch default", 1117),
        sixteen("16-inch 1728 x 1080", 1080),
        sixteen("16-inch 2056 x 1285", 1285),
        sixteen("16-inch 1496 x 967", 967),
        sixteen("16-inch 1496 x 935", 935),
        sixteen("16-inch 1312 x 848", 848),
        sixteen("16-inch 1312 x 820", 820),
        sixteen("16-inch 1280 x 800", 800),
        sixteen("16-inch 1168 x 755", 755),
        sixteen("16-inch 1168 x 730", 730),
        sixteen("16-inch 960 x 600", 600),
        Screen(name: "14-inch default, measured", height: 982, notch: 32),
        Screen(name: "housing taller than the Glance row", height: 982, notch: 44),
        Screen(name: "external 1920 x 1080", height: 1080, notch: 0),
        Screen(name: "external 2560 x 1440", height: 1440, notch: 0),
    ]

    @Test func theHomeBarSitsAboutTwoPercentUnderTheNotch() {
        for screen in Self.screens {
            let drop = HomeBarPlacement.drop(screenHeight: screen.height, notchHeight: screen.notch)
            let top = HomeBarPlacement.top(screenHeight: screen.height, notchHeight: screen.notch)
            let room = HomeBarPlacement.windowHeight - HomeBarPlacement.tallBody
            #expect(drop <= room + 0.001, "\(screen.name): the page leaves the notch window")
            let fitted = HomeBarPlacement.fitted(drop: drop, home: false, occupied: 0)
            #expect(fitted == drop, "\(screen.name): an empty tall page keeps the full drop")
            if screen.notch <= 0 {
                #expect(drop == 0 && top == HomeBarPlacement.tabRowTop, "\(screen.name): a display without a housing keeps the Glance row")
                continue
            }
            let anchor = max(screen.notch, HomeBarPlacement.tabRowTop)
            let gap = top - anchor
            #expect(abs(gap / screen.height - HomeBarPlacement.dropFraction) < 0.000_001,
                    "\(screen.name): the bar is \(gap) pt under the housing, not about 2% of \(screen.height)")
            #expect(top >= screen.notch, "\(screen.name): the housing still covers the Home bar")
        }
    }

    @Test func aMissingScreenDoesNotMoveTheHomeBar() {
        #expect(HomeBarPlacement.drop(screenHeight: 0, notchHeight: 38) == 0)
        #expect(HomeBarPlacement.drop(screenHeight: 1117, notchHeight: 0) == 0)
        #expect(HomeBarPlacement.drop(screenHeight: -100, notchHeight: 38) == 0)
        #expect(HomeBarPlacement.drop(screenHeight: .nan, notchHeight: 38) == 0)
        #expect(HomeBarPlacement.drop(screenHeight: 1117, notchHeight: .infinity) == 0)
        #expect(HomeBarPlacement.top(screenHeight: .nan, notchHeight: .nan) == HomeBarPlacement.tabRowTop)
        #expect(HomeBarPlacement.fitted(drop: .nan, home: true, occupied: 0) == 0)
        #expect(HomeBarPlacement.fitted(drop: 20, home: true, occupied: .infinity) == 0)
        let enormous = HomeBarPlacement.drop(screenHeight: 20_000, notchHeight: 38)
        #expect(enormous == HomeBarPlacement.windowHeight - HomeBarPlacement.tallBody)
        let wanted = HomeBarPlacement.drop(screenHeight: 1329, notchHeight: 38)
        let fitted = HomeBarPlacement.fitted(drop: wanted, home: false, occupied: 126 + 8)
        #expect(HomeBarPlacement.tallBody + 126 + 8 + fitted <= HomeBarPlacement.windowHeight)
        #expect(fitted < wanted)
        #expect(HomeBarPlacement.fitted(drop: wanted, home: true, occupied: 126 + 8) == wanted)
    }
}
