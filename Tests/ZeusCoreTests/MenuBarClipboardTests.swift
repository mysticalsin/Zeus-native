import Testing
@testable import ZeusCore

@Suite("Menu bar clipboard")
struct MenuBarClipboardTests {
    private func note(_ watch: inout MenuBarClipboardWatch, _ board: MenuBarClipboardBoard, stored: Bool,
                      sourceLocation: SourceLocation = #_sourceLocation) {
        let added = watch.observe(board)
        #expect(added == stored, sourceLocation: sourceLocation)
    }

    @Test func aMissingChoiceStaysOff() {
        #expect(MenuBarClipboard.storageKey == "clipboard.menuBar")
        #expect(MenuBarClipboardChoice.resolved(stored: nil) == .off)
        #expect(!MenuBarClipboardChoice.resolved(stored: nil).enabled)
        #expect(MenuBarClipboardChoice.resolved(stored: true).enabled)
        #expect(!MenuBarClipboardChoice.resolved(stored: false).enabled)
        #expect(MenuBarClipboardChoice(enabled: true) == .on)
        #expect(MenuBarClipboardChoice(enabled: false) == MenuBarClipboardChoice.resolved(stored: false))
    }

    @Test func anEmptyReadoutIsQuiet() {
        let readout = MenuBarClipboardReadout.make(items: [], enabled: true)
        #expect(readout.iconOnly)
        #expect(readout.title == "")
        #expect(readout.accessibilityLabel == "ZEUS")
        #expect(readout.rows.map(\.id) == ["empty"])
        #expect(readout.rows.map(\.title) == [MenuBarClipboard.emptyRowTitle])
        #expect(readout.rows[0].putBack == nil)
        #expect(!readout.rows[0].enabled)
        #expect(readout.rows[0].accessibilityLabel == "No recent copies")
    }

    @Test func theNewestCopyIsTheIconAndTheListPutsItBack() {
        let raw = "  one\ntwo  "
        var watch = MenuBarClipboardWatch()
        note(&watch, MenuBarClipboardBoard(changeCount: 1, text: "older"), stored: true)
        note(&watch, MenuBarClipboardBoard(changeCount: 2, text: raw), stored: true)
        let readout = MenuBarClipboardReadout.make(items: watch.items, enabled: true)
        #expect(readout.title == "one two")
        #expect(!readout.iconOnly)
        #expect(readout.accessibilityLabel == "ZEUS, recent copy, one two")
        #expect(readout.rows.map(\.putBack) == [raw, "older"])
        #expect(readout.rows.map(\.title) == ["one two", "older"])
        #expect(readout.rows.map(\.id) == ["copy-0", "copy-1"])
        #expect(readout.rows.allSatisfy { $0.enabled })
        #expect(readout.rows[0].accessibilityLabel == "Put back one two")
    }

    @Test func theToggleHidesTheIconAndTheListUntilItIsOnAgain() {
        let items = ["kept"]
        let hidden = MenuBarClipboardReadout.make(items: items, enabled: false)
        #expect(hidden.iconOnly)
        #expect(hidden.title == "")
        #expect(hidden.accessibilityLabel == "ZEUS")
        #expect(hidden.rows.map(\.title) == [MenuBarClipboard.offRowTitle])
        #expect(hidden.rows[0].putBack == nil)
        #expect(!hidden.rows[0].enabled)
        #expect(hidden.rows[0].accessibilityLabel == "Recent copies are off")
        let shown = MenuBarClipboardReadout.make(items: items, enabled: true)
        #expect(shown.title == "kept")
        #expect(shown.rows.map(\.putBack) == ["kept"])
    }

    @Test func aRepeatMovesToTheFrontWithoutASecondRow() {
        var watch = MenuBarClipboardWatch()
        note(&watch, MenuBarClipboardBoard(changeCount: 1, text: "alpha"), stored: true)
        note(&watch, MenuBarClipboardBoard(changeCount: 2, text: "beta"), stored: true)
        note(&watch, MenuBarClipboardBoard(changeCount: 3, text: "alpha"), stored: true)
        #expect(watch.items == ["alpha", "beta"])
        note(&watch, MenuBarClipboardBoard(changeCount: 3, text: "gamma"), stored: false)
        #expect(watch.items == ["alpha", "beta"])
    }

    @Test func blanksAreDroppedAndAZeroWidthSpaceIsKept() {
        var watch = MenuBarClipboardWatch()
        note(&watch, MenuBarClipboardBoard(changeCount: 1, text: " \n\t\u{00A0} "), stored: false)
        #expect(watch.items.isEmpty)
        #expect(watch.changeCount == 1)
        note(&watch, MenuBarClipboardBoard(changeCount: 2, text: nil), stored: false)
        #expect(watch.items.isEmpty)
        note(&watch, MenuBarClipboardBoard(changeCount: 3, text: "\u{200B}"), stored: true)
        #expect(watch.items == ["\u{200B}"])
        let readout = MenuBarClipboardReadout.make(items: watch.items, enabled: true)
        #expect(readout.title == "\u{200B}")
        #expect(readout.rows[0].putBack == "\u{200B}")
    }

    @Test func withheldTypesAreNotKeptAndTheCountStillAdvances() {
        for name in MenuBarClipboard.withheldTypeNames.sorted() {
            var watch = MenuBarClipboardWatch()
            note(&watch, MenuBarClipboardBoard(changeCount: 1, text: "secret", typeNames: [name]), stored: false)
            #expect(watch.items.isEmpty)
            #expect(watch.changeCount == 1)
            note(&watch, MenuBarClipboardBoard(changeCount: 2, text: "after"), stored: true)
            #expect(watch.items == ["after"])
        }
        var plain = MenuBarClipboardWatch()
        let near = "org.nspasteboard.ConcealedType.extra"
        note(&plain, MenuBarClipboardBoard(changeCount: 1, text: "hello", typeNames: ["public.utf8-plain-text", near]), stored: true)
        #expect(plain.items == ["hello"])
    }

    @Test func armingSkipsTheCopyAlreadyOnTheBoard() {
        var watch = MenuBarClipboardWatch()
        watch.arm(changeCount: 4)
        note(&watch, MenuBarClipboardBoard(changeCount: 4, text: "already there"), stored: false)
        #expect(watch.items.isEmpty)
        note(&watch, MenuBarClipboardBoard(changeCount: 5, text: "fresh"), stored: true)
        #expect(watch.items == ["fresh"])
    }

    @Test func theNinthCopyDropsTheOldest() {
        var watch = MenuBarClipboardWatch()
        for number in 1...9 {
            note(&watch, MenuBarClipboardBoard(changeCount: number, text: "copy \(number)"), stored: true)
        }
        #expect(watch.items.count == MenuBarClipboard.historyLimit)
        #expect(watch.items == (2...9).reversed().map { "copy \($0)" })
        let readout = MenuBarClipboardReadout.make(items: watch.items, enabled: true)
        #expect(readout.title == "copy 9")
        #expect(readout.rows.map(\.putBack) == watch.items)
    }

    @Test func aLongCopyIsShortOnTheIconAndWholeWhenPutBack() {
        let long = String(repeating: "a", count: MenuBarClipboard.rowLimit + 5)
        let readout = MenuBarClipboardReadout.make(items: [long], enabled: true)
        #expect(readout.title == String(repeating: "a", count: MenuBarClipboard.titleLimit - 1) + "\u{2026}")
        #expect(readout.rows[0].title == String(repeating: "a", count: MenuBarClipboard.rowLimit - 1) + "\u{2026}")
        #expect(readout.rows[0].putBack == long)
        #expect(readout.accessibilityLabel == "ZEUS, recent copy, \(readout.title)")
        var watch = MenuBarClipboardWatch()
        let huge = String(repeating: "b", count: MenuBarClipboard.textLimit + 1)
        note(&watch, MenuBarClipboardBoard(changeCount: 1, text: huge), stored: false)
        #expect(watch.items.isEmpty)
        let edge = String(repeating: "c", count: MenuBarClipboard.textLimit)
        note(&watch, MenuBarClipboardBoard(changeCount: 2, text: edge), stored: true)
        #expect(watch.items == [edge])
    }

    @Test func aQAStartupDoesNotStartTheReadout() {
        let root = "/private/tmp/zeus-qa-clipboard"
        let policy = StartupPolicy.decide(
            arguments: ["/Zeus.app/Contents/MacOS/Zeus", "--qa-startup", root],
            environment: StartupPolicy.requiredEnvironment(root: root),
            launchTemporaryDirectory: "/private/var/folders/xx/yyyy/T/",
            realHome: "/Users/someone"
        )
        #expect(policy.mode == .qa(root: root))
        #expect(policy.allows(.statusItem))
        #expect(!policy.allows(.menuBarClipboard))
        #expect(StartupPolicy.qaAllowed == [.statusItem])
        #expect(StartupPolicy.normal.allows(.menuBarClipboard))
    }
}
