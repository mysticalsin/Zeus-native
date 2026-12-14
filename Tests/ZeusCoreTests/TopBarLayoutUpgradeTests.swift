import Foundation
import Testing
@testable import ZeusCore

@Suite struct TopBarLayoutUpgradeTests {
    /// A layout saved by an older build must still show tabs added since (no saved-layout trap).
    @Test func newTabsAppearInOldSavedLayouts() {
        let old = #"["home","agents","music"]"#
        let layout = TopBarLayout.decode(old, known: nil)
        #expect(layout.tabs == TopBarLayout.standard.tabs)
    }

    @Test func tabsTheUserTurnedOffStayOff() {
        var layout = TopBarLayout.standard
        layout.toggle(.music)
        let saved = layout.encoded()
        let known = TopBarLayout.knownEncoded()
        #expect(TopBarLayout.decode(saved, known: known) == layout)
    }
}

@Suite struct TenTabRowTests {
    @Test func defaultRowIsFourteenWithMusicSecondTilingThirdAgentsFourthAndScribeLast() {
        // Music sits second right after Home; To-do stays among the daily quick tabs.
        #expect(TopBarLayout.defaultRow.count == 14)
        #expect(!TopBarLayout.defaultRow.contains(.todo))
        #expect(TopBarLayout.defaultRow[0] == .home)
        #expect(TopBarLayout.defaultRow[1] == .music)
        #expect(TopBarLayout.defaultRow[2] == .tiling)
        #expect(TopBarLayout.defaultRow[3] == .agents)
        #expect(TopBarLayout.defaultRow.last == .scribe)
        let recordly = TopBarLayout.defaultRow.firstIndex(of: .recordly)
        let scribe = TopBarLayout.defaultRow.firstIndex(of: .scribe)
        #expect(recordly != nil && scribe != nil && recordly! < scribe!)
        // Polyglot sits twelfth (index 11) once Music is second and To-do is off the primary row.
        #expect(TopBarLayout.defaultRow[11] == .polyglot)
        #expect(TopBarTab.polyglot.title == "Polyglot")
        #expect(TopBarTab.polyglot.symbol == "globe")
        #expect(TopBarTab.scribe.title == "Scribe")
        #expect(TopBarTab.scribe.symbol == "waveform.and.mic")
        #expect(TopBarTab.tiling.symbol == "macwindow.on.rectangle")
        #expect(TopBarTab.home.symbol == "square.grid.2x2.fill")
        #expect(TopBarTab.todo.symbol == "checklist")
        #expect(TopBarTab.reminders.symbol == "list.bullet.rectangle")
        #expect(TopBarLayout.standard.tabs.prefix(14).elementsEqual(TopBarLayout.defaultRow))
        #expect(!TopBarLayout.standard.contains(.todo))
        #expect(GlanceTopBar.maxTabs == 14)
    }

    @Test func dailyTodoUpgradeRemovesTodoFromPrimaryRowAndMusicSecondPromotesMusic() {
        let withTodoOnLeft = TopBarLayout(tabs: [
            .home, .tiling, .agents, .chat, .notifications, .clipboard, .shelf, .todo, .dictation,
            .teleprompter, .insomnia, .polyglot, .recordly, .scribe, .reminders, .today, .music,
        ])
        let upgraded = withTodoOnLeft.upgradedToDailyTodoRow()
        #expect(upgraded.tabs == TopBarLayout.defaultRow)
        #expect(!upgraded.contains(.todo))
        #expect(upgraded.tabs[1] == .music)
        #expect(!GlanceTabRow.visible(upgraded.tabs, selected: .home).contains(.todo))
        #expect(upgraded.upgradedToDailyTodoRow() == upgraded)

        // Existing install where dailyTodo had previously removed Music promotes Music to slot 2 once.
        let withoutMusic = TopBarLayout(tabs: [
            .home, .tiling, .agents, .chat, .notifications, .clipboard, .shelf, .dictation,
            .teleprompter, .insomnia, .polyglot, .recordly, .scribe,
        ])
        let promoted = withoutMusic.upgradedToMusicSecondRow()
        #expect(promoted.tabs == TopBarLayout.defaultRow)
        #expect(promoted.tabs[1] == .music)
        #expect(promoted.upgradedToMusicSecondRow() == promoted)
    }

    @Test func agentsUpgradePutsAgentsAfterHomeOnce() {
        // The saved twelve-tab row with Agents listed past the visible end (it showed only while selected).
        let saved = TopBarLayout(tabs: [.home, .chat, .notifications, .clipboard, .shelf, .todo, .dictation, .teleprompter,
                                        .insomnia, .polyglot, .recordly, .scribe, .reminders, .today, .agents, .music])
        let upgraded = saved.upgradedToAgentsRow()
        // This saved row has no Tiling tab, so the leading tabs are the default row without it.
        let withoutTiling = TopBarLayout.defaultRow.filter { $0 != .tiling }
        #expect(Array(upgraded.tabs.prefix(withoutTiling.count)) == withoutTiling)
        #expect(GlanceTabRow.visible(upgraded.tabs, selected: .home).contains(.agents))
        // A layout without Agents gets it; one that already has it in front is unchanged.
        let custom = TopBarLayout(tabs: [.home, .chat])
        #expect(custom.upgradedToAgentsRow().tabs == [.home, .agents, .chat])
        #expect(upgraded.upgradedToAgentsRow() == upgraded)
    }

    @Test func recordlyLayoutUpgradesToScribeOnce() {
        let eleven = TopBarLayout(tabs: TopBarLayout.glanceSeven + [.teleprompter, .insomnia, .polyglot, .recordly, .reminders, .usage])
        let upgraded = eleven.upgradedToScribeRow()
        // defaultRowOrdered parks To-do after the primary row (To-do is a daily-quick tab now).
        #expect(upgraded.tabs == [
            .home, .chat, .notifications, .clipboard, .shelf, .dictation,
            .teleprompter, .insomnia, .polyglot, .recordly, .scribe, .todo, .reminders, .usage,
        ])
        // Running it again changes nothing.
        #expect(upgraded.upgradedToScribeRow() == upgraded)
    }

    @Test func scribeUpgradeKeepsCustomHiddenLayouts() {
        // A tab turned off (Clipboard, Shelf) stays off; Scribe is appended and ordered after Recordly.
        let custom = TopBarLayout(tabs: [.home, .recordly, .chat])
        #expect(custom.upgradedToScribeRow().tabs == [.home, .chat, .recordly, .scribe])
        #expect(!custom.upgradedToScribeRow().contains(.clipboard))
        #expect(!custom.upgradedToScribeRow().contains(.shelf))
    }

    @Test func scribeUpgradeKeepsTheSelectedTabVisible() {
        // Usage sits past the 14-tab primary row; selecting it still forces it into the visible capsule.
        let layout = TopBarLayout(tabs: TopBarLayout.defaultRow + [.usage]).upgradedToScribeRow()
        let visible = GlanceTabRow.visible(layout.tabs, selected: TopBarTab.usage)
        #expect(visible.count == GlanceTopBar.maxTabs)
        #expect(visible.contains(.usage))
        #expect(GlanceTabRow.visible(layout.tabs, selected: TopBarTab.scribe).contains(.scribe))
    }

    @Test func tenTabLayoutUpgradesToRecordlyOnce() {
        let ten = TopBarLayout(tabs: TopBarLayout.glanceSeven + [.teleprompter, .insomnia, .polyglot, .reminders, .usage])
        let upgraded = ten.upgradedToRecordlyRow()
        #expect(upgraded.tabs == [
            .home, .chat, .notifications, .clipboard, .shelf, .dictation,
            .teleprompter, .insomnia, .polyglot, .recordly, .todo, .reminders, .usage,
        ])
        // Running it again changes nothing.
        #expect(upgraded.upgradedToRecordlyRow() == upgraded)
    }

    @Test func recordlyUpgradeKeepsCustomHiddenLayouts() {
        // A tab turned off (Clipboard, Shelf) stays off; Recordly is appended and ordered after Polyglot.
        let custom = TopBarLayout(tabs: [.home, .polyglot, .chat])
        #expect(custom.upgradedToRecordlyRow().tabs == [.home, .chat, .polyglot, .recordly])
        #expect(!custom.upgradedToRecordlyRow().contains(.clipboard))
        #expect(!custom.upgradedToRecordlyRow().contains(.shelf))
    }

    @Test func recordlyUpgradeKeepsTheSelectedTabVisible() {
        let layout = TopBarLayout(tabs: TopBarLayout.defaultRow + [.usage]).upgradedToRecordlyRow()
        let visible = GlanceTabRow.visible(layout.tabs, selected: TopBarTab.usage)
        #expect(visible.count == GlanceTopBar.maxTabs)
        #expect(visible.contains(.usage))
        #expect(GlanceTabRow.visible(layout.tabs, selected: TopBarTab.recordly).contains(.recordly))
    }

    @Test func nineTabLayoutUpgradesOnce() {
        let nine = TopBarLayout(tabs: TopBarLayout.glanceSeven + [.teleprompter, .insomnia, .reminders, .usage])
        let upgraded = nine.upgradedToTenTabRow()
        #expect(upgraded.tabs == [
            .home, .chat, .notifications, .clipboard, .shelf, .dictation,
            .teleprompter, .insomnia, .polyglot, .todo, .reminders, .usage,
        ])
        // Running it again changes nothing.
        #expect(upgraded.upgradedToTenTabRow() == upgraded)
        // Tabs turned off stay off.
        let custom = TopBarLayout(tabs: [.home, .shelf, .insomnia])
        #expect(custom.upgradedToTenTabRow().tabs == [.home, .shelf, .insomnia, .polyglot])
    }

    @Test func polyglotAppearsInLayoutsSavedBeforeIt() {
        let knownBefore = TopBarTab.allCases.filter { $0 != .polyglot }.map(\.rawValue)
        let known = String(decoding: try! JSONEncoder().encode(knownBefore), as: UTF8.self)
        let layout = TopBarLayout.decode(#"["home","chat"]"#, known: known)
        #expect(layout.contains(.polyglot))
    }

    @Test func fourteenTabsFitTheRoom() {
        // Worst case: the longest selected label ("Teleprompter" is "Prompter"; Polyglot and Recordly are 8 letters) and three counts.
        let widest = TopBarLayout.defaultRow.map { GlanceTopBar.selectedPillWidth(title: $0.title, countWidth: 26) }.max() ?? 0
        let worst = GlanceTopBar.capsuleWidth(tabs: 14, countsExtra: 3 * 26 + widest - GlanceTopBar.selectedPill.width)
        #expect(worst < GlanceTopBar.rowRoom)
        // Plain case: no counts, Home selected (14 tabs are 652 pt wide); the bound is the real row room.
        #expect(GlanceTopBar.capsuleWidth(tabs: 14) < GlanceTopBar.rowRoom)
    }
}
