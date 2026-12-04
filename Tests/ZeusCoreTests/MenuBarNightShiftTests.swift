import Testing
@testable import ZeusCore

@Suite("Menu bar Night Shift")
struct MenuBarNightShiftTests {
    @Test func aMissingChoiceStaysOff() {
        #expect(MenuBarNightShift.storageKey == "nightShift.menuBar")
        #expect(MenuBarNightShiftChoice.resolved(stored: nil) == .off)
        #expect(!MenuBarNightShiftChoice.resolved(stored: nil).enabled)
        #expect(MenuBarNightShiftChoice.resolved(stored: true).enabled)
        #expect(!MenuBarNightShiftChoice.resolved(stored: false).enabled)
        #expect(MenuBarNightShift.showTitle == "Show Night Shift")
        #expect(MenuBarNightShift.readoutTitle == "Night Shift")
        #expect(StartupService.menuBarNightShift.rawValue == "menuBarNightShift")
    }

    @Test func nightShiftOnIsAShortReadoutOnTheExistingIcon() {
        let readout = MenuBarNightShiftReadout.make(state: .on, enabled: true)
        #expect(readout.title == "Night Shift")
        #expect(!readout.iconOnly)
        #expect(readout.accessibilityLabel == "ZEUS, Night Shift")
        #expect(MenuBarNightShift.usesExistingStatusItem)
        #expect(MenuBarNightShift.effect(of: .left) == .openZeusPanel)
        #expect(MenuBarNightShift.effect(of: .right) == .showMenu)
    }

    @Test func offAndUnreadableStayQuiet() {
        for state in [MenuBarNightShiftState.off, .unreadable] {
            let readout = MenuBarNightShiftReadout.make(state: state, enabled: true)
            #expect(readout.iconOnly)
            #expect(readout.title == "")
            #expect(readout.accessibilityLabel == "ZEUS")
        }
    }

    @Test func hidingStaysQuietEvenWhenNightShiftIsOn() {
        let readout = MenuBarNightShiftReadout.make(state: .on, enabled: false)
        #expect(readout.iconOnly)
        #expect(readout.title == "")
        #expect(readout.accessibilityLabel == "ZEUS")
    }

    @Test func aQAStartupDoesNotStartTheReadout() {
        let root = "/private/tmp/zeus-qa-nightshift"
        let policy = StartupPolicy.decide(
            arguments: ["/Zeus.app/Contents/MacOS/Zeus", "--qa-startup", root],
            environment: StartupPolicy.requiredEnvironment(root: root),
            launchTemporaryDirectory: "/private/var/folders/xx/yyyy/T/",
            realHome: "/Users/someone"
        )
        #expect(policy.mode == .qa(root: root))
        #expect(policy.allows(.statusItem))
        #expect(!policy.allows(.menuBarNightShift))
        #expect(!MenuBarNightShift.starts(in: policy))
        #expect(StartupPolicy.qaAllowed == [.statusItem])
        #expect(StartupPolicy.normal.allows(.menuBarNightShift))
        #expect(MenuBarNightShift.starts(in: .normal))
    }
}
