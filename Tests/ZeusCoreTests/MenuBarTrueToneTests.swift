import Testing
@testable import ZeusCore

@Suite("Menu bar True Tone")
struct MenuBarTrueToneTests {
    @Test func aMissingChoiceStaysOff() {
        #expect(MenuBarTrueTone.storageKey == "trueTone.menuBar")
        #expect(MenuBarTrueToneChoice.resolved(stored: nil) == .off)
        #expect(!MenuBarTrueToneChoice.resolved(stored: nil).enabled)
        #expect(MenuBarTrueToneChoice.resolved(stored: true).enabled)
        #expect(!MenuBarTrueToneChoice.resolved(stored: false).enabled)
        #expect(MenuBarTrueTone.showTitle == "Show True Tone")
        #expect(MenuBarTrueTone.onTitle == "True Tone")
        #expect(StartupService.menuBarTrueTone.rawValue == "menuBarTrueTone")
        #expect(MenuBarTrueTone.refreshInterval == 1)
        #expect(!MenuBarTrueTone.changesTrueTone)
    }

    @Test func theReadoutUsesTheExistingStatusItem() {
        #expect(MenuBarTrueTone.usesExistingStatusItem)
        #expect(MenuBarTrueTone.effect(of: .left) == .openZeusPanel)
        #expect(MenuBarTrueTone.effect(of: .right) == .showMenu)
    }

    @Test func anOnReadingIsTheIcon() {
        let readout = MenuBarTrueToneReadout.make(reading: .on, enabled: true)
        #expect(MenuBarTrueTone.format(reading: .on) == "True Tone")
        #expect(readout.title == "True Tone")
        #expect(!readout.iconOnly)
        #expect(readout.accessibilityLabel == "ZEUS, True Tone")
        #expect(readout.rows.map(\.id) == ["state", "show"])
        #expect(readout.rows[0].title == "True Tone")
        #expect(!readout.rows[0].enabled)
        #expect(!readout.rows[0].isSwitch)
        #expect(!readout.rows[0].on)
        #expect(readout.rows[0].accessibilityLabel == "True Tone is on")
        #expect(readout.rows[1].title == MenuBarTrueTone.showTitle)
        #expect(readout.rows[1].enabled)
        #expect(readout.rows[1].isSwitch)
        #expect(readout.rows[1].on)
        #expect(readout.rows[1].accessibilityLabel == "Show True Tone on the Zeus icon")
    }

    @Test func offAndUnreadableStayQuiet() {
        for reading in [MenuBarTrueToneReading.off, .unreadable] {
            let readout = MenuBarTrueToneReadout.make(reading: reading, enabled: true)
            #expect(MenuBarTrueTone.format(reading: reading) == nil)
            #expect(readout.iconOnly)
            #expect(readout.title == "")
            #expect(readout.accessibilityLabel == "ZEUS")
            #expect(readout.rows.map(\.id) == ["show"])
            #expect(readout.rows[0].on)
            #expect(readout.rows[0].isSwitch)
            #expect(readout.rows[0].title == "Show True Tone")
        }
    }

    @Test func hidingDropsTheReadout() {
        let readout = MenuBarTrueToneReadout.make(reading: .on, enabled: false)
        #expect(readout.iconOnly)
        #expect(readout.title == "")
        #expect(readout.accessibilityLabel == "ZEUS")
        #expect(readout.rows.map(\.id) == ["show"])
        #expect(!readout.rows[0].on)
        #expect(readout.rows[0].isSwitch)
        #expect(readout.rows[0].title == "Show True Tone")
        let stillQuiet = MenuBarTrueToneReadout.make(reading: .off, enabled: false)
        #expect(stillQuiet.iconOnly)
        #expect(stillQuiet.title == "")
        #expect(!stillQuiet.rows[0].on)
    }

    @Test func aQAStartupDoesNotStartTheReadout() {
        let root = "/private/tmp/zeus-qa-truetone"
        let policy = StartupPolicy.decide(
            arguments: ["/Zeus.app/Contents/MacOS/Zeus", "--qa-startup", root],
            environment: StartupPolicy.requiredEnvironment(root: root),
            launchTemporaryDirectory: "/private/var/folders/xx/yyyy/T/",
            realHome: "/Users/someone"
        )
        #expect(policy.mode == .qa(root: root))
        #expect(policy.allows(.statusItem))
        #expect(!policy.allows(.menuBarTrueTone))
        #expect(!MenuBarTrueTone.starts(in: policy))
        #expect(StartupPolicy.qaAllowed == [.statusItem])
        #expect(StartupPolicy.normal.allows(.menuBarTrueTone))
        #expect(MenuBarTrueTone.starts(in: .normal))
    }
}
