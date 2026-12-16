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

/// Reads and presses items on the synthetic menu bar. The enabled state is read live, so a test can flip it
/// after indexing.
@MainActor
final class SyntheticMenuBackend: AffordanceMenuBackend {
    let desk: SyntheticDesktop
    private(set) var pressedPaths: [[String]] = []
    private(set) var enabledReads = 0
    var pressSucceeds = true
    init(desk: SyntheticDesktop) { self.desk = desk }

    func isEnabled(pid: Int32, itemID: String?, path: [String]) -> Bool? {
        enabledReads += 1
        return desk.menuBar.first { $0.path == path }?.enabled
    }

    func press(pid: Int32, itemID: String?, path: [String]) -> Bool {
        guard pressSucceeds, desk.enabledMenuItem(path: path) != nil else { return false }
        pressedPaths.append(path)
        desk.emit(.menuOpened(path.joined(separator: ">")))
        return true
    }
}

@MainActor
final class RecordingKeyPoster: AffordanceKeyPoster, AffordancePidPoster {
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
