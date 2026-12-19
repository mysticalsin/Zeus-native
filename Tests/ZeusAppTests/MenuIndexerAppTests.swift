import Foundation
import Testing
import ZeusCore
@testable import Zeus

/// A menu tree in memory. It speaks the same `MenuTreeSource` protocol the Accessibility source does, so the
/// real walker, budgets, lazy-submenu rules and Electron hint run with no application and no Accessibility.
final class FakeMenuSource: MenuTreeSource, @unchecked Sendable {
    struct Spec {
        var role: String
        var title: String
        var enabled = true
        var cmdChar = ""
        var cmdModifiers = 0
        var cmdVirtualKey: Int?
        var children: [Int] = []
    }

    final class FakeHandle: MenuItemHandle, @unchecked Sendable {
        var enabled: Bool?
        var title = ""
        var isAlternate = false
        var shortcut: String?
        var pressCount = 0
        /// Whether each live read and press ran on the main thread (it must never).
        private(set) var callsOnMainThread: [Bool] = []
        init(enabled: Bool?) { self.enabled = enabled }
        func readEnabled() -> Bool? { enabled }
        func readState() -> MenuLiveState? {
            callsOnMainThread.append(Thread.isMainThread)
            return enabled.map { MenuLiveState(title: title, enabled: $0, isAlternate: isAlternate, shortcut: shortcut) }
        }
        func press() -> Bool { callsOnMainThread.append(Thread.isMainThread); pressCount += 1; return true }
    }

    typealias Node = Int
    private(set) var nodes: [Int: Spec] = [:]
    private var roots: [Int] = []
    private var nextID = 1
    /// Electron-style: the bar is empty until the manual-accessibility hint is set.
    var hiddenUntilHint = false
    private(set) var hintCalls = 0
    private(set) var titleReads = 0
    private(set) var childReads = 0
    private(set) var attributeReads = 0

    @discardableResult private func add(_ spec: Spec) -> Int {
        let id = nextID
        nextID += 1
        nodes[id] = spec
        return id
    }

    func item(_ title: String, enabled: Bool = true, char: String = "", modifiers: Int = 0, key: Int? = nil) -> Int {
        add(Spec(role: "AXMenuItem", title: title, enabled: enabled, cmdChar: char, cmdModifiers: modifiers, cmdVirtualKey: key))
    }

    func separator() -> Int { add(Spec(role: "AXMenuItem", title: "")) }

    func submenu(_ title: String, _ children: [Int]) -> Int {
        let menu = add(Spec(role: "AXMenu", title: "", children: children))
        return add(Spec(role: "AXMenuItem", title: title, children: [menu]))
    }

    /// A submenu the app fills only when opened: the AXMenu exists and has no children.
    func lazySubmenu(_ title: String) -> Int { submenu(title, []) }

    func menuBarItem(_ title: String, _ children: [Int]) {
        let menu = add(Spec(role: "AXMenu", title: "", children: children))
        roots.append(add(Spec(role: "AXMenuBarItem", title: title, children: [menu])))
    }

    func menuBarChildren() -> [Int] { hiddenUntilHint && hintCalls == 0 ? [] : roots }
    func children(of node: Int) -> [Int] { childReads += 1; return nodes[node]?.children ?? [] }
    func title(of node: Int) -> String { titleReads += 1; return nodes[node]?.title ?? "" }
    func attributes(of node: Int) -> MenuNodeAttributes {
        attributeReads += 1
        let spec = nodes[node]
        return MenuNodeAttributes(
            role: spec?.role ?? "", title: spec?.title ?? "", enabled: spec?.enabled ?? true,
            cmdChar: spec?.cmdChar ?? "", cmdModifiers: spec?.cmdModifiers ?? 0, cmdVirtualKey: spec?.cmdVirtualKey
        )
    }
    func handle(for node: Int) -> any MenuItemHandle { FakeHandle(enabled: nodes[node]?.enabled) }
    func enableManualAccessibility() { hintCalls += 1 }

    /// A realistic bar: Apple, File (with a nested and a lazy submenu), Edit, View, Window.
    static func typicalNotesApp() -> FakeMenuSource {
        let source = FakeMenuSource()
        source.menuBarItem("Apple", [source.item("About Notes"), source.separator(), source.item("Quit Notes", char: "Q")])
        source.menuBarItem("File", [
            source.item("New Note", char: "N"),
            source.item("Save", char: "S"),
            source.separator(),
            source.submenu("Share", [source.item("Mail"), source.item("Messages")]),
            source.lazySubmenu("Export"),
            source.item("Move to Trash", char: "", key: 51),
        ])
        source.menuBarItem("Edit", [
            source.item("Undo", enabled: false, char: "Z"), source.item("Copy", char: "C"),
            source.item("Select All", char: "A"),
        ])
        source.menuBarItem("View", [source.item("Show Sidebar", char: "S", modifiers: 4), source.item("Zoom In", char: "+")])
        source.menuBarItem("Window", [source.item("Minimize", char: "M")])
        return source
    }
}

@Suite("Menu indexer")
struct MenuIndexerAppTests {
    @Test func theWholeBarIsWalkedWithPathsEnabledStateAndShortcuts() {
        let source = FakeMenuSource.typicalNotesApp()
        let result = MenuWalker.walk(source: source, options: .full, now: { 0 }, settle: { _ in })
        let snapshot = MenuWalker.snapshot(from: result)
        let byPath = Dictionary(uniqueKeysWithValues: snapshot.items.map { ($0.path.joined(separator: ">"), $0) })

        let save = byPath["File>Save"]
        #expect(save?.title == "Save")
        #expect(save?.enabled == true)
        #expect(save?.shortcut?.chord == "cmd+s")
        #expect(byPath["Edit>Undo"]?.enabled == false)
        #expect(byPath["Edit>Undo"]?.shortcut?.chord == "cmd+z")
        #expect(byPath["File>Share>Mail"] != nil, "nested submenus are walked")
        #expect(byPath["File>Move to Trash"]?.shortcut?.chord == "cmd+delete", "a virtual key with no char still yields a chord")
        #expect(byPath["View>Show Sidebar"]?.shortcut?.chord == "ctrl+cmd+s")
        #expect(byPath["Apple>About Notes"]?.shortcut == nil)
        #expect(snapshot.items.allSatisfy { !$0.title.isEmpty }, "separators are not items")
        #expect(snapshot.truncated == false)
    }

    @Test func aLazySubmenuIsMarkedNotYetIndexedAndNotInventedAsAnItem() {
        let source = FakeMenuSource.typicalNotesApp()
        let snapshot = MenuWalker.snapshot(from: MenuWalker.walk(source: source, options: .full, now: { 0 }, settle: { _ in }))
        #expect(snapshot.lazySubmenus == [["File", "Export"]])
        #expect(!snapshot.items.contains { $0.title == "Export" })
    }

    @Test func aMenuItemWithNoSubmenuAtAllIsALeafNotALazySubmenu() {
        let source = FakeMenuSource()
        source.menuBarItem("File", [source.item("Save")])
        let snapshot = MenuWalker.snapshot(from: MenuWalker.walk(source: source, options: .full, now: { 0 }, settle: { _ in }))
        #expect(snapshot.lazySubmenus.isEmpty)
        #expect(snapshot.items.map(\.title) == ["Save"])
    }

    @Test func anEmptyBarGetsTheElectronHintOnceThenIsReadAgain() {
        let source = FakeMenuSource()
        source.hiddenUntilHint = true
        source.menuBarItem("File", [source.item("Save")])
        var settled: [TimeInterval] = []
        let result = MenuWalker.walk(source: source, options: .full, now: { 0 }, settle: { settled.append($0) })
        #expect(source.hintCalls == 1)
        #expect(settled.count == 1)
        #expect(result.items.map(\.title) == ["Save"])
    }

    @Test func aBarThatIsAlreadyPopulatedNeverGetsTheHint() {
        let source = FakeMenuSource.typicalNotesApp()
        _ = MenuWalker.walk(source: source, options: .full, now: { 0 }, settle: { _ in })
        #expect(source.hintCalls == 0)
    }

    @Test func theCommandBarModeNeverSetsTheHintSoItBehavesAsBefore() {
        let source = FakeMenuSource()
        source.hiddenUntilHint = true
        source.menuBarItem("File", [source.item("Save")])
        let entries = MenuWalker.commandBarEntries(source: source)
        #expect(entries.isEmpty)
        #expect(source.hintCalls == 0)
    }

    @Test func theWalkStopsAtItsDeadlineAndSaysItWasTruncated() {
        let source = FakeMenuSource.typicalNotesApp()
        var clock = 0.0
        var options = MenuWalkOptions.full
        options.deadlineSeconds = 0.003
        let result = MenuWalker.walk(source: source, options: options, now: { clock += 0.001; return clock }, settle: { _ in })
        #expect(result.truncated)
        #expect(result.items.count < 12)
    }

    @Test func theItemBudgetTruncates() {
        let source = FakeMenuSource.typicalNotesApp()
        var options = MenuWalkOptions.full
        options.itemBudget = 3
        let result = MenuWalker.walk(source: source, options: options, now: { 0 }, settle: { _ in })
        #expect(result.items.count == 3)
        #expect(result.truncated)
    }

    @Test func duplicateTitlesInOnePathGetDistinctIDs() {
        let source = FakeMenuSource()
        source.menuBarItem("File", [source.item("Open"), source.item("Open")])
        let snapshot = MenuWalker.snapshot(from: MenuWalker.walk(source: source, options: .full, now: { 0 }, settle: { _ in }))
        #expect(Set(snapshot.items.map(\.id)).count == 2)
    }

    // MARK: CommandBarController behaviour is unchanged

    /// The algorithm that lived in `CommandBarController.readFrontAppMenuItemsOffMain` before the extraction,
    /// copied here over the same fake tree so the two can be compared item for item.
    private func legacyReference(_ source: FakeMenuSource) -> [(id: String, title: String, subtitle: String)] {
        var out: [(id: String, title: String, subtitle: String)] = []
        func collect(_ children: [Int], trail: [String], budget: Int) {
            guard out.count < budget, trail.count <= 3 else { return }
            for child in children {
                if out.count >= budget { break }
                let title = source.title(of: child).trimmingCharacters(in: .whitespacesAndNewlines)
                let sub = source.children(of: child)
                if !sub.isEmpty {
                    collect(sub, trail: title.isEmpty ? trail : trail + [title], budget: budget)
                } else if !title.isEmpty, !trail.isEmpty {
                    out.append((id: "menu:\(out.count):\(title)", title: title, subtitle: trail.joined(separator: " > ")))
                }
            }
        }
        collect(source.menuBarChildren(), trail: [], budget: 80)
        return out
    }

    @Test func commandBarEntriesMatchTheOriginalWalkOnATypicalApp() {
        let source = FakeMenuSource.typicalNotesApp()
        let reference = legacyReference(source)
        let entries = MenuWalker.commandBarEntries(source: source)
        #expect(!reference.isEmpty)
        #expect(entries.map(\.item.id) == reference.map(\.id))
        #expect(entries.map(\.item.title) == reference.map(\.title))
        #expect(entries.map(\.item.subtitle) == reference.map(\.subtitle))
        #expect(entries.allSatisfy { $0.item.category == .menuItem && $0.item.symbol == "menubar.rectangle" })
        #expect(entries.allSatisfy { $0.item.payload == $0.item.id })
        #expect(entries.first { $0.item.title == "Show Sidebar" }?.item.keywords == "View")
    }

    @Test func commandBarEntriesMatchTheOriginalWalkWhenTheBudgetAndDepthCutOff() {
        let source = FakeMenuSource()
        // 100 items in one menu: the budget of 80 cuts it. Plus a chain 5 submenus deep: depth 3 cuts it.
        source.menuBarItem("Big", (0..<100).map { source.item("Item \($0)") })
        var deep = source.item("Deepest")
        for level in stride(from: 4, through: 1, by: -1) { deep = source.submenu("Level \(level)", [deep]) }
        source.menuBarItem("Deep", [deep])
        let reference = legacyReference(source)
        let entries = MenuWalker.commandBarEntries(source: source)
        #expect(reference.count == 80)
        #expect(entries.map(\.item.id) == reference.map(\.id))
        #expect(entries.map(\.item.subtitle) == reference.map(\.subtitle))
    }

    @Test func commandBarEntriesReadOnlyTheTitleAndChildrenOfEachNodeAsBefore() {
        let source = FakeMenuSource.typicalNotesApp()
        _ = MenuWalker.commandBarEntries(source: source)
        #expect(source.attributeReads == 0, "no extra Accessibility reads for the command bar")
        #expect(source.titleReads > 0 && source.childReads > 0)
    }

    @Test func commandBarKeepsDisabledItemsAndDropsEmptyTitles() {
        let source = FakeMenuSource.typicalNotesApp()
        let titles = MenuWalker.commandBarEntries(source: source).map(\.item.title)
        #expect(titles.contains("Undo"))
        #expect(!titles.contains(""))
    }

    // MARK: Cache

    private func outcome(_ titles: [String]) -> MenuWalkOutcome {
        let items = titles.map { MenuAffordance(id: "menu:\($0)", title: $0, path: ["File", $0], enabled: true, shortcut: nil) }
        return MenuWalkOutcome(
            snapshot: MenuIndexSnapshot(items: items, lazySubmenus: [], truncated: false),
            handles: Dictionary(uniqueKeysWithValues: items.map { ($0.id, FakeMenuSource.FakeHandle(enabled: true) as any MenuItemHandle) })
        )
    }

    @Test func theIndexIsCachedPerBundleIDAndVersion() async {
        let walks = WalkCounter()
        let indexer = MenuIndexer(walker: { _ in walks.increment(); return self.outcome(["Save"]) }, isSecureInputActive: { false })
        let first = await indexer.index(pid: 10, bundleID: "com.example.notes", version: "1.0")
        let second = await indexer.index(pid: 10, bundleID: "com.example.notes", version: "1.0")
        #expect(first == second)
        #expect(walks.value == 1, "the second activation is a cache hit")
        _ = await indexer.index(pid: 10, bundleID: "com.example.notes", version: "1.1")
        #expect(walks.value == 2, "a new version walks again")
        _ = await indexer.index(pid: 10, bundleID: "com.example.other", version: "1.0")
        #expect(walks.value == 3, "another app walks")
    }

    @Test func aRelaunchedAppGetsAFreshWalkBecauseItsElementsAreNewProcessHandles() async {
        let walks = WalkCounter()
        let indexer = MenuIndexer(walker: { _ in walks.increment(); return self.outcome(["Save"]) }, isSecureInputActive: { false })
        _ = await indexer.index(pid: 10, bundleID: "com.example.notes", version: "1.0")
        _ = await indexer.index(pid: 11, bundleID: "com.example.notes", version: "1.0")
        #expect(walks.value == 2)
    }

    @Test func forceWalksAgain() async {
        let walks = WalkCounter()
        let indexer = MenuIndexer(walker: { _ in walks.increment(); return self.outcome(["Save"]) }, isSecureInputActive: { false })
        _ = await indexer.index(pid: 10, bundleID: "a", version: "1")
        _ = await indexer.index(pid: 10, bundleID: "a", version: "1", force: true)
        #expect(walks.value == 2)
    }

    @Test func aFailedWalkIsNotCached() async {
        let walks = WalkCounter()
        let indexer = MenuIndexer(walker: { _ in walks.increment(); return nil }, isSecureInputActive: { false })
        #expect(await indexer.index(pid: 10, bundleID: "a", version: "1") == nil)
        #expect(await indexer.index(pid: 10, bundleID: "a", version: "1") == nil)
        #expect(walks.value == 2)
    }

    @Test func theEnabledStateIsReReadFromTheLiveHandleNotTheCache() async {
        let walked = outcome(["Save"])
        let handle = walked.handles["menu:Save"] as? FakeMenuSource.FakeHandle
        let indexer = MenuIndexer(walker: { _ in walked }, isSecureInputActive: { false })
        _ = await indexer.index(pid: 10, bundleID: "a", version: "1")
        #expect(indexer.isEnabled(pid: 10, itemID: "menu:Save") == true)
        handle?.enabled = false
        #expect(indexer.isEnabled(pid: 10, itemID: "menu:Save") == false)
        handle?.enabled = nil
        #expect(indexer.isEnabled(pid: 10, itemID: "menu:Save") == nil)
        #expect(indexer.isEnabled(pid: 10, itemID: "menu:Missing") == nil)
        #expect(indexer.isEnabled(pid: 99, itemID: "menu:Save") == nil, "handles belong to one process")
        #expect(indexer.press(pid: 10, itemID: "menu:Save"))
        #expect(handle?.pressCount == 1)
    }

    @Test func aGraphIsBuiltFromTheCachedSnapshotForTheSameKey() async {
        let indexer = MenuIndexer(walker: { _ in self.outcome(["Save"]) }, isSecureInputActive: { false })
        let graph = await indexer.graph(pid: 10, bundleID: "com.example.notes", version: "2.0", userShortcutNames: ["Resize Images"])
        #expect(graph?.bundleID == "com.example.notes")
        #expect(graph?.version == "2.0")
        #expect(graph?.menuItems.map(\.title) == ["Save"])
        #expect(graph?.userShortcutNames == ["Resize Images"])
    }

    // MARK: Timing (synthetic tree, CPU only: not Accessibility latency)

    @Test func walkingAnEightHundredItemBarReadsEachNodeOnceAndReportsItsTime() {
        let source = FakeMenuSource()
        for menu in 0..<10 {
            source.menuBarItem("Menu \(menu)", (0..<80).map { source.item("Command \(menu)-\($0)", char: "A") })
        }
        let clock = ContinuousClock()
        var count = 0
        let elapsed = clock.measure {
            let result = MenuWalker.walk(source: source, options: .full, now: { ProcessInfo.processInfo.systemUptime }, settle: { _ in })
            count = MenuWalker.snapshot(from: result).items.count
        }
        let ms = Double(elapsed.components.attoseconds) / 1e15 + Double(elapsed.components.seconds) * 1000
        print("menu index timing (report only): \(count) items walked in \(ms) ms (synthetic tree, walker CPU only)")
        #expect(count == 800)
        #expect(source.childReads <= source.nodes.count, "each node is read at most once: the walk is linear")
    }

    @Test func lookingUpAnItemInAnEightHundredItemGraphResolvesEveryTimeAndReportsItsTime() {
        let source = FakeMenuSource()
        for menu in 0..<10 {
            source.menuBarItem("Menu \(menu)", (0..<80).map { source.item("Command \(menu)-\($0)", char: "A") })
        }
        let result = MenuWalker.walk(source: source, options: .full, now: { ProcessInfo.processInfo.systemUptime }, settle: { _ in })
        let graph = AffordanceGraph(bundleID: "com.example.notes", version: "1.0", snapshot: MenuWalker.snapshot(from: result), userShortcutNames: [])
        let intent = AffordanceIntent(name: "Command 9-79")
        let target = AffordanceTarget(bundleID: "com.example.notes", pid: 4242)
        let iterations = 500
        var resolved = 0
        let clock = ContinuousClock()
        let elapsed = clock.measure {
            for _ in 0..<iterations where AffordanceResolver.resolve(intent: intent, target: target, graph: graph).steps.count > 0 { resolved += 1 }
        }
        let microseconds = (Double(elapsed.components.attoseconds) / 1e12 + Double(elapsed.components.seconds) * 1e6) / Double(iterations)
        print("menu index timing (report only): resolving one title against \(graph.menuItems.count) items = \(microseconds) us each (synthetic graph, CPU only)")
        #expect(graph.menuItems.count == 800)
        #expect(resolved == iterations)
    }
}

final class WalkCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var stored = 0
    func increment() { lock.lock(); stored += 1; lock.unlock() }
    var value: Int { lock.lock(); defer { lock.unlock() }; return stored }
}
