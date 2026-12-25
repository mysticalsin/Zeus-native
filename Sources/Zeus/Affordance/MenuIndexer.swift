import AppKit
import ApplicationServices
import Carbon.HIToolbox
import Foundation
import ZeusCore

/// One menu node's attributes, read in a single Accessibility call when the walk needs details.
struct MenuNodeAttributes: Equatable, Sendable {
    var role = ""
    var title = ""
    var enabled = true
    var cmdChar = ""
    var cmdModifiers = 0
    var cmdVirtualKey: Int?
}

/// A live menu item that can be re-read and pressed. Handles are tied to one process, so a relaunched app
/// needs a fresh walk.
protocol MenuItemHandle: Sendable {
    func readEnabled() -> Bool?
    /// Title, enabled state, alternate flag and key equivalent, read from the live element.
    func readState() -> MenuLiveState?
    func press() -> Bool
}

/// Where the walker reads a menu tree from: Accessibility in the app, an in-memory tree in tests.
protocol MenuTreeSource {
    associatedtype Node
    /// The top-level children of the menu bar. Empty when the app has none (or has not exposed them yet).
    func menuBarChildren() -> [Node]
    func children(of node: Node) -> [Node]
    func title(of node: Node) -> String
    func attributes(of node: Node) -> MenuNodeAttributes
    func handle(for node: Node) -> any MenuItemHandle
    /// Electron and Chromium apps build their Accessibility tree only after this hint.
    func enableManualAccessibility()
}

struct MenuWalkOptions {
    var itemBudget: Int
    var maxTrailDepth: Int
    /// Read role, enabled state and key equivalent for each item, and report lazy submenus.
    var readDetails: Bool
    var deadlineSeconds: Double?
    var enableManualAccessibilityWhenEmpty: Bool

    /// Exactly what the command bar always did: titles and children only, 80 items, three levels, no hint.
    static let commandBar = MenuWalkOptions(
        itemBudget: 80, maxTrailDepth: 3, readDetails: false, deadlineSeconds: nil, enableManualAccessibilityWhenEmpty: false
    )

    /// The whole bar, with details, a time limit and the Electron hint.
    static let full = MenuWalkOptions(
        itemBudget: 2000, maxTrailDepth: 6, readDetails: true, deadlineSeconds: 1.5, enableManualAccessibilityWhenEmpty: true
    )
}

struct WalkedMenuItem<Node> {
    let path: [String]
    let title: String
    let attributes: MenuNodeAttributes?
    let node: Node
}

struct MenuWalkResult<Node> {
    var items: [WalkedMenuItem<Node>] = []
    var lazySubmenus: [[String]] = []
    var truncated = false
}

/// Everything one walk produced that the cache and the dispatcher keep.
struct MenuWalkOutcome: Sendable {
    let snapshot: MenuIndexSnapshot
    let handles: [String: any MenuItemHandle]
}

enum MenuWalker {
    static func walk<Source: MenuTreeSource>(
        source: Source,
        options: MenuWalkOptions,
        now: () -> Double = { ProcessInfo.processInfo.systemUptime },
        settle: (TimeInterval) -> Void = { Thread.sleep(forTimeInterval: $0) }
    ) -> MenuWalkResult<Source.Node> {
        var roots = source.menuBarChildren()
        if roots.isEmpty, options.enableManualAccessibilityWhenEmpty {
            source.enableManualAccessibility()
            settle(0.15)
            roots = source.menuBarChildren()
        }
        var result = MenuWalkResult<Source.Node>()
        let started = now()

        func pastDeadline() -> Bool {
            guard let limit = options.deadlineSeconds else { return false }
            return now() - started > limit
        }

        func collect(_ children: [Source.Node], trail: [String]) {
            guard result.items.count < options.itemBudget, trail.count <= options.maxTrailDepth else { return }
            for child in children {
                if result.items.count >= options.itemBudget { result.truncated = true; break }
                if pastDeadline() { result.truncated = true; break }
                var attributes: MenuNodeAttributes?
                let title: String
                if options.readDetails {
                    let read = source.attributes(of: child)
                    attributes = read
                    title = read.title.trimmingCharacters(in: .whitespacesAndNewlines)
                } else {
                    title = source.title(of: child).trimmingCharacters(in: .whitespacesAndNewlines)
                }
                let subChildren = source.children(of: child)
                // An AXMenu container carries no name of its own; its title would repeat the parent's.
                let isMenuContainer = attributes?.role == "AXMenu"
                let name = isMenuContainer ? "" : title
                if !subChildren.isEmpty {
                    collect(subChildren, trail: name.isEmpty ? trail : trail + [name])
                } else if isMenuContainer {
                    // A submenu the app fills only when opened: known to exist, not yet indexed.
                    if !trail.isEmpty { result.lazySubmenus.append(trail) }
                } else if !name.isEmpty, !trail.isEmpty {
                    result.items.append(WalkedMenuItem(path: trail + [name], title: name, attributes: attributes, node: child))
                }
            }
        }
        collect(roots, trail: [])
        return result
    }

    /// The command bar's entries: the same ids, titles and subtitles the old inline walk produced.
    static func commandBarEntries<Source: MenuTreeSource>(
        source: Source
    ) -> [(item: CommandBarEngine.Item, node: Source.Node)] {
        let result = walk(source: source, options: .commandBar)
        return result.items.enumerated().map { offset, walked in
            let trail = walked.path.dropLast()
            let id = "menu:\(offset):\(walked.title)"
            let item = CommandBarEngine.Item(
                id: id,
                category: .menuItem,
                title: walked.title,
                subtitle: trail.joined(separator: " > "),
                keywords: trail.joined(separator: " "),
                symbol: "menubar.rectangle",
                payload: id
            )
            return (item, walked.node)
        }
    }

    /// Affordances for each walked item, with ids unique within the snapshot.
    static func affordances<Node>(from result: MenuWalkResult<Node>) -> [MenuAffordance] {
        var used: [String: Int] = [:]
        return result.items.map { walked in
            let base = "menu:" + walked.path.joined(separator: " > ")
            let seen = used[base, default: 0] + 1
            used[base] = seen
            let attributes = walked.attributes ?? MenuNodeAttributes()
            let shortcut = MenuKeyShortcut(char: attributes.cmdChar, modifierMask: attributes.cmdModifiers, virtualKey: attributes.cmdVirtualKey)
            return MenuAffordance(
                id: seen == 1 ? base : "\(base)#\(seen)", title: walked.title, path: walked.path,
                enabled: attributes.enabled, shortcut: shortcut.chord == nil ? nil : shortcut
            )
        }
    }

    static func snapshot<Node>(from result: MenuWalkResult<Node>) -> MenuIndexSnapshot {
        MenuIndexSnapshot(items: affordances(from: result), lazySubmenus: result.lazySubmenus, truncated: result.truncated)
    }

    static func outcome<Source: MenuTreeSource>(source: Source, result: MenuWalkResult<Source.Node>) -> MenuWalkOutcome {
        let items = affordances(from: result)
        var handles: [String: any MenuItemHandle] = [:]
        for (affordance, walked) in zip(items, result.items) { handles[affordance.id] = source.handle(for: walked.node) }
        return MenuWalkOutcome(
            snapshot: MenuIndexSnapshot(items: items, lazySubmenus: result.lazySubmenus, truncated: result.truncated),
            handles: handles
        )
    }
}

// MARK: Accessibility source

struct SendableAXMenuElement: @unchecked Sendable {
    let raw: AXUIElement
}

struct AXMenuItemHandle: MenuItemHandle {
    let element: SendableAXMenuElement

    func readEnabled() -> Bool? {
        var raw: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element.raw, kAXEnabledAttribute as CFString, &raw) == .success else { return nil }
        return raw as? Bool
    }

    func readState() -> MenuLiveState? {
        let names = [
            kAXTitleAttribute, kAXEnabledAttribute, kAXMenuItemCmdCharAttribute, kAXMenuItemCmdModifiersAttribute,
            kAXMenuItemCmdVirtualKeyAttribute, "AXMenuItemPrimaryUIElement",
        ]
        var rawValues: CFArray?
        guard AXUIElementCopyMultipleAttributeValues(element.raw, names as CFArray, AXCopyMultipleAttributeOptions(rawValue: 0), &rawValues) == .success,
              let values = rawValues as? [Any], values.count == names.count, let enabled = values[1] as? Bool else { return nil }
        let shortcut = MenuKeyShortcut(
            char: values[2] as? String ?? "", modifierMask: (values[3] as? NSNumber)?.intValue ?? 0,
            virtualKey: (values[4] as? NSNumber)?.intValue
        )
        // An alternate item points at the primary item it replaces while a modifier key is held.
        let isAlternate = !(values[5] is NSNull) && CFGetTypeID(values[5] as CFTypeRef) == AXUIElementGetTypeID()
        return MenuLiveState(title: values[0] as? String ?? "", enabled: enabled, isAlternate: isAlternate, shortcut: shortcut.chord)
    }

    func press() -> Bool {
        AXUIElementPerformAction(element.raw, kAXPressAction as CFString) == .success
    }
}

/// Reads a running app's menu bar through Accessibility. Messaging is capped at 200 ms per call, as the
/// command bar always did, so a hung app cannot stall the walk.
struct AXMenuSource: MenuTreeSource {
    typealias Node = SendableAXMenuElement
    private let app: AXUIElement

    init(pid: pid_t) {
        app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.2)
    }

    func menuBarChildren() -> [SendableAXMenuElement] {
        var rawBar: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXMenuBarAttribute as CFString, &rawBar) == .success,
              let bar = rawBar, CFGetTypeID(bar) == AXUIElementGetTypeID() else { return [] }
        let menuBar = bar as! AXUIElement // swiftlint:disable:this force_cast
        return children(of: SendableAXMenuElement(raw: menuBar))
    }

    func children(of node: SendableAXMenuElement) -> [SendableAXMenuElement] {
        var rawChildren: CFTypeRef?
        guard AXUIElementCopyAttributeValue(node.raw, kAXChildrenAttribute as CFString, &rawChildren) == .success,
              let elements = rawChildren as? [AXUIElement] else { return [] }
        return elements.map(SendableAXMenuElement.init)
    }

    func title(of node: SendableAXMenuElement) -> String {
        var rawTitle: CFTypeRef?
        return (AXUIElementCopyAttributeValue(node.raw, kAXTitleAttribute as CFString, &rawTitle) == .success ? rawTitle as? String : nil) ?? ""
    }

    /// One Accessibility call for all six attributes, instead of six.
    func attributes(of node: SendableAXMenuElement) -> MenuNodeAttributes {
        let names = [
            kAXRoleAttribute, kAXTitleAttribute, kAXEnabledAttribute,
            kAXMenuItemCmdCharAttribute, kAXMenuItemCmdModifiersAttribute, kAXMenuItemCmdVirtualKeyAttribute,
        ]
        var rawValues: CFArray?
        guard AXUIElementCopyMultipleAttributeValues(node.raw, names as CFArray, AXCopyMultipleAttributeOptions(rawValue: 0), &rawValues) == .success,
              let values = rawValues as? [Any], values.count == names.count else { return MenuNodeAttributes() }
        var attributes = MenuNodeAttributes()
        attributes.role = values[0] as? String ?? ""
        attributes.title = values[1] as? String ?? ""
        attributes.enabled = values[2] as? Bool ?? true
        attributes.cmdChar = values[3] as? String ?? ""
        attributes.cmdModifiers = (values[4] as? NSNumber)?.intValue ?? 0
        attributes.cmdVirtualKey = (values[5] as? NSNumber)?.intValue
        return attributes
    }

    func handle(for node: SendableAXMenuElement) -> any MenuItemHandle { AXMenuItemHandle(element: node) }

    func enableManualAccessibility() {
        AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue)
    }
}

// MARK: Cache and indexer

/// Menus change with app state, but their structure rarely changes inside one app version. The structure is
/// cached per bundle id and version; the enabled state is always re-read at dispatch.
final class MenuIndexer: @unchecked Sendable {
    struct CacheKey: Hashable, Sendable {
        let bundleID: String
        let version: String
    }

    typealias Walker = @Sendable (pid_t) -> MenuWalkOutcome?

    static let shared = MenuIndexer()

    private struct InFlightWalk {
        let pid: pid_t
        let generation: UInt64
        let task: Task<MenuWalkOutcome?, Never>
    }

    private let walker: Walker
    private let lock = NSLock()
    private var snapshots: [CacheKey: MenuIndexSnapshot] = [:]
    private var walkedPID: [CacheKey: pid_t] = [:]
    private var handlesByPID: [pid_t: [String: any MenuItemHandle]] = [:]
    private var inFlight: [CacheKey: InFlightWalk] = [:]
    private var generations: [CacheKey: UInt64] = [:]
    private var pidGenerations: [pid_t: UInt64] = [:]
    private var nextGeneration: UInt64 = 1
    private var activationObserver: NSObjectProtocol?
    private var terminationObserver: NSObjectProtocol?

    private let isSecureInputActive: @Sendable () -> Bool

    init(
        walker: @escaping Walker = MenuIndexer.walkWithAccessibility,
        isSecureInputActive: @escaping @Sendable () -> Bool = { IsSecureEventInputEnabled() }
    ) {
        self.walker = walker
        self.isSecureInputActive = isSecureInputActive
    }

    /// Apps whose menus are never walked: password managers, authenticators and the keychain. Walking reads
    /// titles of live elements in an app that holds secrets, and nothing here needs them.
    static func isExcludedFromIndexing(bundleID: String) -> Bool {
        let lowered = bundleID.lowercased()
        let exact: Set<String> = ["com.apple.keychainaccess", "com.apple.passwords"]
        let fragments = [
            "1password", "onepassword", "bitwarden", "vaultwarden", "lastpass", "keepass", "macpass",
            "dashlane", "enpass", "nordpass", "keeper", "protonpass", "proton.pass", "strongbox",
            "authy", "authenticator", "yubico", "roboform", "msecure", "buttercup", "pcloud.pass",
        ]
        return exact.contains(lowered) || fragments.contains { lowered.contains($0) }
    }

    private func bumpGenerationLocked(for key: CacheKey) -> UInt64 {
        let gen = nextGeneration
        nextGeneration &+= 1
        generations[key] = gen
        return gen
    }

    private func bumpPIDGenerationLocked(for pid: pid_t) -> UInt64 {
        let gen = nextGeneration
        nextGeneration &+= 1
        pidGenerations[pid] = gen
        return gen
    }

    /// Drops everything kept for a process that has gone: its handles point at dead elements, and any
    /// in-flight walk for that process is invalidated so it cannot repopulate stale state.
    func forget(pid: pid_t) {
        lock.lock(); defer { lock.unlock() }
        _ = bumpPIDGenerationLocked(for: pid)
        handlesByPID[pid] = nil
        for (key, walked) in walkedPID where walked == pid {
            _ = bumpGenerationLocked(for: key)
            snapshots[key] = nil
            walkedPID[key] = nil
        }
        for (key, running) in inFlight where running.pid == pid {
            _ = bumpGenerationLocked(for: key)
            running.task.cancel()
            inFlight[key] = nil
        }
    }

    /// Called when an app reports that its menus changed (R2's world model already receives
    /// `kAXMenuOpenedNotification` from its observer hub). Drops cached snapshots, stale handles and any
    /// in-flight walk for that process.
    func menuDidChange(pid: pid_t) {
        lock.lock(); defer { lock.unlock() }
        _ = bumpPIDGenerationLocked(for: pid)
        handlesByPID[pid] = nil
        for (key, walked) in walkedPID where walked == pid {
            _ = bumpGenerationLocked(for: key)
            snapshots[key] = nil
            walkedPID[key] = nil
        }
        for (key, running) in inFlight where running.pid == pid {
            _ = bumpGenerationLocked(for: key)
            running.task.cancel()
            inFlight[key] = nil
        }
    }

    func liveState(pid: pid_t, itemID: String) -> MenuLiveState? { handle(pid: pid, itemID: itemID)?.readState() }

    /// The real walk: the whole bar, off the caller's thread, with details and the Electron hint.
    static func walkWithAccessibility(pid: pid_t) -> MenuWalkOutcome? {
        let source = AXMenuSource(pid: pid)
        let result = MenuWalker.walk(source: source, options: .full)
        guard !result.items.isEmpty || !result.lazySubmenus.isEmpty else { return nil }
        return MenuWalker.outcome(source: source, result: result)
    }

    /// What the command bar shows for the front app. Same behaviour as the walk that used to live in
    /// `CommandBarController`: titles and children only, 80 items, three levels, no Electron hint.
    static func readCommandBarEntries(pid: pid_t) -> [(item: CommandBarEngine.Item, element: SendableAXMenuElement)] {
        MenuWalker.commandBarEntries(source: AXMenuSource(pid: pid)).map { (item: $0.item, element: $0.node) }
    }

    // MARK: Index

    func cachedSnapshot(bundleID: String, version: String) -> MenuIndexSnapshot? {
        lock.lock(); defer { lock.unlock() }
        return snapshots[CacheKey(bundleID: bundleID, version: version)]
    }

    private enum Lookup {
        case cached(MenuIndexSnapshot)
        case walking(task: Task<MenuWalkOutcome?, Never>, generation: UInt64, pidGeneration: UInt64)
    }

    /// Cache check and in-flight bookkeeping under the lock. Kept out of the async method so no lock is held
    /// across a suspension point.
    private func lookupOrStartWalk(key: CacheKey, pid: pid_t, force: Bool) -> Lookup {
        lock.lock(); defer { lock.unlock() }
        // A walk that stopped at its budget or deadline is returned to its caller but never served as complete.
        if !force, let cached = snapshots[key], !cached.truncated, walkedPID[key] == pid { return .cached(cached) }
        let currentPIDGen = pidGenerations[pid] ?? 0
        if !force, let running = inFlight[key], running.pid == pid {
            return .walking(task: running.task, generation: running.generation, pidGeneration: currentPIDGen)
        }
        if let stale = inFlight[key] {
            stale.task.cancel()
        }
        let generation = bumpGenerationLocked(for: key)
        let walker = self.walker
        let task = Task.detached(priority: .userInitiated) { walker(pid) }
        inFlight[key] = InFlightWalk(pid: pid, generation: generation, task: task)
        return .walking(task: task, generation: generation, pidGeneration: currentPIDGen)
    }

    private func store(_ outcome: MenuWalkOutcome?, key: CacheKey, pid: pid_t, generation: UInt64, pidGeneration: UInt64) -> MenuIndexSnapshot? {
        let secureActive = isSecureInputActive()
        lock.lock(); defer { lock.unlock() }
        if inFlight[key]?.generation == generation { inFlight[key] = nil }
        guard !secureActive else { return nil }
        guard generations[key] == generation, (pidGenerations[pid] ?? 0) == pidGeneration else { return nil }
        guard let outcome else { return nil }
        snapshots[key] = outcome.snapshot
        walkedPID[key] = pid
        handlesByPID[pid] = outcome.handles
        return outcome.snapshot
    }

    /// The index for this app, walked off the main thread unless it is already cached for this version and
    /// this process. A failed walk is not cached.
    func index(pid: pid_t, bundleID: String, version: String, force: Bool = false) async -> MenuIndexSnapshot? {
        guard !Self.isExcludedFromIndexing(bundleID: bundleID) else { return nil }
        // Secure event input is on while a password field has focus somewhere: leave every app's menus alone.
        guard !isSecureInputActive() else { return nil }
        let key = CacheKey(bundleID: bundleID, version: version)
        switch lookupOrStartWalk(key: key, pid: pid, force: force) {
        case .cached(let snapshot):
            return snapshot
        case .walking(let task, let generation, let pidGeneration):
            let outcome = await task.value
            return store(outcome, key: key, pid: pid, generation: generation, pidGeneration: pidGeneration)
        }
    }

    func graph(pid: pid_t, bundleID: String, version: String, userShortcutNames: [String]) async -> AffordanceGraph? {
        guard let snapshot = await index(pid: pid, bundleID: bundleID, version: version) else { return nil }
        return AffordanceGraph(bundleID: bundleID, version: version, snapshot: snapshot, userShortcutNames: userShortcutNames)
    }

    func invalidate(bundleID: String) {
        lock.lock(); defer { lock.unlock() }
        for key in Array(snapshots.keys) where key.bundleID == bundleID {
            _ = bumpGenerationLocked(for: key)
            if let pid = walkedPID[key] { handlesByPID[pid] = nil }
            snapshots[key] = nil
            walkedPID[key] = nil
        }
        for (key, running) in inFlight where key.bundleID == bundleID {
            _ = bumpGenerationLocked(for: key)
            running.task.cancel()
            inFlight[key] = nil
        }
    }

    // MARK: Dispatch-time reads

    private func handle(pid: pid_t, itemID: String) -> (any MenuItemHandle)? {
        lock.lock(); defer { lock.unlock() }
        return handlesByPID[pid]?[itemID]
    }

    /// The item's enabled state, read from the live element now. `nil` when it cannot be read.
    func isEnabled(pid: pid_t, itemID: String) -> Bool? {
        handle(pid: pid, itemID: itemID)?.readEnabled()
    }

    func press(pid: pid_t, itemID: String) -> Bool {
        handle(pid: pid, itemID: itemID)?.press() ?? false
    }

    /// An item inside a lazy submenu was never indexed, so it is found fresh by walking its path.
    func liveHandle(pid: pid_t, path: [String]) -> (any MenuItemHandle)? {
        let source = AXMenuSource(pid: pid)
        func descend(_ nodes: [SendableAXMenuElement], remaining: ArraySlice<String>) -> SendableAXMenuElement? {
            guard let wanted = remaining.first?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() else { return nil }
            for node in nodes {
                let attributes = source.attributes(of: node)
                let children = source.children(of: node)
                if attributes.role == "AXMenu" {
                    if let found = descend(children, remaining: remaining) { return found }
                    continue
                }
                guard attributes.title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == wanted else { continue }
                if remaining.count == 1 { return node }
                if let found = descend(children, remaining: remaining.dropFirst()) { return found }
            }
            return nil
        }
        return descend(source.menuBarChildren(), remaining: path[...]).map { AXMenuItemHandle(element: $0) }
    }

    // MARK: Activation

    /// Starts indexing each app as it comes to the front. Not called yet: the executor wiring starts it.
    @MainActor
    func start() {
        guard activationObserver == nil else { return }
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] notification in
            // Read the app out of the notification here: the notification itself cannot cross into the
            // main-actor closure under strict concurrency.
            guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  let bundleID = app.bundleIdentifier else { return }
            let pid = app.processIdentifier
            let version = Self.version(of: app)
            // Delivered on the main queue, so the main-actor Accessibility gate can be read here.
            MainActor.assumeIsolated {
                guard let self, AccessibilityGate.trusted,
                      pid != ProcessInfo.processInfo.processIdentifier else { return }
                Task.detached(priority: .utility) { _ = await self.index(pid: pid, bundleID: bundleID, version: version) }
            }
        }
        // A terminated app's handles and cached snapshot are dropped, so nothing grows for the life of Zeus.
        terminationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main
        ) { [weak self] notification in
            guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            self?.forget(pid: app.processIdentifier)
        }
    }

    @MainActor
    func stop() {
        if let activationObserver { NSWorkspace.shared.notificationCenter.removeObserver(activationObserver) }
        activationObserver = nil
        if let terminationObserver { NSWorkspace.shared.notificationCenter.removeObserver(terminationObserver) }
        terminationObserver = nil
    }

    static func version(of app: NSRunningApplication) -> String {
        guard let url = app.bundleURL, let info = Bundle(url: url)?.infoDictionary else { return "0" }
        let parts = [info["CFBundleShortVersionString"] as? String, info["CFBundleVersion"] as? String]
            .compactMap { $0 }.filter { !$0.isEmpty }
        return parts.isEmpty ? "0" : parts.joined(separator: ".")
    }
}

/// The actuator's menu backend, reading and pressing through the indexer's live Accessibility handles.
@MainActor
final class AXMenuBackend: AffordanceMenuBackend {
    private let indexer: MenuIndexer
    init(indexer: MenuIndexer = .shared) { self.indexer = indexer }

    // Accessibility calls block (up to the 200 ms messaging timeout each, and `liveHandle` walks menus), so they
    // run on a detached task and the main actor is free while they wait.
    func liveState(pid: Int32, itemID: String?, path: [String]) async -> MenuLiveState? {
        let indexer = self.indexer
        return await Task.detached(priority: .userInitiated) {
            if let itemID { return indexer.liveState(pid: pid, itemID: itemID) }
            return indexer.liveHandle(pid: pid, path: path)?.readState()
        }.value
    }

    func press(pid: Int32, itemID: String?, path: [String]) async -> Bool {
        let indexer = self.indexer
        return await Task.detached(priority: .userInitiated) {
            if let itemID { return indexer.press(pid: pid, itemID: itemID) }
            return indexer.liveHandle(pid: pid, path: path)?.press() ?? false
        }.value
    }
}
