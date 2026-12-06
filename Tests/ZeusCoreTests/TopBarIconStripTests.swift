import CoreGraphics
import Testing
@testable import ZeusCore

@Suite("Top bar icon strip")
struct TopBarIconStripTests {
    private func standardTabs() -> [TopBarTab] {
        TopBarIconStripLayout.orderedTabs(primary: TopBarLayout.defaultRow, daily: TopBarIconStripLayout.dailyOrder)
    }

    private func slots(_ tabs: [TopBarTab], selected: TopBarTab, counts: Set<TopBarTab> = []) -> [CGFloat] {
        tabs.map { tab in
            let count: CGFloat = counts.contains(tab) ? 26 : 0
            return TopBarIconStripLayout.slotWidth(selected: tab == selected, title: tab.title, countWidth: count)
        }
    }

    @Test func calendarMusicTodoAndWeatherTrailTheStrip() {
        let tabs = standardTabs()
        #expect(tabs.first == .home)
        #expect(Array(tabs.suffix(4)) == TopBarIconStripLayout.rightCluster)
        #expect(TopBarIconStripLayout.rightCluster == [.calendar, .music, .todo, .weather])
        let today = tabs.firstIndex(of: .today)
        let calendar = tabs.firstIndex(of: .calendar)
        #expect(today != nil && calendar != nil && today! + 1 == calendar!)
        #expect(tabs.filter { $0 == .todo }.count == 1, "To-do is not drawn twice")
        #expect(tabs.filter { $0 == .music }.count == 1)

        let pulled = TopBarIconStripLayout.orderedTabs(
            primary: [.home, .calendar, .chat, .music],
            daily: [.todo, .weather])
        #expect(pulled == [.home, .chat, .calendar, .music, .todo, .weather])

        let already = TopBarIconStripLayout.orderedTabs(primary: [.home, .todo, .chat], daily: TopBarIconStripLayout.dailyOrder)
        #expect(already.filter { $0 == .todo }.count == 1)
        #expect(Array(already.suffix(4)) == TopBarIconStripLayout.rightCluster)
    }

    @Test func iconsSpanTheOpenBarWithEqualGaps() {
        let tabs = standardTabs()
        let widths = slots(tabs, selected: .today)
        let inner = TopBarHeaderChromeMetrics.resolve(hasDailyTabs: true, hasEarbuds: false)
            .stripInnerWidth(contentWidth: TopBarHeaderChromeMetrics.openContentWidth)
        let placed = TopBarIconStripLayout.distribute(slotWidths: widths, proposed: inner)
        #expect(placed.origins.count == tabs.count)
        #expect(Double(placed.origins.first ?? -1) == 0)
        let trailing = (placed.origins.last ?? 0) + (placed.slotWidths.last ?? 0)
        #expect(abs(Double(trailing - inner)) < 0.01, "the last icon ends on the capsule's trailing edge")
        #expect(placed.gap > TopBarIconStripLayout.clusteredGap)
        #expect(Double(placed.gap) >= 8, "open bar gap was \(placed.gap), still a cluster")
        for index in 0..<(placed.origins.count - 1) {
            let gap = placed.origins[index + 1] - placed.origins[index] - placed.slotWidths[index]
            #expect(abs(Double(gap - placed.gap)) < 0.01)
        }
        #expect(placed.slotWidths == widths)
        let hits = placed.hitSlots
        #expect(hits.count == tabs.count)
        #expect(Double(hits[0].origin) == 0)
        #expect(abs(Double(hits[hits.count - 1].origin + hits[hits.count - 1].width) - Double(inner)) < 0.01)
        var covered: CGFloat = 0
        for hit in hits { covered += hit.width }
        #expect(abs(Double(covered) - Double(inner)) < 0.01, "hit slots tile the bar with no clipped tail")
    }

    @Test func earbudsLeaveRoomAndTheIconsStillSeparate() {
        let widths = slots(standardTabs(), selected: .clipboard, counts: [.notifications, .clipboard, .shelf])
        let inner = TopBarHeaderChromeMetrics.resolve(hasDailyTabs: true, hasEarbuds: true)
            .stripInnerWidth(contentWidth: TopBarHeaderChromeMetrics.openContentWidth)
        let placed = TopBarIconStripLayout.distribute(slotWidths: widths, proposed: inner)
        let trailing = (placed.origins.last ?? 0) + (placed.slotWidths.last ?? 0)
        #expect(abs(Double(trailing - placed.width)) < 0.01)
        #expect(placed.gap > TopBarIconStripLayout.clusteredGap)
        #expect(placed.width == inner)
    }

    @Test func aFittingProbeStaysCompactAndATightBarKeepsTheLastIconInside() {
        let widths = slots(standardTabs(), selected: .clipboard, counts: [.notifications, .clipboard, .shelf])
        let compact = TopBarIconStripLayout.distribute(slotWidths: widths, proposed: nil)
        let probe = TopBarIconStripLayout.distribute(slotWidths: widths, proposed: 10_000)
        let flexible = TopBarIconStripLayout.distribute(slotWidths: widths, proposed: .infinity)
        let missing = TopBarIconStripLayout.distribute(slotWidths: widths, proposed: .nan)
        #expect(probe == compact)
        #expect(flexible == compact, "a non-finite width stays compact and keeps an origin for every icon")
        #expect(missing == compact)
        #expect(flexible.origins.count == widths.count)
        #expect(compact.gap == TopBarIconStripLayout.minimumGap)
        let chrome = TopBarHeaderChromeMetrics.resolve(hasDailyTabs: true, hasEarbuds: true)
        let content = TopBarHeaderChromeMetrics.openContentWidth
        let trailing = content - chrome.stripWidth(contentWidth: content)
        let header = compact.width + 2 * GlanceTopBar.capsuleInset.width + trailing
        #expect(header <= content)

        let tight = TopBarIconStripLayout.distribute(slotWidths: [120, 120, 120], proposed: 180)
        #expect(Double(tight.width) == 180)
        let end = (tight.origins.last ?? 0) + (tight.slotWidths.last ?? 0)
        #expect(abs(Double(end) - 180) < 0.01, "the scaled last icon is not clipped past the bar")
        #expect(tight.slotWidths.allSatisfy { abs(Double($0) - 60) < 0.01 })
    }

    @Test func everyIconGrowsOnClickByTheSameAmount() {
        let tabs = standardTabs()
        let count = tabs.count
        let first = TopBarIconMotionPlan.plan(index: 0, count: count, reduceMotion: false)
        let middle = TopBarIconMotionPlan.plan(index: count / 2, count: count, reduceMotion: false)
        let last = TopBarIconMotionPlan.plan(index: count - 1, count: count, reduceMotion: false)
        #expect(first == middle)
        #expect(first == last)
        #expect(last.participates && last.animates)
        #expect(last.spring == MotionTokens.panelResize)
        #expect(last.clickGrow == TopBarIconMotionPlan.clickGrow)
        #expect(Double(last.clickGrow) > 1, "the click grows")
        #expect(last.clickGrow != CGFloat(MotionTokens.pressScale), "the strip does not use the 2% press shrink")
        for tab in TopBarIconStripLayout.rightCluster + [.today, .music] {
            let index = tabs.firstIndex(of: tab)
            #expect(index != nil)
            let plan = TopBarIconMotionPlan.plan(index: index ?? -1, count: count, reduceMotion: false)
            #expect(plan == first, "\(tab.rawValue) uses a different click")
        }
        let reduced = TopBarIconMotionPlan.plan(index: count - 1, count: count, reduceMotion: true)
        #expect(reduced.participates)
        #expect(!reduced.animates)
        #expect(reduced.clickGrow == 1)
        #expect(!TopBarIconMotionPlan.plan(index: count, count: count, reduceMotion: false).participates)
        let participants = (0..<count).filter { TopBarIconMotionPlan.plan(index: $0, count: count, reduceMotion: false).animates }
        #expect(participants.count == count)
    }

    @Test func theStripUsesSystemSymbolsNotLookalikeLogos() {
        #expect(TopBarIconMarks.rendering == "monochrome")
        #expect(TopBarIconMarks.isLookalike("applelogo"))
        #expect(TopBarIconMarks.isLookalike("AppLogo"))
        #expect(TopBarIconMarks.isLookalike("music.note.logo"))
        #expect(!TopBarIconMarks.isLookalike("circle"))
        for tab in TopBarTab.allCases {
            let drawn = TopBarIconMarks.symbol(for: tab)
            #expect(!TopBarIconMarks.isLookalike(drawn))
            #expect(drawn == tab.symbol, "\(tab.rawValue) would be replaced, so the saved symbol is a lookalike logo")
            #expect(!drawn.isEmpty)
        }
        #expect(TopBarIconMarks.symbol(for: .music) == "music.note")
        #expect(TopBarIconMarks.symbol(for: .calendar) == "calendar")
        #expect(TopBarIconMarks.symbol(for: .todo) == "checklist")
        #expect(TopBarIconMarks.symbol(for: .weather) == "cloud.sun.fill")
    }

    @Test func todaySitsImmediatelyBeforeCalendarAndTheLastIconGrowsInward() {
        let saved = TopBarIconStripLayout.orderedTabs(
            primary: [.home, .today, .chat, .calendar, .agents],
            daily: [.music, .todo, .weather])
        #expect(saved == [.home, .chat, .agents, .today, .calendar, .music, .todo, .weather])
        let today = saved.firstIndex(of: .today)
        let calendar = saved.firstIndex(of: .calendar)
        #expect(today != nil && calendar != nil && today! + 1 == calendar!)

        let absent = TopBarIconStripLayout.orderedTabs(primary: [.home, .chat], daily: [.calendar, .weather])
        #expect(absent == [.home, .chat, .calendar, .weather])
        #expect(!absent.contains(.today), "Today is not invented when neither list has it")

        let count = saved.count
        #expect(TopBarIconMotionPlan.growAnchor(index: 0, count: count) == .leading)
        #expect(TopBarIconMotionPlan.growAnchor(index: count - 1, count: count) == .trailing)
        #expect(TopBarIconMotionPlan.growAnchor(index: count / 2, count: count) == .center)
        #expect(TopBarIconMotionPlan.growAnchor(index: 0, count: 1) == .center)
        #expect(TopBarIconMotionPlan.growAnchor(index: -1, count: count) == .center)
        #expect(TopBarIconMotionPlan.growAnchor(index: count, count: count) == .center)

        #expect(TopBarIconMotionPlan.scale(pressed: false, hovered: false, reduceMotion: false) == 1)
        #expect(TopBarIconMotionPlan.scale(pressed: true, hovered: false, reduceMotion: false) == TopBarIconMotionPlan.clickGrow)
        #expect(TopBarIconMotionPlan.scale(pressed: false, hovered: true, reduceMotion: false) == TopBarIconMotionPlan.clickGrow)
        #expect(TopBarIconMotionPlan.scale(pressed: true, hovered: true, reduceMotion: true) == 1)
        let last = count - 1
        #expect(TopBarIconMotionPlan.plan(index: 0, count: count, reduceMotion: false).clickGrow
                == TopBarIconMotionPlan.plan(index: last, count: count, reduceMotion: false).clickGrow)
    }
}
