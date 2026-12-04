import Testing
@testable import ZeusCore

@Suite("Menu bar brightness")
struct MenuBarBrightnessTests {
    @Test func aMissingChoiceStaysOff() {
        #expect(MenuBarBrightness.storageKey == "brightness.menuBar")
        #expect(MenuBarBrightnessChoice.resolved(stored: nil) == .off)
        #expect(!MenuBarBrightnessChoice.resolved(stored: nil).enabled)
        #expect(MenuBarBrightnessChoice.resolved(stored: true).enabled)
        #expect(!MenuBarBrightnessChoice.resolved(stored: false).enabled)
        #expect(MenuBarBrightness.showTitle == "Show brightness")
        #expect(StartupService.menuBarBrightness.rawValue == "menuBarBrightness")
        #expect(MenuBarBrightness.refreshInterval == 1)
        #expect(!MenuBarBrightness.changesDisplay)
    }

    @Test func theReadoutUsesTheExistingStatusItem() {
        #expect(MenuBarBrightness.usesExistingStatusItem)
        #expect(MenuBarBrightness.effect(of: .left) == .openZeusPanel)
        #expect(MenuBarBrightness.effect(of: .right) == .showMenu)
    }

    @Test func sixtyPercentIsTheIcon() {
        let readout = MenuBarBrightnessReadout.make(percent: 60, enabled: true)
        #expect(MenuBarBrightness.format(percent: 60) == "60%")
        #expect(readout.title == "60%")
        #expect(!readout.iconOnly)
        #expect(readout.accessibilityLabel == "ZEUS, brightness 60 percent")
        #expect(readout.rows.map(\.id) == ["level", "show"])
        #expect(readout.rows[0].title == "60%")
        #expect(!readout.rows[0].enabled)
        #expect(!readout.rows[0].isSwitch)
        #expect(!readout.rows[0].on)
        #expect(readout.rows[0].accessibilityLabel == "Brightness, 60 percent")
        #expect(readout.rows[1].title == MenuBarBrightness.showTitle)
        #expect(readout.rows[1].enabled)
        #expect(readout.rows[1].isSwitch)
        #expect(readout.rows[1].on)
        #expect(readout.rows[1].accessibilityLabel == "Show brightness on the Zeus icon")
    }

    @Test func zeroAndFullStayPercents() {
        let dark = MenuBarBrightnessReadout.make(percent: 0, enabled: true)
        let full = MenuBarBrightnessReadout.make(percent: 100, enabled: true)
        #expect(MenuBarBrightness.format(percent: 0) == "0%")
        #expect(MenuBarBrightness.format(percent: 100) == "100%")
        #expect(dark.title == "0%")
        #expect(dark.accessibilityLabel == "ZEUS, brightness 0 percent")
        #expect(full.title == "100%")
        #expect(full.accessibilityLabel == "ZEUS, brightness 100 percent")
        #expect(dark.rows[0].title == "0%")
        #expect(full.rows[0].title == "100%")
    }

    @Test func anUnreadablePercentIsQuiet() {
        let missing = MenuBarBrightnessReadout.make(percent: nil, enabled: true)
        #expect(missing.iconOnly)
        #expect(missing.title == "")
        #expect(missing.accessibilityLabel == "ZEUS")
        #expect(missing.rows.map(\.id) == ["show"])
        #expect(missing.rows[0].on)
        for percent in [-1, 101, 1_000, Int.min] {
            let readout = MenuBarBrightnessReadout.make(percent: percent, enabled: true)
            #expect(MenuBarBrightness.format(percent: percent) == nil)
            #expect(readout.iconOnly)
            #expect(readout.title == "")
            #expect(readout.accessibilityLabel == "ZEUS")
            #expect(readout.rows.map(\.id) == ["show"])
        }
    }

    @Test func hidingDropsThePercent() {
        let readout = MenuBarBrightnessReadout.make(percent: 60, enabled: false)
        #expect(readout.iconOnly)
        #expect(readout.title == "")
        #expect(readout.accessibilityLabel == "ZEUS")
        #expect(readout.rows.map(\.id) == ["show"])
        #expect(!readout.rows[0].on)
        #expect(readout.rows[0].isSwitch)
        #expect(readout.rows[0].title == "Show brightness")
    }

    @Test func aQAStartupDoesNotStartTheReadout() {
        let root = "/private/tmp/zeus-qa-brightness"
        let policy = StartupPolicy.decide(
            arguments: ["/Zeus.app/Contents/MacOS/Zeus", "--qa-startup", root],
            environment: StartupPolicy.requiredEnvironment(root: root),
            launchTemporaryDirectory: "/private/var/folders/xx/yyyy/T/",
            realHome: "/Users/someone"
        )
        #expect(policy.mode == .qa(root: root))
        #expect(policy.allows(.statusItem))
        #expect(!policy.allows(.menuBarBrightness))
        #expect(!MenuBarBrightness.starts(in: policy))
        #expect(StartupPolicy.qaAllowed == [.statusItem])
        #expect(StartupPolicy.normal.allows(.menuBarBrightness))
        #expect(MenuBarBrightness.starts(in: .normal))
    }
}
