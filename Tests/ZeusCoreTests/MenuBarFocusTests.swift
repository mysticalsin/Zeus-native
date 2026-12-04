import Testing
@testable import ZeusCore

@Suite("Menu bar Focus")
struct MenuBarFocusTests {
    @Test func focusOnWithoutANameIsTheShortState() {
        let readout = MenuBarFocus.readout(state: .on(name: nil), enabled: true)
        #expect(readout.title == "Focus on")
        #expect(readout.accessibilityLabel == "ZEUS, Focus on")
        #expect(!readout.iconOnly)
        #expect(readout.rows.map(\.title) == ["Focus on"])
        #expect(readout.rows.map(\.accessibilityLabel) == ["Focus on"])
        #expect(readout.rows.allSatisfy { !$0.enabled })
    }

    @Test func aSuppliedModeNameJoinsTheShortState() {
        let readout = MenuBarFocus.readout(state: .on(name: "Work"), enabled: true)
        let title = ["Focus on", "Work"].joined(separator: MenuBarFocus.titleSeparator)
        #expect(readout.title == title)
        #expect(readout.accessibilityLabel == "ZEUS, Focus on, Work")
        #expect(!readout.iconOnly)
        #expect(readout.rows.map(\.title) == ["Focus on, Work"])
        #expect(readout.rows[0].accessibilityLabel == "Focus on, Work")
    }

    @Test func focusOffAndUnknownStayQuiet() {
        let off = MenuBarFocus.readout(state: .off, enabled: true)
        let unknown = MenuBarFocus.readout(state: .unknown, enabled: true)
        for readout in [off, unknown] {
            #expect(readout.iconOnly)
            #expect(readout.title == "")
            #expect(readout.accessibilityLabel == MenuBarFocus.iconLabel)
        }
        #expect(off.rows.map(\.title) == ["Focus off"])
        #expect(unknown.rows.map(\.title) == ["Focus unavailable"])
        #expect(off.rows.allSatisfy { !$0.enabled })
        #expect(unknown.rows.allSatisfy { !$0.enabled })
    }

    @Test func turningTheReadoutOffLeavesTheIconQuiet() {
        let state = MenuBarFocusState.on(name: "Work")
        let hidden = MenuBarFocus.readout(state: state, enabled: false)
        #expect(hidden.iconOnly)
        #expect(hidden.title == "")
        #expect(hidden.accessibilityLabel == "ZEUS")
        #expect(hidden.rows.isEmpty)
        #expect(state == .on(name: "Work"))
        #expect(MenuBarFocusChoice(enabled: false) == MenuBarFocusChoice.resolved(stored: false))
    }

    @Test func aMissingStoredChoiceStaysOff() {
        #expect(MenuBarFocusChoice.resolved(stored: nil) == .off)
        #expect(MenuBarFocusChoice.resolved(stored: true) == .on)
        #expect(MenuBarFocusChoice.on.enabled)
        #expect(MenuBarFocus.storageKey == "focus.menuBar")
        #expect(MenuBarFocus.showFocusTitle == "Show Focus")
    }

    @Test func aBlankOrDirtyNameDoesNotInventAMode() {
        for name in ["", "   ", "\n\t", "\u{0000}", " \u{0007} "] {
            let readout = MenuBarFocus.readout(state: .on(name: name), enabled: true)
            #expect(readout.title == "Focus on", "\(name.debugDescription)")
            #expect(readout.rows.map(\.title) == ["Focus on"])
        }
        let cleaned = MenuBarFocus.readout(state: .on(name: "  Work\u{0007}\nMode  "), enabled: true)
        #expect(cleaned.title == ["Focus on", "Work Mode"].joined(separator: MenuBarFocus.titleSeparator))
        #expect(cleaned.rows.map(\.title) == ["Focus on, Work Mode"])
    }

    @Test func aLongNameIsShortOnTheIconAndWholeInTheRow() {
        let name = "A Very Long Focus Mode Name"
        let readout = MenuBarFocus.readout(state: .on(name: "  \(name)  "), enabled: true)
        let short = "A Very Long Focus\u{2026}"
        #expect(readout.title == ["Focus on", short].joined(separator: MenuBarFocus.titleSeparator))
        #expect(readout.rows.map(\.title) == ["Focus on, \(name)"])
        #expect(readout.accessibilityLabel == "ZEUS, Focus on, \(name)")
    }

    @Test func theSuppliedStateIsOnlyRead() {
        let state = MenuBarFocusState.on(name: "Sleep")
        let before = state
        let first = MenuBarFocus.readout(state: state, enabled: true)
        let second = MenuBarFocus.readout(state: state, enabled: true)
        #expect(state == before)
        #expect(first == second)
        #expect(first.title.contains("Sleep"))
    }

    @Test func leftClickOpensThePanelAndRightClickOpensTheMenu() {
        #expect(MenuBarFocus.effect(of: .left) == .openZeusPanel)
        #expect(MenuBarFocus.effect(of: .right) == .showMenu)
    }

    @Test func qaKeepsTheBareStatusItem() {
        #expect(StartupService.menuBarFocus.rawValue == "menuBarFocus")
        #expect(StartupPolicy.qaAllowed == [.statusItem])
        #expect(!StartupPolicy.qaAllowed.contains(.menuBarFocus))
        let policy = StartupPolicy(mode: .qa(root: "/private/tmp/zeus-qa-focus"))
        #expect(!policy.allows(.menuBarFocus))
        #expect(!MenuBarFocus.starts(in: policy))
        #expect(policy.allows(.statusItem))
        #expect(StartupPolicy.normal.allows(.menuBarFocus))
        #expect(MenuBarFocus.starts(in: .normal))
        #expect(MenuBarFocus.usesExistingStatusItem)
        #expect(!MenuBarFocus.createsAnotherStatusItem)
    }

    @Test func theRefreshStaysOffTheDisplayLink() {
        #expect(MenuBarFocus.refreshInterval == 2)
        #expect(MenuBarFocus.nameLimit == 18)
    }
}
