import Testing
@testable import ZeusCore

@Suite("Menu bar window snap")
struct MenuBarSnapTests {
    private let main = MenuBarSnapDisplay(id: "main", visible: MenuBarSnapRect(x: 0, y: 0, width: 1000, height: 800))
    private let side = MenuBarSnapDisplay(id: "side", visible: MenuBarSnapRect(x: 1000, y: 0, width: 800, height: 600))

    private func snapped(_ place: MenuBarSnapPlace, window: MenuBarSnapRect, displays: [MenuBarSnapDisplay],
                         preset: MenuBarSnapPreset = .center) -> MenuBarSnapRect? {
        guard let display = MenuBarSnapFrames.display(holding: window, among: displays) else { return nil }
        return MenuBarSnapFrames.frame(place, on: display.visible, preset: preset)
    }

    @Test func aMissingChoiceStaysOff() {
        #expect(MenuBarSnap.storageKey == "snap.menuBar")
        #expect(MenuBarSnap.presetNameKey == "snap.menuBar.preset")
        #expect(MenuBarSnapChoice.resolved(stored: nil) == .off)
        #expect(!MenuBarSnapChoice.resolved(stored: nil).enabled)
        #expect(MenuBarSnapChoice.resolved(stored: true).enabled)
        #expect(!MenuBarSnapChoice.resolved(stored: false).enabled)
        #expect(MenuBarSnap.toggleTitle == "Window snap")
        #expect(MenuBarSnap.preset.name == "Center")
        #expect(MenuBarSnapPreset.center == MenuBarSnapPreset(name: "Center", x: 0.25, y: 0.25, width: 0.5, height: 0.5))
        #expect(StartupService.menuBarSnap.rawValue == "menuBarSnap")
        #expect(MenuBarSnapPlace.allCases == [.left, .right, .top, .preset])
    }

    @Test func aMissingPresetNameStaysCenter() {
        #expect(MenuBarSnap.preset(named: nil) == .center)
        #expect(MenuBarSnap.preset(named: " \n\t\u{00A0} ") == .center)
        #expect(MenuBarSnap.preset(named: "\u{200B}").name == "\u{200B}")
        let desk = MenuBarSnap.preset(named: "  Desk\n")
        #expect(desk.name == "Desk")
        #expect(desk.x == 0.25 && desk.y == 0.25 && desk.width == 0.5 && desk.height == 0.5)
    }

    @Test func theMenuUsesTheExistingStatusItem() {
        #expect(MenuBarSnap.usesExistingStatusItem)
        #expect(MenuBarSnap.effect(of: .left) == .openZeusPanel)
        #expect(MenuBarSnap.effect(of: .right) == .showMenu)
    }

    @Test func halvesAndTheNamedPresetOnASyntheticDisplay() {
        let display = MenuBarSnapRect(x: 0, y: 0, width: 1000, height: 800)
        let left = MenuBarSnapFrames.frame(.left, on: display, preset: .center)
        let right = MenuBarSnapFrames.frame(.right, on: display, preset: .center)
        let top = MenuBarSnapFrames.frame(.top, on: display, preset: .center)
        let center = MenuBarSnapFrames.frame(.preset, on: display, preset: .center)
        #expect(left == MenuBarSnapRect(x: 0, y: 0, width: 500, height: 800))
        #expect(right == MenuBarSnapRect(x: 500, y: 0, width: 500, height: 800))
        #expect(top == MenuBarSnapRect(x: 0, y: 0, width: 1000, height: 400))
        #expect(center == MenuBarSnapRect(x: 250, y: 200, width: 500, height: 400))
        #expect((left?.x ?? -1) + (left?.width ?? 0) == right?.x)
        #expect((left?.width ?? 0) + (right?.width ?? 0) == display.width)
        #expect((top?.height ?? 0) < display.height)
    }

    @Test func anOddDisplayMeetsInTheMiddle() {
        let display = MenuBarSnapRect(x: 0, y: 0, width: 1001, height: 801)
        let left = MenuBarSnapFrames.frame(.left, on: display, preset: .center)
        let right = MenuBarSnapFrames.frame(.right, on: display, preset: .center)
        let top = MenuBarSnapFrames.frame(.top, on: display, preset: .center)
        let center = MenuBarSnapFrames.frame(.preset, on: display, preset: .center)
        #expect(left == MenuBarSnapRect(x: 0, y: 0, width: 501, height: 801))
        #expect(right == MenuBarSnapRect(x: 501, y: 0, width: 500, height: 801))
        #expect(top == MenuBarSnapRect(x: 0, y: 0, width: 1001, height: 401))
        #expect(center == MenuBarSnapRect(x: 250, y: 200, width: 501, height: 401))
        #expect((left?.width ?? 0) + (right?.width ?? 0) == display.width)
    }

    @Test func aNegativeOriginKeepsItsEdges() {
        let display = MenuBarSnapRect(x: -640, y: -100, width: 640, height: 400)
        #expect(MenuBarSnapFrames.frame(.left, on: display, preset: .center) == MenuBarSnapRect(x: -640, y: -100, width: 320, height: 400))
        #expect(MenuBarSnapFrames.frame(.right, on: display, preset: .center) == MenuBarSnapRect(x: -320, y: -100, width: 320, height: 400))
        #expect(MenuBarSnapFrames.frame(.top, on: display, preset: .center) == MenuBarSnapRect(x: -640, y: -100, width: 640, height: 200))
        #expect(MenuBarSnapFrames.frame(.preset, on: display, preset: .center) == MenuBarSnapRect(x: -480, y: 0, width: 320, height: 200))
    }

    @Test func anUnusableDisplayHasNoFrame() {
        let places = MenuBarSnapPlace.allCases
        for display in [
            MenuBarSnapRect(x: 0, y: 0, width: 0, height: 800),
            MenuBarSnapRect(x: 0, y: 0, width: 1000, height: -1),
            MenuBarSnapRect(x: .nan, y: 0, width: 1000, height: 800),
            MenuBarSnapRect(x: 0, y: 0, width: .infinity, height: 800),
        ] {
            for place in places {
                #expect(MenuBarSnapFrames.frame(place, on: display, preset: .center) == nil)
            }
        }
    }

    @Test func aCustomPresetUsesItsOwnBox() {
        let desk = MenuBarSnapPreset(name: "Desk", x: 0, y: 0.5, width: 1, height: 0.5)
        let display = MenuBarSnapRect(x: 0, y: 0, width: 1000, height: 800)
        #expect(MenuBarSnapFrames.frame(.preset, on: display, preset: desk) == MenuBarSnapRect(x: 0, y: 400, width: 1000, height: 400))
        #expect(MenuBarSnapFrames.frame(.left, on: display, preset: desk) == MenuBarSnapRect(x: 0, y: 0, width: 500, height: 800))
        let menu = MenuBarSnapMenu.make(enabled: true, preset: desk)
        #expect(menu.actions.map(\.title) == ["Left", "Right", "Top", "Desk"])
    }

    @Test func aPresetOutsideTheDisplayIsRefused() {
        let display = MenuBarSnapRect(x: 0, y: 0, width: 1000, height: 800)
        let tooWide = MenuBarSnapPreset(name: "Wide", x: 0.8, y: 0, width: 0.4, height: 1)
        let empty = MenuBarSnapPreset(name: "Empty", x: 0, y: 0, width: 0, height: 1)
        let broken = MenuBarSnapPreset(name: "Broken", x: .nan, y: 0, width: 0.5, height: 0.5)
        #expect(MenuBarSnapFrames.frame(.preset, on: display, preset: tooWide) == nil)
        #expect(MenuBarSnapFrames.frame(.preset, on: display, preset: empty) == nil)
        #expect(MenuBarSnapFrames.frame(.preset, on: display, preset: broken) == nil)
        #expect(MenuBarSnapFrames.frame(.left, on: display, preset: tooWide) != nil)
    }

    @Test func theWindowPicksTheDisplayItOverlaps() {
        let displays = [main, side]
        let onSide = MenuBarSnapRect(x: 1100, y: 50, width: 200, height: 200)
        #expect(MenuBarSnapFrames.display(holding: onSide, among: displays)?.id == "side")
        #expect(snapped(.left, window: onSide, displays: displays) == MenuBarSnapRect(x: 1000, y: 0, width: 400, height: 600))
        #expect(snapped(.top, window: onSide, displays: displays) == MenuBarSnapRect(x: 1000, y: 0, width: 800, height: 300))
        #expect(snapped(.preset, window: onSide, displays: displays) == MenuBarSnapRect(x: 1200, y: 150, width: 400, height: 300))

        let tie = MenuBarSnapRect(x: 900, y: 0, width: 200, height: 100)
        #expect(MenuBarSnapFrames.display(holding: tie, among: displays)?.id == "main")
        #expect(MenuBarSnapFrames.display(holding: MenuBarSnapRect(x: 5000, y: 0, width: 40, height: 40), among: displays) == nil)
        #expect(MenuBarSnapFrames.display(holding: MenuBarSnapRect(x: 0, y: 0, width: 0, height: 10), among: displays) == nil)
        #expect(MenuBarSnapFrames.display(holding: MenuBarSnapRect(x: .nan, y: 0, width: 10, height: 10), among: displays) == nil)
        let blank = MenuBarSnapDisplay(id: "blank", visible: MenuBarSnapRect(x: 0, y: 0, width: 0, height: 0))
        #expect(MenuBarSnapFrames.display(holding: MenuBarSnapRect(x: 10, y: 10, width: 10, height: 10), among: [blank, main])?.id == "main")
    }

    @Test func theMenuListsLeftRightTopAndThePreset() {
        let menu = MenuBarSnapMenu.make(enabled: true, preset: .center)
        #expect(menu.actions.map(\.title) == ["Left", "Right", "Top", "Center"])
        #expect(menu.actions.map(\.id) == ["left", "right", "top", "preset"])
        #expect(menu.actions.map(\.place) == [.left, .right, .top, .preset])
        #expect(menu.actions.allSatisfy { $0.enabled && !$0.checked })
        #expect(menu.actions.map(\.accessibilityLabel) == [
            "Snap the front window left",
            "Snap the front window right",
            "Snap the front window to the top",
            "Snap the front window to Center",
        ])
        #expect(menu.toggle.id == "toggle")
        #expect(menu.toggle.title == "Window snap")
        #expect(menu.toggle.place == nil)
        #expect(menu.toggle.enabled)
        #expect(menu.toggle.checked)
        #expect(menu.toggle.accessibilityLabel == "Window snap on the Zeus icon")
    }

    @Test func theToggleHidesTheSnapActions() {
        let hidden = MenuBarSnapMenu.make(enabled: false, preset: MenuBarSnap.preset(named: "Desk"))
        #expect(hidden.actions.isEmpty)
        #expect(!hidden.toggle.checked)
        #expect(hidden.toggle.enabled)
        #expect(hidden.toggle.title == "Window snap")
        let shown = MenuBarSnapMenu.make(enabled: true, preset: MenuBarSnap.preset(named: "Desk"))
        #expect(shown.actions.map(\.title) == ["Left", "Right", "Top", "Desk"])
        #expect(shown.actions[3].accessibilityLabel == "Snap the front window to Desk")
    }

    @Test func aLongPresetNameIsShortOnTheRow() {
        let exact = String(repeating: "m", count: MenuBarSnap.rowLimit)
        let exactMenu = MenuBarSnapMenu.make(enabled: true, preset: MenuBarSnap.preset(named: exact))
        #expect(exactMenu.actions[3].title == exact)
        let long = String(repeating: "n", count: MenuBarSnap.rowLimit + 3)
        let menu = MenuBarSnapMenu.make(enabled: true, preset: MenuBarSnap.preset(named: long))
        #expect(menu.actions[3].title == String(repeating: "n", count: MenuBarSnap.rowLimit - 1) + "\u{2026}")
        #expect(menu.actions[3].title.count == MenuBarSnap.rowLimit)
        #expect(menu.actions[3].accessibilityLabel == "Snap the front window to \(long)")
        #expect(menu.actions[3].place == .preset)
        let blank = MenuBarSnapMenu.make(enabled: true, preset: MenuBarSnapPreset(name: " \n", x: 0.25, y: 0.25, width: 0.5, height: 0.5))
        #expect(blank.actions[3].title == "Center")
    }

    @Test func aQAStartupDoesNotStartSnap() {
        let root = "/private/tmp/zeus-qa-menusnap"
        let policy = StartupPolicy.decide(
            arguments: ["/Zeus.app/Contents/MacOS/Zeus", "--qa-startup", root],
            environment: StartupPolicy.requiredEnvironment(root: root),
            launchTemporaryDirectory: "/private/var/folders/xx/yyyy/T/",
            realHome: "/Users/someone"
        )
        #expect(policy.mode == .qa(root: root))
        #expect(policy.allows(.statusItem))
        #expect(!policy.allows(.menuBarSnap))
        #expect(!MenuBarSnap.starts(in: policy))
        #expect(StartupPolicy.qaAllowed == [.statusItem])
        #expect(StartupPolicy.normal.allows(.menuBarSnap))
        #expect(MenuBarSnap.starts(in: .normal))
    }
}
