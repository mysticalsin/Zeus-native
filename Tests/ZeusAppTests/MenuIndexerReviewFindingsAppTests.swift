import Foundation
import Testing
import ZeusCore
@testable import Zeus

/// Review finding 13: the indexer keeps no stale or partial state, leaves password apps alone, and never
/// blocks the main actor on Accessibility.
@Suite("Menu indexer review findings")
struct MenuIndexerReviewFindingsAppTests {
    private func outcome(_ titles: [String], truncated: Bool = false) -> MenuWalkOutcome {
        let items = titles.map { MenuAffordance(id: "menu:\($0)", title: $0, path: ["File", $0], enabled: true, shortcut: nil) }
        return MenuWalkOutcome(
            snapshot: MenuIndexSnapshot(items: items, lazySubmenus: [], truncated: truncated),
            handles: Dictionary(uniqueKeysWithValues: items.map { ($0.id, FakeMenuSource.FakeHandle(enabled: true) as any MenuItemHandle) })
        )
    }

    @Test func aTruncatedWalkIsReturnedButNeverCachedAsComplete() async {
        let walks = WalkCounter()
        let indexer = MenuIndexer(walker: { _ in
            walks.increment()
            return self.outcome(["Save"], truncated: walks.value == 1)
        }, isSecureInputActive: { false })
        let first = await indexer.index(pid: 10, bundleID: "a", version: "1")
        #expect(first?.truncated == true, "the caller still gets what was walked")
        let second = await indexer.index(pid: 10, bundleID: "a", version: "1")
        #expect(walks.value == 2, "a partial index is walked again the next time")
        #expect(second?.truncated == false)
        _ = await indexer.index(pid: 10, bundleID: "a", version: "1")
        #expect(walks.value == 2, "a complete index is cached")
    }

    @Test func forgettingAProcessDropsItsHandlesAndItsSnapshot() async {
        let indexer = MenuIndexer(walker: { _ in self.outcome(["Save"]) }, isSecureInputActive: { false })
        _ = await indexer.index(pid: 10, bundleID: "a", version: "1")
        #expect(indexer.isEnabled(pid: 10, itemID: "menu:Save") == true)
        indexer.forget(pid: 10)
        #expect(indexer.isEnabled(pid: 10, itemID: "menu:Save") == nil, "a terminated app's handles are not kept")
        #expect(indexer.cachedSnapshot(bundleID: "a", version: "1") == nil)
    }

    @Test func forgettingOneProcessLeavesAnotherAlone() async {
        let indexer = MenuIndexer(walker: { _ in self.outcome(["Save"]) }, isSecureInputActive: { false })
        _ = await indexer.index(pid: 10, bundleID: "a", version: "1")
        _ = await indexer.index(pid: 11, bundleID: "b", version: "1")
        indexer.forget(pid: 10)
        #expect(indexer.isEnabled(pid: 11, itemID: "menu:Save") == true)
        #expect(indexer.cachedSnapshot(bundleID: "b", version: "1") != nil)
    }

    /// The hook R2's world model calls when an app reports a menu change (its AX observer already delivers
    /// `kAXMenuOpenedNotification`). This lane does not edit R2's files, so the wiring is left to the integrator.
    @Test func aMenuChangeNotificationInvalidatesJustThatAppsIndex() async {
        let walks = WalkCounter()
        let indexer = MenuIndexer(walker: { _ in walks.increment(); return self.outcome(["Save"]) }, isSecureInputActive: { false })
        _ = await indexer.index(pid: 10, bundleID: "a", version: "1")
        _ = await indexer.index(pid: 11, bundleID: "b", version: "1")
        indexer.menuDidChange(pid: 10)
        _ = await indexer.index(pid: 11, bundleID: "b", version: "1")
        #expect(walks.value == 2, "the other app stays cached")
        _ = await indexer.index(pid: 10, bundleID: "a", version: "1")
        #expect(walks.value == 3, "the changed app is walked again")
    }

    @Test(arguments: ["com.1password.1password", "com.agilebits.onepassword7", "com.bitwarden.desktop", "com.apple.keychainaccess", "com.apple.Passwords", "org.keepassxc.keepassxc"])
    func aPasswordAppIsNeverWalked(_ bundleID: String) async {
        let walks = WalkCounter()
        let indexer = MenuIndexer(walker: { _ in walks.increment(); return self.outcome(["Save"]) }, isSecureInputActive: { false })
        #expect(MenuIndexer.isExcludedFromIndexing(bundleID: bundleID))
        #expect(await indexer.index(pid: 10, bundleID: bundleID, version: "1") == nil)
        #expect(walks.value == 0)
    }

    @Test func nothingIsWalkedWhileSecureInputIsOn() async {
        let walks = WalkCounter()
        let secure = SecureFlag()
        let indexer = MenuIndexer(walker: { _ in walks.increment(); return self.outcome(["Save"]) }, isSecureInputActive: { secure.value })
        secure.value = true
        #expect(await indexer.index(pid: 10, bundleID: "a", version: "1") == nil)
        #expect(walks.value == 0)
        secure.value = false
        #expect(await indexer.index(pid: 10, bundleID: "a", version: "1") != nil)
        #expect(walks.value == 1)
        #expect(!MenuIndexer.isExcludedFromIndexing(bundleID: "com.apple.Notes"))
    }

    @MainActor
    @Test func theActuatorsMenuReadsAndPressesNeverRunOnTheMainThread() async {
        let walked = outcome(["Save"])
        let handle = walked.handles["menu:Save"] as? FakeMenuSource.FakeHandle
        handle?.title = "Save"
        let indexer = MenuIndexer(walker: { _ in walked }, isSecureInputActive: { false })
        _ = await indexer.index(pid: 10, bundleID: "a", version: "1")
        let backend = AXMenuBackend(indexer: indexer)
        let state = await backend.liveState(pid: 10, itemID: "menu:Save", path: ["File", "Save"])
        #expect(state == MenuLiveState(title: "Save", enabled: true, isAlternate: false, shortcut: nil))
        #expect(await backend.press(pid: 10, itemID: "menu:Save", path: ["File", "Save"]))
        #expect(handle?.callsOnMainThread == [false, false], "blocking Accessibility calls stay off the main actor")
    }
}

final class SecureFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var stored = false
    var value: Bool {
        get { lock.lock(); defer { lock.unlock() }; return stored }
        set { lock.lock(); stored = newValue; lock.unlock() }
    }
}
