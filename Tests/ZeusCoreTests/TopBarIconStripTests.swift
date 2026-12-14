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

    @Test func dailyTabsStayOnTheSameStripAsThePrimaryLogos() {
        let tabs = standardTabs()
        #expect(tabs.first == .home)
        #expect(tabs[1] == .music)
        #expect(tabs.last == .weather)
        #expect(tabs.contains(.today) && tabs.contains(.music) && tabs.contains(.calendar) && tabs.contains(.todo))
        #expect(tabs.filter { $0 == .music }.count == 1, "Music is not drawn twice")
        #expect(tabs.filter { $0 == .todo }.count == 1, "To-do is not drawn twice")
        let already = TopBarIconStripLayout.orderedTabs(primary: [.home, .todo, .chat], daily: TopBarIconStripLayout.dailyOrder)
        #expect(already.filter { $0 == .todo }.count == 1)
        #expect(already.contains(.weather))
    }

    @Test func iconsSpanTheOpenBarWithEqualGapsPastTheOldCluster() {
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
        // Distribution does not resize the logos; only the gaps grow.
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
        #expect(probe == compact)
        #expect(flexible.width.isInfinite)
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

    @Test func theLastIconGrowsWithTheSameSpringAsTheFirst() {
        let count = standardTabs().count
        let first = TopBarIconMotionPlan.plan(index: 0, count: count, reduceMotion: false)
        let middle = TopBarIconMotionPlan.plan(index: count / 2, count: count, reduceMotion: false)
        let last = TopBarIconMotionPlan.plan(index: count - 1, count: count, reduceMotion: false)
        #expect(first == middle)
        #expect(first == last)
        #expect(last.participates && last.animates)
        #expect(last.spring == MotionTokens.panelResize)
        #expect(last.pressScale == MotionTokens.pressScale)
        #expect(Double(TopBarIconMotionPlan.emphasisScale) > 1)
        let reduced = TopBarIconMotionPlan.plan(index: count - 1, count: count, reduceMotion: true)
        #expect(reduced.participates)
        #expect(!reduced.animates)
        #expect(reduced.pressScale == 1)
        #expect(!TopBarIconMotionPlan.plan(index: count, count: count, reduceMotion: false).participates)
        // Every index is in the plan. There is no prefix.
        let participants = (0..<count).filter { TopBarIconMotionPlan.plan(index: $0, count: count, reduceMotion: false).animates }
        #expect(participants.count == count)
    }
}
