import Foundation
import ZeusCore
@testable import Zeus

// Test support for the affordance lane. Everything here is synthetic: menus come from `SyntheticDesktop`,
// Apple Events go to its sink, permissions answer from a script, and no process or script ever runs.

extension SyntheticDesktop {
    /// The synthetic menu bar as an affordance graph, the way the indexer would hand it over.
    func affordanceGraph(
        bundleID: String = "com.example.notes", userShortcuts: [String] = ["Resize Images"], lazy: [[String]] = []
    ) -> AffordanceGraph {
        AffordanceGraph(
            bundleID: bundleID, version: "1.0",
            menuItems: menuBar.map { entry in
                MenuAffordance(
                    id: "menu:" + entry.path.joined(separator: " > "), title: entry.title, path: entry.path,
                    enabled: entry.enabled, shortcut: entry.shortcut.flatMap { MenuKeyShortcut(chord: $0) }
                )
            },
            lazySubmenus: lazy, userShortcutNames: userShortcuts, urlSchemes: []
        )
    }
}

/// Reads and presses items on the synthetic menu bar. The state is read live, so a test can flip it after
/// indexing: the enabled flag on the desk, and the title, alternate flag and key equivalent through the
/// overrides below (the desk's own entries are R2's to change, so these live here).
@MainActor
final class SyntheticMenuBackend: AffordanceMenuBackend {
    let desk: SyntheticDesktop
    private(set) var pressedPaths: [[String]] = []
    private(set) var enabledReads = 0
    var pressSucceeds = true
    /// What the item calls itself now, by the path it was indexed under.
    var liveTitles: [[String]: String] = [:]
    var alternatePaths: Set<[String]> = []
    var liveShortcuts: [[String]: String] = [:]
    init(desk: SyntheticDesktop) { self.desk = desk }

    func liveState(pid: Int32, itemID: String?, path: [String]) async -> MenuLiveState? {
        enabledReads += 1
        guard let entry = desk.menuBar.first(where: { $0.path == path }) else { return nil }
        return MenuLiveState(
            title: liveTitles[path] ?? entry.title, enabled: entry.enabled, isAlternate: alternatePaths.contains(path),
            shortcut: liveShortcuts[path] ?? entry.shortcut
        )
    }

    func press(pid: Int32, itemID: String?, path: [String]) async -> Bool {
        guard pressSucceeds, desk.enabledMenuItem(path: path) != nil else { return false }
        pressedPaths.append(path)
        desk.emit(.menuOpened(path.joined(separator: ">")))
        return true
    }
}

@MainActor
final class RecordingKeyPoster: AffordanceKeyPoster, AffordancePidPoster {
    /// The process that has keyboard focus. Tests move it to simulate another app coming to the front.
    var frontmostPID: Int32? = 4242
    private(set) var chords: [String] = []
    private(set) var pidPosts: [(pid: Int32, chord: String?, text: String?)] = []
    func postChord(_ chord: String) throws { chords.append(chord) }
    func postToPid(pid: Int32, chord: String?, text: String?) throws { pidPosts.append((pid, chord, text)) }
}

@MainActor
final class RecordingAXBackend: AffordanceAXBackend {
    private(set) var performed: [(elementID: String, action: String, value: String?)] = []
    func perform(elementID: String, action: String, value: String?) async -> Bool {
        performed.append((elementID, action, value))
        return true
    }
}

@MainActor
final class RecordingURLOpener: AffordanceURLOpener {
    private(set) var opened: [URL] = []
    func open(_ url: URL) async -> Bool { opened.append(url); return true }
}

@MainActor
final class RecordingFileOperator: AffordanceFileOperating {
    private(set) var operations: [AffordanceFileOperation] = []
    func perform(_ operation: AffordanceFileOperation) async throws -> AffordanceFileReceipt {
        operations.append(operation)
        return AffordanceFileReceipt(originalURL: URL(fileURLWithPath: "/tmp/synthetic"), restoreURL: nil, inverse: nil)
    }
}

@MainActor
final class FakeShortcutRunner: AffordanceShortcutRunning {
    private(set) var ran: [String] = []
    var outcome: ShortcutRunOutcome = .ran(output: "")
    func run(name: String) async -> ShortcutRunOutcome { ran.append(name); return outcome }
}

/// A permission API that answers from a table and records every question it was asked. It has no
/// "ask the user" parameter because the protocol has none.
final class FakeAutomationPermission: AutomationPermissionChecking, @unchecked Sendable {
    private let lock = NSLock()
    private var statuses: [String: AutomationPermissionStatus]
    private var asked: [String] = []
    private let fallback: AutomationPermissionStatus
    init(_ statuses: [String: AutomationPermissionStatus] = [:], fallback: AutomationPermissionStatus = .granted) {
        self.statuses = statuses
        self.fallback = fallback
    }
    var questions: [String] { lock.lock(); defer { lock.unlock() }; return asked }
    func status(forBundleID bundleID: String) -> AutomationPermissionStatus {
        lock.lock(); defer { lock.unlock() }
        asked.append(bundleID)
        return statuses[bundleID] ?? fallback
    }
}

/// Sends nothing anywhere: the "Apple Event" lands in the synthetic desktop's sink.
@MainActor
final class SyntheticAppleEventTransport: AppleEventTransport {
    let desk: SyntheticDesktop
    var failure: Int?
    private(set) var sendCount = 0
    init(desk: SyntheticDesktop) { self.desk = desk }

    func send(_ request: AppleEventRequest, timeout: TimeInterval) async throws {
        sendCount += 1
        if let failure { throw AppleEventTransportError.failed(code: failure) }
        let template = AppleEventTemplates.template(bundleID: request.bundleID, verb: request.verb)
        desk.sendAppleEvent(.init(
            bundleID: request.bundleID, eventClass: template?.eventClass ?? "????", eventID: template?.eventID ?? "????",
            parameters: request.parameters
        ))
    }
}

/// A clock a test moves by hand, for token expiry.
final class ApprovalClock: @unchecked Sendable {
    private let lock = NSLock()
    private var date = Date(timeIntervalSince1970: 5_000)
    var value: Date { lock.lock(); defer { lock.unlock() }; return date }
    func advance(_ seconds: TimeInterval) { lock.lock(); date = date.addingTimeInterval(seconds); lock.unlock() }
}

extension AffordanceGraph {
    /// The same graph with a set of links the world model read from the screen.
    func withScreenLinks(_ links: Set<String>) -> AffordanceGraph {
        AffordanceGraph(
            bundleID: bundleID, version: version, menuItems: menuItems, lazySubmenus: lazySubmenus,
            userShortcutNames: userShortcutNames, urlSchemes: urlSchemes, screenLinks: links
        )
    }
}
