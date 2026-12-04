import Testing
@testable import ZeusCore

@Suite("Menu bar app switcher")
struct MenuBarAppSwitcherTests {
    private func app(_ name: String, id: String, visible: Bool = true, front: Bool = false) -> MenuBarAppRecord {
        MenuBarAppRecord(id: id, name: name, visible: visible, front: front)
    }

    @Test func aMissingChoiceStaysOff() {
        #expect(MenuBarAppSwitcher.storageKey == "appSwitcher.menuBar")
        #expect(MenuBarAppSwitcherChoice.resolved(stored: nil) == .off)
        #expect(!MenuBarAppSwitcherChoice.resolved(stored: nil).enabled)
        #expect(MenuBarAppSwitcherChoice.resolved(stored: true).enabled)
        #expect(!MenuBarAppSwitcherChoice.resolved(stored: false).enabled)
        #expect(MenuBarAppSwitcher.showFrontAppTitle == "Show front app")
        #expect(StartupService.menuBarAppSwitcher.rawValue == "menuBarAppSwitcher")
    }

    @Test func theReadoutUsesTheExistingStatusItem() {
        #expect(MenuBarAppSwitcher.usesExistingStatusItem)
        #expect(MenuBarAppSwitcher.effect(of: .left) == .openZeusPanel)
        #expect(MenuBarAppSwitcher.effect(of: .right) == .showMenu)
    }

    @Test func noFrontAppIsQuiet() {
        let readout = MenuBarAppSwitcherReadout.make(apps: [
            app("Notes", id: "bundle:com.example.notes"),
            app("Ghost", id: "", front: true),
        ], enabled: true)
        #expect(readout.iconOnly)
        #expect(readout.title == "")
        #expect(readout.accessibilityLabel == "ZEUS")
        #expect(readout.rows.map(\.bringForward) == ["bundle:com.example.notes"])
        #expect(readout.rows.map(\.title) == ["Notes"])
        #expect(!readout.rows[0].front)
    }

    @Test func aBlankFrontNameIsQuiet() {
        let readout = MenuBarAppSwitcherReadout.make(apps: [
            app(" \n\t\u{00A0} ", id: "bundle:com.example.blank", front: true),
            app("Music", id: "bundle:com.example.music"),
        ], enabled: true)
        #expect(readout.iconOnly)
        #expect(readout.title == "")
        #expect(readout.accessibilityLabel == "ZEUS")
        #expect(readout.rows.map(\.title) == ["Music"])
    }

    @Test func theFrontAppIsTheIcon() {
        let readout = MenuBarAppSwitcherReadout.make(apps: [
            app("Notes", id: "bundle:com.example.notes"),
            app("  Safari\n", id: "bundle:com.example.safari", front: true),
        ], enabled: true)
        #expect(readout.title == "Safari")
        #expect(!readout.iconOnly)
        #expect(readout.accessibilityLabel == "ZEUS, front app, Safari")
        #expect(readout.rows.map(\.title) == ["Safari", "Notes"])
        #expect(readout.rows.map(\.front) == [true, false])
        #expect(readout.rows.map(\.bringForward) == ["bundle:com.example.safari", "bundle:com.example.notes"])
        #expect(readout.rows[0].accessibilityLabel == "Safari, front")
        #expect(readout.rows[1].accessibilityLabel == "Bring Notes forward")
        #expect(readout.rows.allSatisfy { $0.enabled })
    }

    @Test func aLongNameIsShortOnTheIconAndWholeForVoiceOver() {
        let exact = String(repeating: "a", count: MenuBarAppSwitcher.titleLimit)
        let exactReadout = MenuBarAppSwitcherReadout.make(apps: [
            app(exact, id: "bundle:com.example.exact", front: true),
        ], enabled: true)
        #expect(exactReadout.title == exact)
        #expect(exactReadout.rows[0].title == exact)

        let long = String(repeating: "b", count: MenuBarAppSwitcher.rowLimit + 4)
        let readout = MenuBarAppSwitcherReadout.make(apps: [
            app(long, id: "bundle:com.example.long", front: true),
        ], enabled: true)
        #expect(readout.title == String(repeating: "b", count: MenuBarAppSwitcher.titleLimit - 1) + "\u{2026}")
        #expect(readout.title.count == MenuBarAppSwitcher.titleLimit)
        #expect(readout.rows[0].title == String(repeating: "b", count: MenuBarAppSwitcher.rowLimit - 1) + "\u{2026}")
        #expect(readout.rows[0].bringForward == "bundle:com.example.long")
        #expect(readout.accessibilityLabel == "ZEUS, front app, \(long)")
        #expect(readout.rows[0].accessibilityLabel == "\(long), front")
    }

    @Test func visibleAppsAreListedWithTheFrontOneFirst() {
        let readout = MenuBarAppSwitcherReadout.make(apps: [
            app("Notes", id: "bundle:com.example.notes"),
            app("Safari", id: "bundle:com.example.safari", front: true),
            app("music", id: "bundle:com.example.music"),
            app("Gamma", id: "bundle:com.example.gamma2"),
            app("gamma", id: "bundle:com.example.gamma1"),
            app("Hidden Helper", id: "bundle:com.example.hidden", visible: false),
        ], enabled: true)
        #expect(readout.title == "Safari")
        #expect(readout.rows.map(\.title) == ["Safari", "gamma", "Gamma", "music", "Notes"])
        #expect(readout.rows.map(\.id) == [
            "bundle:com.example.safari",
            "bundle:com.example.gamma1",
            "bundle:com.example.gamma2",
            "bundle:com.example.music",
            "bundle:com.example.notes",
        ])
        #expect(readout.rows.map(\.front) == [true, false, false, false, false])
        #expect(!readout.rows.contains { $0.title == "Hidden Helper" })
    }

    @Test func theSameAppIsListedOnce() {
        let readout = MenuBarAppSwitcherReadout.make(apps: [
            app("Notes", id: "bundle:com.example.notes", visible: false),
            app("Notes Copy", id: "bundle:com.example.notes", front: true),
            app("Ignored", id: "bundle:com.example.notes"),
        ], enabled: true)
        #expect(readout.title == "Notes")
        #expect(readout.rows.map(\.id) == ["bundle:com.example.notes"])
        #expect(readout.rows.map(\.front) == [true])
        #expect(readout.rows[0].bringForward == "bundle:com.example.notes")
        #expect(readout.accessibilityLabel == "ZEUS, front app, Notes")
    }

    @Test func twoFrontAppsKeepTheEarlierOne() {
        let readout = MenuBarAppSwitcherReadout.make(apps: [
            app("One", id: "bundle:com.example.one", front: true),
            app("Two", id: "bundle:com.example.two", front: true),
        ], enabled: true)
        #expect(readout.title == "One")
        #expect(readout.rows.map(\.title) == ["One", "Two"])
        #expect(readout.rows.map(\.front) == [true, false])
        #expect(readout.rows[1].accessibilityLabel == "Bring Two forward")
    }

    @Test func theToggleHidesTheIconAndTheList() {
        let apps = [app("Kept", id: "bundle:com.example.kept", front: true)]
        let hidden = MenuBarAppSwitcherReadout.make(apps: apps, enabled: false)
        #expect(hidden.iconOnly)
        #expect(hidden.title == "")
        #expect(hidden.accessibilityLabel == "ZEUS")
        #expect(hidden.rows.isEmpty)
        let shown = MenuBarAppSwitcherReadout.make(apps: apps, enabled: true)
        #expect(shown.title == "Kept")
        #expect(shown.rows.map(\.bringForward) == ["bundle:com.example.kept"])
    }

    @Test func anEmptyVisibleListSaysSo() {
        let readout = MenuBarAppSwitcherReadout.make(apps: [
            app("Menu Extra", id: "bundle:com.example.extra", visible: false, front: true),
        ], enabled: true)
        #expect(readout.title == "Menu Extra")
        #expect(readout.accessibilityLabel == "ZEUS, front app, Menu Extra")
        #expect(readout.rows.map(\.id) == ["none"])
        #expect(readout.rows.map(\.title) == [MenuBarAppSwitcher.noVisibleAppsTitle])
        #expect(readout.rows[0].bringForward == nil)
        #expect(!readout.rows[0].enabled)
        #expect(!readout.rows[0].front)
        #expect(readout.rows[0].accessibilityLabel == "No visible apps")

        let none = MenuBarAppSwitcherReadout.make(apps: [], enabled: true)
        #expect(none.iconOnly)
        #expect(none.title == "")
        #expect(none.rows.map(\.title) == [MenuBarAppSwitcher.noVisibleAppsTitle])
    }

    @Test func namesStayOneLineAndAZeroWidthSpaceIsKept() {
        let readout = MenuBarAppSwitcherReadout.make(apps: [
            app("Notes\r\nBeta", id: "bundle:com.example.notes", front: true),
            app("\u{200B}", id: "bundle:com.example.mark"),
        ], enabled: true)
        #expect(readout.title == "Notes Beta")
        #expect(readout.accessibilityLabel == "ZEUS, front app, Notes Beta")
        #expect(Set(readout.rows.map(\.title)) == ["\u{200B}", "Notes Beta"])
        #expect(readout.rows.first { $0.id == "bundle:com.example.mark" }?.bringForward == "bundle:com.example.mark")
        #expect(!readout.title.contains("\n"))
    }

    @Test func identityPrefersABundleAndFallsBackToTheProcess() {
        #expect(MenuBarAppSwitcherIdentity.id(bundleIdentifier: "com.example.notes", processIdentifier: 42) == "bundle:com.example.notes")
        #expect(MenuBarAppSwitcherIdentity.id(bundleIdentifier: "pid:1", processIdentifier: 1) == "bundle:pid:1")
        #expect(MenuBarAppSwitcherIdentity.id(bundleIdentifier: nil, processIdentifier: 42) == "pid:42")
        #expect(MenuBarAppSwitcherIdentity.id(bundleIdentifier: "", processIdentifier: 7) == "pid:7")
    }

    @Test func aQAStartupDoesNotStartTheSwitcher() {
        let root = "/private/tmp/zeus-qa-appswitcher"
        let policy = StartupPolicy.decide(
            arguments: ["/Zeus.app/Contents/MacOS/Zeus", "--qa-startup", root],
            environment: StartupPolicy.requiredEnvironment(root: root),
            launchTemporaryDirectory: "/private/var/folders/xx/yyyy/T/",
            realHome: "/Users/someone"
        )
        #expect(policy.mode == .qa(root: root))
        #expect(policy.allows(.statusItem))
        #expect(!policy.allows(.menuBarAppSwitcher))
        #expect(!MenuBarAppSwitcher.starts(in: policy))
        #expect(StartupPolicy.qaAllowed == [.statusItem])
        #expect(StartupPolicy.normal.allows(.menuBarAppSwitcher))
        #expect(MenuBarAppSwitcher.starts(in: .normal))
    }
}
