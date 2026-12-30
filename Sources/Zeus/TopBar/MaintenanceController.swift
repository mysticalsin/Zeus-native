import AppKit
import Darwin
import Foundation
import Observation
import SwiftUI
import ZeusCore

private final class MaintenanceRedirectGuard: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        guard let url = request.url,
              url.scheme?.lowercased() == "https",
              let host = url.host,
              !ExpiringLinkPolicy.isDisallowedMetadataHost(host) else {
            completionHandler(nil)
            return
        }
        completionHandler(request)
    }
}

/// Strictly on-demand macOS App Management Suite (#57-#62):
/// - #57 Unified App Updates (Mac App Store, Homebrew, Sparkle HTTPS appcasts, GitHub Releases)
/// - #58 Cleaner (Rust symlink-safe caches, logs, orphaned containers + opt-in reminder, Trash-only)
/// - #59 Messaging Downloads (Rust symlink-safe attachment scanner, reveal & Trash-only)
/// - #60 App Uninstaller (installed app browser + 11-bucket Rust leftover preview sheet, Trash-only)
/// - #61 Full Homebrew Manager (search, installed, install, upgrade / upgrade all, uninstall)
/// - #62 Port Manager (TCP + UDP listeners, batched `ps` paths, search, Stop & confirmed Force Kill)
///
/// Nothing here runs at launch, polls in the background, or touches the network until explicitly invoked.
@MainActor
@Observable
final class MaintenanceController {
    static let shared = MaintenanceController()

    /// Where the uninstaller looks. A test points it at a made-up library.
    struct UninstallEnvironment: Sendable {
        var home: String
        var applicationDirectories: [String]
        /// Where LaunchServices says the app with this ID is, if it knows one.
        var locate: @Sendable (String) -> String?

        static let system = UninstallEnvironment(
            home: NSHomeDirectory(),
            applicationDirectories: [
                "/Applications",
                "/System/Applications",
                "/System/Library/CoreServices",
                NSHomeDirectory() + "/Applications",
            ],
            locate: { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0)?.standardizedFileURL.path }
        )
    }

    @ObservationIgnored var uninstallEnvironment = UninstallEnvironment.system

    enum Tab: String, CaseIterable, Identifiable {
        case updates = "Updates"
        case cleaner = "Cleaner"
        case messages = "Messages"
        case uninstaller = "Uninstaller"
        case homebrew = "Homebrew"
        case ports = "Ports"
        case processes = "Processes"

        var id: String { rawValue }
        var symbol: String {
            switch self {
            case .updates: return "arrow.down.circle"
            case .cleaner: return "sparkles"
            case .messages: return "message"
            case .uninstaller: return "trash"
            case .homebrew: return "shippingbox"
            case .ports: return "network"
            case .processes: return "cpu"
            }
        }
    }

    // Shared status & window state
    private(set) var windowVisible = false
    var activeTab: Tab = .updates
    private var activeBusyTasks: [(id: UUID, message: String)] = []
    var busyMessage: String? { activeBusyTasks.last?.message }
    private(set) var lastStatus: String?

    // #62 Ports
    private(set) var ports: [MaintenanceModels.ListeningPort] = []

    // Process Killer
    private(set) var runningProcesses: [MaintenanceModels.RunningProcessItem] = []

    // #61 Homebrew
    private(set) var brewOutdated: [MaintenanceModels.BrewOutdatedItem] = []
    private(set) var brewInstalled: [MaintenanceModels.BrewInstalledItem] = []
    private(set) var brewSearchResults: [MaintenanceModels.BrewSearchItem] = []

    // #57 Unified Updates
    private(set) var appUpdates: [MaintenanceModels.AppUpdateNotice] = []

    // #58 Cleaner
    private(set) var cleanerCandidates: [MaintenanceModels.CleanerCandidate] = []
    var cleanerMinAgeDays: Int = 30

    // #59 Messaging Downloads
    private(set) var messagingDownloads: [MaintenanceModels.MessagingDownloadItem] = []
    var messagingMinAgeDays: Int = 7
    var messagingMinMegabytes: Int = 1

    // #60 App Uninstaller
    private(set) var installedApps: [MaintenanceModels.InstalledAppSummary] = []
    private(set) var pendingUninstallApp: MaintenanceModels.InstalledAppSummary?
    private(set) var pendingUninstallLeftovers: [MaintenanceModels.AppLeftoverItem] = []

    @ObservationIgnored private var managerWindow: NSWindow?
    @ObservationIgnored private var windowCloseObserver: NSObjectProtocol?
    @ObservationIgnored private var cleanerReminderTimer: Timer?
    @ObservationIgnored private var packageOpBusy = false

    // Monotonic generation tokens prevent slow earlier scans from overwriting newer results or uninstall targets.
    @ObservationIgnored private var portsGeneration: UInt64 = 0
    @ObservationIgnored private var processesGeneration: UInt64 = 0
    @ObservationIgnored private var brewOutdatedGeneration: UInt64 = 0
    @ObservationIgnored private var brewInstalledGeneration: UInt64 = 0
    @ObservationIgnored private var brewSearchGeneration: UInt64 = 0
    @ObservationIgnored private var updatesGeneration: UInt64 = 0
    @ObservationIgnored private var cleanerGeneration: UInt64 = 0
    @ObservationIgnored private var messagingGeneration: UInt64 = 0
    @ObservationIgnored private var installedAppsGeneration: UInt64 = 0
    @ObservationIgnored private var uninstallGeneration: UInt64 = 0

    func beginBusyTask(_ message: String) -> UUID {
        let token = UUID()
        activeBusyTasks.append((id: token, message: message))
        return token
    }

    func endBusyTask(_ token: UUID) {
        activeBusyTasks.removeAll { $0.id == token }
    }

    // MARK: App Management Window

    func openWindow(tab: Tab = .updates) {
        guard !TopBarStyle.isSnapshot else { return }
        activeTab = tab
        if tab == .processes && runningProcesses.isEmpty {
            refreshProcesses()
        }
        let size = NSSize(width: 860, height: 560)
        let screen = NSScreen.main
        let origin = screen.map {
            NSPoint(x: $0.visibleFrame.midX - size.width / 2, y: $0.visibleFrame.midY - size.height / 2)
        } ?? NSPoint(x: 220, y: 180)
        let win = managerWindow ?? makeWindow(frame: NSRect(origin: origin, size: size))
        managerWindow = win
        if let windowCloseObserver { NotificationCenter.default.removeObserver(windowCloseObserver) }
        windowCloseObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification,
            object: win,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.windowVisible = false }
        }
        win.title = "Zeus App Management"
        win.contentView = NSHostingView(rootView: AppManagementWindowView(controller: self))
        ZeusWindowSharing.apply(to: win, visibleInShare: false, surface: .zeusStandard)
        NSApp.activate(ignoringOtherApps: true)
        win.makeKeyAndOrderFront(nil)
        windowVisible = true
    }

    func closeWindow() {
        windowVisible = false
        if let windowCloseObserver { NotificationCenter.default.removeObserver(windowCloseObserver) }
        windowCloseObserver = nil
        managerWindow?.orderOut(nil)
    }

    private func makeWindow(frame: NSRect) -> NSWindow {
        let win = NSWindow(
            contentRect: frame,
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        ZeusWindowSharing.applyCurrent(to: win)
        win.isReleasedWhenClosed = false
        win.minSize = NSSize(width: 740, height: 480)
        return win
    }

    // MARK: #62 Ports (TCP + UDP, batched ps paths, Stop & confirmed Force Kill)

    func refreshPorts(completion: (@MainActor @Sendable ([MaintenanceModels.ListeningPort]) -> Void)? = nil) {
        portsGeneration &+= 1
        let gen = portsGeneration
        Task { @MainActor [weak self] in
            let finalPorts = await Task.detached(priority: .userInitiated) { () -> [MaintenanceModels.ListeningPort] in
                let output = await Self.runCommand("/usr/sbin/lsof", ["-nP", "-iTCP", "-sTCP:LISTEN", "-iUDP", "-F", "pcnPt"]) ?? ""
                var parsed = MaintenanceModels.parseLsofPorts(output)
                let uniquePIDs = Array(Set(parsed.map(\.pid))).sorted()
                if !uniquePIDs.isEmpty {
                    let pidArg = uniquePIDs.map(String.init).joined(separator: ",")
                    if let psOut = await Self.runCommand("/bin/ps", ["-p", pidArg, "-o", "pid=,args="]) {
                        parsed = MaintenanceModels.attachCommandLines(to: parsed, psOutput: psOut)
                    }
                }
                return parsed
            }.value
            if let self, self.portsGeneration == gen {
                self.ports = finalPorts
            }
            completion?(finalPorts)
        }
    }

    @discardableResult
    func stopPort(pid: Int32) -> Bool {
        sendSignal(SIGTERM, toPortPID: pid, verb: "stop")
    }

    @discardableResult
    func forceKillPort(pid: Int32) -> Bool {
        guard let item = ports.first(where: { $0.pid == pid }), item.canSafelyStop else {
            lastStatus = "Cannot safely stop PID \(pid)."
            return false
        }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Force quit \(item.processName)?"
        alert.informativeText = "Send SIGKILL to PID \(pid) listening on \(item.protocolKind.rawValue) :\(item.port). Unsaved work in that process will be lost."
        alert.addButton(withTitle: "Force Kill")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else {
            lastStatus = "Cancelled force kill for \(item.processName)."
            return false
        }
        return sendSignal(SIGKILL, toPortPID: pid, verb: "force kill")
    }

    private static func verifyLiveProcessSafeToStop(pid: Int32, expectedName: String) -> Bool {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        guard MaintenanceModels.RunningProcessItem.canSafelyStop(pid: pid, name: expectedName, ownPID: ownPID) else {
            return false
        }
        var buffer = [CChar](repeating: 0, count: 4096)
        let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        guard length > 0 else { return false }
        let livePath = String(decoding: buffer.prefix(Int(length)).map { UInt8(bitPattern: $0) }, as: UTF8.self)
        let liveName = (livePath as NSString).lastPathComponent
        guard !liveName.isEmpty,
              MaintenanceModels.RunningProcessItem.canSafelyStop(pid: pid, name: liveName, ownPID: ownPID) else {
            return false
        }
        let expectedLower = expectedName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let liveLower = liveName.lowercased()
        if !expectedLower.isEmpty && !expectedLower.hasPrefix("pid ") {
            // lsof truncates process names to 15 chars, so allow prefix match in either direction.
            guard liveLower == expectedLower || liveLower.hasPrefix(expectedLower) || expectedLower.hasPrefix(liveLower) else {
                return false
            }
        }
        return true
    }

    private func sendSignal(_ sig: Int32, toPortPID pid: Int32, verb: String) -> Bool {
        guard let item = ports.first(where: { $0.pid == pid }), item.canSafelyStop,
              Self.verifyLiveProcessSafeToStop(pid: pid, expectedName: item.processName) else {
            lastStatus = "Cannot safely \(verb) PID \(pid)."
            return false
        }
        if Darwin.kill(pid, sig) != 0 {
            let reason = String(cString: strerror(errno))
            lastStatus = "Could not \(verb) \(item.processName) (PID \(pid)): \(reason)."
            return false
        }
        lastStatus = "Sent \(sig == SIGKILL ? "force kill" : "stop") signal to \(item.processName) (PID \(pid))."
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.refreshPorts()
        }
        return true
    }

    // MARK: Process Killer (full searchable process list, protected system PIDs)

    func refreshProcesses(completion: (@MainActor @Sendable ([MaintenanceModels.RunningProcessItem]) -> Void)? = nil) {
        processesGeneration &+= 1
        let gen = processesGeneration
        let ownPID = ProcessInfo.processInfo.processIdentifier
        Task { @MainActor [weak self] in
            let list = await Task.detached(priority: .userInitiated) { () -> [MaintenanceModels.RunningProcessItem] in
                let output = await Self.runCommand("/bin/ps", ["-axo", "pid=,pcpu=,rss=,args="]) ?? ""
                return MaintenanceModels.parsePsProcesses(output, ownPID: ownPID)
            }.value
            if let self, self.processesGeneration == gen {
                self.runningProcesses = list
            }
            completion?(list)
        }
    }

    @discardableResult
    func stopProcess(pid: Int32, name: String? = nil) -> Bool {
        let resolvedName = name ?? runningProcesses.first(where: { $0.pid == pid })?.name ?? "PID \(pid)"
        guard Self.verifyLiveProcessSafeToStop(pid: pid, expectedName: resolvedName) else {
            lastStatus = "Protected system process \(resolvedName) (PID \(pid)) cannot be stopped."
            return false
        }
        if Darwin.kill(pid, SIGTERM) != 0 {
            let reason = String(cString: strerror(errno))
            lastStatus = "Could not stop \(resolvedName) (PID \(pid)): \(reason)."
            return false
        }
        lastStatus = "Sent SIGTERM to \(resolvedName) (PID \(pid))."
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.refreshProcesses()
        }
        return true
    }

    @discardableResult
    func forceKillProcess(pid: Int32, name: String? = nil) -> Bool {
        let resolvedName = name ?? runningProcesses.first(where: { $0.pid == pid })?.name ?? "PID \(pid)"
        guard Self.verifyLiveProcessSafeToStop(pid: pid, expectedName: resolvedName) else {
            lastStatus = "Protected system process \(resolvedName) (PID \(pid)) cannot be force killed."
            return false
        }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Force kill \(resolvedName)?"
        alert.informativeText = "Send SIGKILL to PID \(pid). Any unsaved work in this process will be lost immediately."
        alert.addButton(withTitle: "Force Kill")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else {
            lastStatus = "Cancelled force kill for \(resolvedName)."
            return false
        }
        guard Self.verifyLiveProcessSafeToStop(pid: pid, expectedName: resolvedName) else {
            lastStatus = "Process \(resolvedName) (PID \(pid)) exited or changed before force kill."
            return false
        }
        if Darwin.kill(pid, SIGKILL) != 0 {
            let reason = String(cString: strerror(errno))
            lastStatus = "Could not force kill \(resolvedName) (PID \(pid)): \(reason)."
            return false
        }
        lastStatus = "Sent SIGKILL to \(resolvedName) (PID \(pid))."
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.refreshProcesses()
        }
        return true
    }

    // MARK: #61 Full Homebrew Manager

    func checkHomebrew(preservingStatus: String? = nil) {
        brewOutdatedGeneration &+= 1
        let gen = brewOutdatedGeneration
        let busyToken = beginBusyTask("Checking Homebrew…")
        Task { @MainActor [weak self] in
            let outcome = await Task.detached(priority: .userInitiated) { () -> (installed: Bool, ok: Bool, items: [MaintenanceModels.BrewOutdatedItem]) in
                guard let brew = Self.locateBrew() else { return (false, false, []) }
                let result = await Self.runCommandResult(brew, ["outdated", "--json=v2"])
                let ok = result?.status == 0
                let parsed = ok ? MaintenanceModels.parseBrewOutdated(result?.data ?? Data()) : []
                return (true, ok, parsed)
            }.value
            guard let self else { return }
            self.endBusyTask(busyToken)
            guard self.brewOutdatedGeneration == gen else { return }
            guard outcome.installed else {
                self.lastStatus = preservingStatus ?? "Homebrew is not installed on this Mac."
                return
            }
            self.brewOutdated = outcome.items
            if let preservingStatus {
                self.lastStatus = preservingStatus
            } else if !outcome.ok {
                self.lastStatus = "Homebrew check failed (brew exited with an error)."
            } else {
                self.lastStatus = outcome.items.isEmpty ? "Homebrew packages are up to date." : "\(outcome.items.count) Homebrew updates available."
            }
        }
    }

    func loadInstalledBrew(preservingStatus: String? = nil) {
        brewInstalledGeneration &+= 1
        let gen = brewInstalledGeneration
        let busyToken = beginBusyTask("Loading installed Homebrew packages…")
        Task { @MainActor [weak self] in
            let outcome = await Task.detached(priority: .userInitiated) { () -> (installed: Bool, items: [MaintenanceModels.BrewInstalledItem]) in
                guard let brew = Self.locateBrew() else { return (false, []) }
                async let fOut = Self.runCommand(brew, ["list", "--formula", "--versions"])
                async let cOut = Self.runCommand(brew, ["list", "--cask", "--versions"])
                let formulae = MaintenanceModels.parseBrewInstalledLines(await fOut ?? "", kind: .formula)
                let casks = MaintenanceModels.parseBrewInstalledLines(await cOut ?? "", kind: .cask)
                let combined = (formulae + casks).sorted {
                    $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
                }
                return (true, combined)
            }.value
            guard let self else { return }
            self.endBusyTask(busyToken)
            guard self.brewInstalledGeneration == gen else { return }
            guard outcome.installed else {
                self.lastStatus = preservingStatus ?? "Homebrew is not installed on this Mac."
                return
            }
            self.brewInstalled = outcome.items
            self.lastStatus = preservingStatus ?? "\(outcome.items.count) Homebrew packages installed."
        }
    }

    func searchBrew(query: String) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard MaintenanceModels.validateBrewPackageName(trimmed) else {
            lastStatus = "Enter a valid Homebrew package name."
            return
        }
        brewSearchGeneration &+= 1
        let gen = brewSearchGeneration
        let busyToken = beginBusyTask("Searching Homebrew for \(trimmed)…")
        Task { @MainActor [weak self] in
            let outcome = await Task.detached(priority: .userInitiated) { () -> (installed: Bool, items: [MaintenanceModels.BrewSearchItem]) in
                guard let brew = Self.locateBrew() else { return (false, []) }
                async let fOut = Self.runCommand(brew, ["search", "--formula", trimmed])
                async let cOut = Self.runCommand(brew, ["search", "--cask", trimmed])
                let formulae = MaintenanceModels.parseBrewSearchOutput(await fOut ?? "", kind: .formula, limit: 40)
                let casks = MaintenanceModels.parseBrewSearchOutput(await cOut ?? "", kind: .cask, limit: 40)
                return (true, formulae + casks)
            }.value
            guard let self else { return }
            self.endBusyTask(busyToken)
            guard self.brewSearchGeneration == gen else { return }
            guard outcome.installed else {
                self.lastStatus = "Homebrew is not installed on this Mac."
                return
            }
            self.brewSearchResults = outcome.items
            self.lastStatus = outcome.items.isEmpty ? "No Homebrew matches for \(trimmed)." : "Found \(outcome.items.count) Homebrew packages."
        }
    }

    func installBrewPackage(name: String, kind: MaintenanceModels.BrewOutdatedItem.Kind) {
        guard !packageOpBusy else {
            lastStatus = "Wait for the current package task to finish."
            return
        }
        guard MaintenanceModels.validateBrewPackageName(name) else {
            lastStatus = "Invalid Homebrew package name."
            return
        }
        packageOpBusy = true
        let busyToken = beginBusyTask("Installing \(name)…")
        Task { @MainActor [weak self] in
            let outcome = await Task.detached(priority: .userInitiated) { () -> (installed: Bool, ok: Bool) in
                guard let brew = Self.locateBrew() else { return (false, false) }
                let args = kind == .cask ? ["install", "--cask", name] : ["install", name]
                let result = await Self.runCommandResult(brew, args)
                return (true, result?.status == 0)
            }.value
            guard let self else { return }
            self.packageOpBusy = false
            self.endBusyTask(busyToken)
            guard outcome.installed else {
                self.lastStatus = "Homebrew is not installed on this Mac."
                return
            }
            let msg = outcome.ok ? "Installed \(name)." : "Install failed for \(name)."
            self.lastStatus = msg
            self.loadInstalledBrew(preservingStatus: msg)
        }
    }

    func uninstallBrewPackage(name: String, kind: MaintenanceModels.BrewOutdatedItem.Kind) {
        guard !packageOpBusy else {
            lastStatus = "Wait for the current package task to finish."
            return
        }
        guard MaintenanceModels.validateBrewPackageName(name) else {
            lastStatus = "Invalid Homebrew package name."
            return
        }
        packageOpBusy = true
        let busyToken = beginBusyTask("Uninstalling \(name)…")
        Task { @MainActor [weak self] in
            let outcome = await Task.detached(priority: .userInitiated) { () -> (installed: Bool, ok: Bool) in
                guard let brew = Self.locateBrew() else { return (false, false) }
                let args = kind == .cask ? ["uninstall", "--cask", name] : ["uninstall", name]
                let result = await Self.runCommandResult(brew, args)
                return (true, result?.status == 0)
            }.value
            guard let self else { return }
            self.packageOpBusy = false
            self.endBusyTask(busyToken)
            guard outcome.installed else {
                self.lastStatus = "Homebrew is not installed on this Mac."
                return
            }
            let msg = outcome.ok ? "Uninstalled \(name)." : "Uninstall failed for \(name)."
            self.lastStatus = msg
            self.loadInstalledBrew(preservingStatus: msg)
        }
    }

    func upgradeBrewItem(_ item: MaintenanceModels.BrewOutdatedItem) {
        guard !packageOpBusy else {
            lastStatus = "Wait for the current package task to finish."
            return
        }
        guard MaintenanceModels.validateBrewPackageName(item.name) else {
            lastStatus = "Invalid Homebrew package name."
            return
        }
        packageOpBusy = true
        let busyToken = beginBusyTask("Upgrading \(item.name)…")
        Task { @MainActor [weak self] in
            let outcome = await Task.detached(priority: .userInitiated) { () -> (installed: Bool, ok: Bool) in
                guard let brew = Self.locateBrew() else { return (false, false) }
                let args = item.kind == .cask ? ["upgrade", "--cask", item.name] : ["upgrade", item.name]
                let result = await Self.runCommandResult(brew, args)
                return (true, result?.status == 0)
            }.value
            guard let self else { return }
            self.packageOpBusy = false
            self.endBusyTask(busyToken)
            guard outcome.installed else {
                self.lastStatus = "Homebrew is not installed on this Mac."
                return
            }
            let statusMessage = outcome.ok ? "Upgraded \(item.name)." : "Upgrade failed for \(item.name)."
            self.lastStatus = statusMessage
            self.checkHomebrew(preservingStatus: statusMessage)
        }
    }

    func upgradeAllBrew() {
        guard !packageOpBusy else {
            lastStatus = "Wait for the current package task to finish."
            return
        }
        packageOpBusy = true
        let busyToken = beginBusyTask("Upgrading all Homebrew packages…")
        Task { @MainActor [weak self] in
            let outcome = await Task.detached(priority: .userInitiated) { () -> (installed: Bool, ok: Bool) in
                guard let brew = Self.locateBrew() else { return (false, false) }
                let result = await Self.runCommandResult(brew, ["upgrade"])
                return (true, result?.status == 0)
            }.value
            guard let self else { return }
            self.packageOpBusy = false
            self.endBusyTask(busyToken)
            guard outcome.installed else {
                self.lastStatus = "Homebrew is not installed on this Mac."
                return
            }
            let msg = outcome.ok ? "Upgraded all Homebrew packages." : "Homebrew upgrade completed with errors."
            self.lastStatus = msg
            self.checkHomebrew(preservingStatus: msg)
        }
    }

    // MARK: #57 Unified App Updates (App Store, Homebrew, Sparkle, GitHub Releases)

    private nonisolated static let maxUpdateResponseBytes = 2 * 1024 * 1024

    private nonisolated static func fetchBoundedData(
        session: URLSession,
        request: URLRequest,
        maxBytes: Int = maxUpdateResponseBytes
    ) async -> Data? {
        guard let (bytes, response) = try? await session.bytes(for: request),
              let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode) else { return nil }
        if http.expectedContentLength > Int64(maxBytes) { return nil }
        var data = Data()
        if http.expectedContentLength > 0 {
            data.reserveCapacity(min(Int(http.expectedContentLength), maxBytes))
        }
        do {
            for try await byte in bytes {
                if data.count >= maxBytes { return nil }
                data.append(byte)
            }
        } catch {
            return nil
        }
        return data
    }

    func checkInstalledAppUpdates(preservingStatus: String? = nil) {
        updatesGeneration &+= 1
        let gen = updatesGeneration
        let busyToken = beginBusyTask("Checking App Store, Homebrew, Sparkle & GitHub updates…")
        Task { @MainActor [weak self] in
            let outcome = await Task.detached(priority: .userInitiated) { () -> (updates: [MaintenanceModels.AppUpdateNotice], brew: [MaintenanceModels.BrewOutdatedItem]) in
                let apps = Self.discoverInstalledApps(measureSizes: false)
                var notices: [MaintenanceModels.AppUpdateNotice] = []

                let redirectGuard = MaintenanceRedirectGuard()
                let session = URLSession(configuration: .ephemeral, delegate: redirectGuard, delegateQueue: nil)
                defer { session.finishTasksAndInvalidate() }

                // 1. Sparkle HTTPS appcasts
                for app in apps {
                    guard let feed = app.sparkleFeedURL,
                          let url = URL(string: feed),
                          url.scheme?.lowercased() == "https",
                          let host = url.host,
                          !ExpiringLinkPolicy.isDisallowedMetadataHost(host) else { continue }
                    var req = URLRequest(url: url, timeoutInterval: 6)
                    req.cachePolicy = .reloadIgnoringLocalCacheData
                    guard let data = await Self.fetchBoundedData(session: session, request: req),
                          let xml = String(data: data, encoding: .utf8),
                          let latest = MaintenanceModels.parseSparkleAppcast(xml: xml),
                          MaintenanceModels.isNewerVersion(latest.version, than: app.version) else { continue }
                    notices.append(MaintenanceModels.AppUpdateNotice(
                        bundleID: app.bundleID,
                        appName: app.name,
                        installedVersion: app.version,
                        latestVersion: latest.version,
                        downloadURL: latest.url,
                        source: .sparkle
                    ))
                }

                // 2. GitHub Releases for apps declaring a github.com/owner/repo URL (capped to avoid rate limits)
                let sparkleBundleIDs = Set(notices.map(\.bundleID))
                var githubChecked = 0
                for app in apps where !sparkleBundleIDs.contains(app.bundleID) {
                    guard githubChecked < 12, let repo = app.githubRepo,
                          let apiURL = URL(string: "https://api.github.com/repos/\(repo)/releases/latest") else { continue }
                    githubChecked += 1
                    var req = URLRequest(url: apiURL, timeoutInterval: 6)
                    req.cachePolicy = .reloadIgnoringLocalCacheData
                    req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
                    req.setValue("Zeus-macOS", forHTTPHeaderField: "User-Agent")
                    guard let data = await Self.fetchBoundedData(session: session, request: req),
                          let notice = MaintenanceModels.parseGitHubReleaseJSON(
                              data,
                              repo: repo,
                              bundleID: app.bundleID,
                              appName: app.name,
                              installedVersion: app.version
                          ) else { continue }
                    notices.append(notice)
                }

                // 3. Homebrew outdated formulae & casks
                var brewParsed: [MaintenanceModels.BrewOutdatedItem] = []
                if let brew = Self.locateBrew(),
                   let res = await Self.runCommandResult(brew, ["outdated", "--json=v2"]),
                   res.status == 0 {
                    brewParsed = MaintenanceModels.parseBrewOutdated(res.data)
                    for item in brewParsed {
                        notices.append(MaintenanceModels.AppUpdateNotice(
                            bundleID: "brew.\(item.kind.rawValue).\(item.name)",
                            appName: item.name,
                            installedVersion: item.installedVersion,
                            latestVersion: item.currentVersion,
                            downloadURL: "",
                            source: .homebrew,
                            identifier: "\(item.kind.rawValue):\(item.name)"
                        ))
                    }
                }

                // 4. Mac App Store (`mas outdated` if installed)
                if let mas = Self.locateMas(),
                   let res = await Self.runCommandResult(mas, ["outdated"]),
                   res.status == 0,
                   let out = String(data: res.data, encoding: .utf8) {
                    notices.append(contentsOf: MaintenanceModels.parseMasOutdated(out))
                }

                let sorted = notices.sorted { $0.appName.localizedCaseInsensitiveCompare($1.appName) == .orderedAscending }
                return (sorted, brewParsed)
            }.value
            guard let self else { return }
            self.endBusyTask(busyToken)
            guard self.updatesGeneration == gen else { return }
            self.appUpdates = outcome.updates
            self.brewOutdated = outcome.brew
            self.lastStatus = preservingStatus ?? (outcome.updates.isEmpty ? "All checked apps are up to date." : "\(outcome.updates.count) updates available.")
        }
    }

    func updateAllManagedApps() {
        guard !packageOpBusy else {
            lastStatus = "Wait for the current package task to finish."
            return
        }
        let hasBrew = appUpdates.contains { $0.source == .homebrew } || !brewOutdated.isEmpty
        let hasMas = appUpdates.contains { $0.source == .macAppStore }
        guard hasBrew || hasMas else {
            lastStatus = "Download direct Sparkle or GitHub updates individually."
            return
        }
        packageOpBusy = true
        let busyToken = beginBusyTask("Updating managed apps…")
        Task { @MainActor [weak self] in
            let summary = await Task.detached(priority: .userInitiated) { () -> String in
                var completed: [String] = []
                if hasBrew, let brew = Self.locateBrew() {
                    let res = await Self.runCommandResult(brew, ["upgrade"])
                    if res?.status == 0 { completed.append("Homebrew") }
                }
                if hasMas, let mas = Self.locateMas() {
                    let res = await Self.runCommandResult(mas, ["upgrade"])
                    if res?.status == 0 { completed.append("App Store") }
                }
                return completed.isEmpty
                    ? "Managed update finished with errors."
                    : "Updated \(completed.joined(separator: " & "))."
            }.value
            guard let self else { return }
            self.packageOpBusy = false
            self.endBusyTask(busyToken)
            self.lastStatus = summary
            self.checkInstalledAppUpdates(preservingStatus: summary)
        }
    }

    func runSingleUpdate(_ notice: MaintenanceModels.AppUpdateNotice) {
        switch notice.source {
        case .homebrew:
            let parts = notice.identifier.split(separator: ":", maxSplits: 1)
            let kind: MaintenanceModels.BrewOutdatedItem.Kind = (parts.first == "cask") ? .cask : .formula
            let name = parts.count > 1 ? String(parts[1]) : notice.appName
            upgradeBrewItem(MaintenanceModels.BrewOutdatedItem(
                kind: kind,
                name: name,
                installedVersion: notice.installedVersion,
                currentVersion: notice.latestVersion
            ))
        case .macAppStore:
            guard !packageOpBusy else {
                lastStatus = "Wait for the current package task to finish."
                return
            }
            guard !notice.identifier.isEmpty, notice.identifier.allSatisfy(\.isNumber) else { return }
            packageOpBusy = true
            let busyToken = beginBusyTask("Updating \(notice.appName)…")
            let appID = notice.identifier
            let appName = notice.appName
            Task { @MainActor [weak self] in
                let outcome = await Task.detached(priority: .userInitiated) { () -> (installed: Bool, ok: Bool) in
                    guard let mas = Self.locateMas() else { return (false, false) }
                    let res = await Self.runCommandResult(mas, ["upgrade", appID])
                    return (true, res?.status == 0)
                }.value
                guard let self else { return }
                self.packageOpBusy = false
                self.endBusyTask(busyToken)
                guard outcome.installed else {
                    self.lastStatus = "mas CLI is not installed."
                    return
                }
                let msg = outcome.ok ? "Updated \(appName)." : "Update failed for \(appName)."
                self.lastStatus = msg
                self.checkInstalledAppUpdates(preservingStatus: msg)
            }
        case .sparkle, .githubRelease:
            if let url = URL(string: notice.downloadURL),
               url.scheme?.lowercased() == "https",
               let host = url.host,
               !ExpiringLinkPolicy.isDisallowedMetadataHost(host) {
                NSWorkspace.shared.open(url)
            }
        }
    }

    // MARK: #58 Cleaner (Rust Symlink-Safe Scanner, Trash-Only, Opt-in Reminder)

    func scanCleanerCandidates(minAgeDays: Int? = nil) {
        let days = max(0, minAgeDays ?? cleanerMinAgeDays)
        cleanerMinAgeDays = days
        let runningIDs = NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier)
        cleanerGeneration &+= 1
        let gen = cleanerGeneration
        let busyToken = beginBusyTask("Scanning caches, logs & orphaned containers…")
        Task { @MainActor [weak self] in
            let found = await Task.detached(priority: .userInitiated) { () -> [MaintenanceModels.CleanerCandidate] in
                let installedIDs = Self.installedBundleIDs(runningIDs: runningIDs)
                let scanned = ZeusRustMaintenanceBridge.scanCleaner(
                    homeDirectory: NSHomeDirectory(),
                    installedBundleIDs: installedIDs,
                    minAgeDays: UInt64(days)
                )
                // Apps kept outside the usual folders are known to LaunchServices, not to the walk above.
                let known = Set(installedIDs.map { $0.lowercased() })
                let unclaimed = CleanerSafetyPolicy.orphans(
                    scanned,
                    containerID: Self.containerBundleID,
                    isInstalled: {
                        known.contains($0.lowercased()) || NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) != nil
                    }
                )
                return CleanerSafetyPolicy.untouched(unclaimed, minAgeDays: days, now: Date())
            }.value
            guard let self else { return }
            self.endBusyTask(busyToken)
            guard self.cleanerGeneration == gen else { return }
            let total = found.reduce(UInt64(0)) { $0 + $1.bytes }
            self.cleanerCandidates = found
            self.lastStatus = found.isEmpty
                ? "No items matching \(days)+ days old."
                : "Found \(found.count) items (\(MaintenanceModels.formatByteCount(total)))."
        }
    }

    func trashCleanerPaths(_ paths: Set<String>) {
        guard !paths.isEmpty else { return }
        let discovered = Set(cleanerCandidates.map(\.path))
        let allowed = paths.intersection(discovered)
        guard !allowed.isEmpty else {
            lastStatus = "No scanned cleaner items selected."
            return
        }
        let home = NSHomeDirectory()
        let fm = FileManager.default
        var moved = 0
        var reclaimed: UInt64 = 0
        let sizeByPath = Dictionary(uniqueKeysWithValues: cleanerCandidates.map { ($0.path, $0.bytes) })
        var trashed: Set<String> = []
        for path in allowed {
            guard Self.isSafeUserTrashTarget(path: path, home: home, allowTelegramDownloads: false) else { continue }
            if (try? fm.trashItem(at: URL(fileURLWithPath: path), resultingItemURL: nil)) != nil {
                moved += 1
                reclaimed += sizeByPath[path] ?? 0
                trashed.insert(path)
            }
        }
        cleanerCandidates.removeAll { trashed.contains($0.path) }
        lastStatus = moved == 0
            ? "Could not move selected items to Trash."
            : "Moved \(moved) items (\(MaintenanceModels.formatByteCount(reclaimed))) to Trash."
    }

    func syncCleanerReminder(topBar: TopBarModel?) {
        cleanerReminderTimer?.invalidate()
        cleanerReminderTimer = nil
        guard !TopBarStyle.isSnapshot,
              SettingsStore.shared.bool(MaintenanceModels.cleanerReminderEnabledSettingID),
              let topBar else { return }
        checkCleanerReminderIfDue(topBar: topBar)
        cleanerReminderTimer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self, weak topBar] _ in
            Task { @MainActor [weak self, weak topBar] in
                guard let self, let topBar else { return }
                self.checkCleanerReminderIfDue(topBar: topBar)
            }
        }
    }

    func checkCleanerReminderIfDue(topBar: TopBarModel) {
        let store = SettingsStore.shared
        let enabled = store.bool(MaintenanceModels.cleanerReminderEnabledSettingID)
        let interval = MaintenanceModels.CleanerReminderInterval.fromChoice(
            store.string(MaintenanceModels.cleanerReminderIntervalSettingID)
        )
        let lastKey = "zeus.cleaner.lastReminderEpoch"
        let last = UserDefaults.standard.double(forKey: lastKey)
        let now = Date().timeIntervalSince1970
        guard MaintenanceModels.cleanerReminderDue(enabled: enabled, lastPromptEpoch: last, nowEpoch: now, interval: interval) else {
            return
        }
        UserDefaults.standard.set(now, forKey: lastKey)
        topBar.show(.hint("Cleaner reminder: review old caches in App Management."))
    }

    // MARK: #59 Messaging Downloads (Rust Symlink-Safe Scanner, Reveal & Trash-Only)

    func scanMessagingDownloads(minAgeDays: Int? = nil, minMegabytes: Int? = nil) {
        let days = max(0, minAgeDays ?? messagingMinAgeDays)
        let mb = max(0, minMegabytes ?? messagingMinMegabytes)
        messagingMinAgeDays = days
        messagingMinMegabytes = mb
        let minBytes = UInt64(mb) * 1_048_576
        messagingGeneration &+= 1
        let gen = messagingGeneration
        let busyToken = beginBusyTask("Scanning messaging attachments & caches…")
        Task { @MainActor [weak self] in
            let found = await Task.detached(priority: .userInitiated) { () -> [MaintenanceModels.MessagingDownloadItem] in
                ZeusRustMaintenanceBridge.scanMessagingDownloads(
                    homeDirectory: NSHomeDirectory(),
                    minAgeDays: UInt64(days),
                    minBytes: minBytes
                )
            }.value
            guard let self else { return }
            self.endBusyTask(busyToken)
            guard self.messagingGeneration == gen else { return }
            let total = found.reduce(UInt64(0)) { $0 + $1.bytes }
            self.messagingDownloads = found
            self.lastStatus = found.isEmpty
                ? "No messaging attachments matching filter."
                : "Found \(found.count) files (\(MaintenanceModels.formatByteCount(total)))."
        }
    }

    func revealInFinder(path: String) {
        guard FileManager.default.fileExists(atPath: path) else { return }
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }

    func trashMessagingPaths(_ paths: Set<String>) {
        guard !paths.isEmpty else { return }
        let discovered = Set(messagingDownloads.map(\.path))
        let allowed = paths.intersection(discovered)
        guard !allowed.isEmpty else {
            lastStatus = "No scanned messaging attachments selected."
            return
        }
        let home = NSHomeDirectory()
        let fm = FileManager.default
        var moved = 0
        var reclaimed: UInt64 = 0
        let sizeByPath = Dictionary(uniqueKeysWithValues: messagingDownloads.map { ($0.path, $0.bytes) })
        var trashed: Set<String> = []
        for path in allowed {
            guard Self.isSafeUserTrashTarget(path: path, home: home, allowTelegramDownloads: true) else { continue }
            if (try? fm.trashItem(at: URL(fileURLWithPath: path), resultingItemURL: nil)) != nil {
                moved += 1
                reclaimed += sizeByPath[path] ?? 0
                trashed.insert(path)
            }
        }
        messagingDownloads.removeAll { trashed.contains($0.path) }
        lastStatus = moved == 0
            ? "Could not move selected attachments to Trash."
            : "Moved \(moved) attachments (\(MaintenanceModels.formatByteCount(reclaimed))) to Trash."
    }

    // MARK: #60 App Uninstaller (Installed Browser + 11-Bucket Rust Leftover Preview, Trash-Only)

    func refreshInstalledApps() {
        installedAppsGeneration &+= 1
        let gen = installedAppsGeneration
        let busyToken = beginBusyTask("Scanning installed apps…")
        Task { @MainActor [weak self] in
            let apps = await Task.detached(priority: .userInitiated) { () -> [MaintenanceModels.InstalledAppSummary] in
                Self.discoverInstalledApps(measureSizes: true)
            }.value
            guard let self else { return }
            self.endBusyTask(busyToken)
            guard self.installedAppsGeneration == gen else { return }
            self.installedApps = apps
            self.lastStatus = "Found \(apps.count) installed apps."
        }
    }

    func prepareUninstall(app: MaintenanceModels.InstalledAppSummary) {
        uninstallGeneration &+= 1
        let gen = uninstallGeneration
        let busyToken = beginBusyTask("Scanning \(app.name) leftovers…")
        let bundleID = app.bundleID
        let appName = app.name
        let appPath = app.path
        let running = Self.runningApps()
        let environment = uninstallEnvironment
        Task { @MainActor [weak self] in
            let leftovers = await Task.detached(priority: .userInitiated) { () -> [MaintenanceModels.AppLeftoverItem] in
                let found = ZeusRustMaintenanceBridge.scanAppLeftovers(
                    homeDirectory: environment.home,
                    bundleID: bundleID,
                    appName: appName
                )
                return Self.withoutSiblings(found, bundleID: bundleID, appPath: appPath, running: running,
                                            environment: environment)
            }.value
            guard let self else { return }
            self.endBusyTask(busyToken)
            _ = self.applyPendingUninstallIfCurrent(generation: gen, app: app, leftovers: leftovers)
        }
    }

    @discardableResult
    func applyPendingUninstallIfCurrent(
        generation: UInt64,
        app: MaintenanceModels.InstalledAppSummary,
        leftovers: [MaintenanceModels.AppLeftoverItem]
    ) -> Bool {
        guard uninstallGeneration == generation else { return false }
        pendingUninstallApp = app
        pendingUninstallLeftovers = leftovers
        return true
    }

    var currentUninstallGeneration: UInt64 { uninstallGeneration }

    func clearPendingUninstall() {
        uninstallGeneration &+= 1
        pendingUninstallApp = nil
        pendingUninstallLeftovers = []
    }

    func confirmUninstallToTrash(app: MaintenanceModels.InstalledAppSummary, selectedLeftoverPaths: Set<String>) {
        uninstallGeneration &+= 1
        let appURL = URL(fileURLWithPath: app.path)
        guard let failure = validateUninstallTarget(appURL: appURL) else {
            let fm = FileManager.default
            let home = NSHomeDirectory()
            var moved = 0
            var reclaimed = app.sizeBytes
            do {
                try fm.trashItem(at: appURL, resultingItemURL: nil)
                moved += 1
            } catch {
                lastStatus = "Could not move \(appURL.lastPathComponent) to Trash: \(error.localizedDescription)"
                return
            }
            let discoveredSet = Set(pendingUninstallLeftovers.map(\.path))
            let allowedLeftovers = selectedLeftoverPaths.intersection(discoveredSet)
            let sizeByPath = Dictionary(uniqueKeysWithValues: pendingUninstallLeftovers.map { ($0.path, $0.bytes) })
            for path in allowedLeftovers {
                guard Self.isSafeUserTrashTarget(path: path, home: home, allowTelegramDownloads: false) else { continue }
                if (try? fm.trashItem(at: URL(fileURLWithPath: path), resultingItemURL: nil)) != nil {
                    moved += 1
                    reclaimed += sizeByPath[path] ?? 0
                }
            }
            pendingUninstallApp = nil
            pendingUninstallLeftovers = []
            installedApps.removeAll { $0.path == app.path }
            lastStatus = "Moved \(app.name) and \(max(0, moved - 1)) leftovers (\(MaintenanceModels.formatByteCount(reclaimed))) to Trash."
            return
        }
        lastStatus = failure
    }

    /// Lists existing user cache/leftover paths for a chosen `.app` bundle (strictly confined to ~/Library).
    func scanLeftovers(forAppAt appURL: URL) -> [URL] {
        guard let bundle = Bundle(url: appURL), let bundleID = bundle.bundleIdentifier else { return [] }
        let appName = appURL.deletingPathExtension().lastPathComponent
        let found = ZeusRustMaintenanceBridge.scanAppLeftovers(
            homeDirectory: uninstallEnvironment.home,
            bundleID: bundleID,
            appName: appName
        )
        return Self.withoutSiblings(found, bundleID: bundleID, appPath: appURL.standardizedFileURL.path,
                                    running: Self.runningApps(), environment: uninstallEnvironment)
            .map { URL(fileURLWithPath: $0.path) }
    }

    /// Moves a chosen app and its confined ~/Library leftovers to Trash via `FileManager.trashItem`.
    func uninstallAppToTrash(appURL: URL, includeLeftovers: Bool) {
        if let failure = validateUninstallTarget(appURL: appURL) {
            lastStatus = failure
            return
        }
        let fm = FileManager.default
        let home = NSHomeDirectory()
        var moved = 0
        let leftovers = includeLeftovers ? scanLeftovers(forAppAt: appURL) : []
        do {
            try fm.trashItem(at: appURL, resultingItemURL: nil)
            moved += 1
        } catch {
            lastStatus = "Could not move \(appURL.lastPathComponent) to Trash: \(error.localizedDescription)"
            return
        }
        for item in leftovers {
            guard Self.isSafeUserTrashTarget(path: item.path, home: home, allowTelegramDownloads: false) else { continue }
            if (try? fm.trashItem(at: item, resultingItemURL: nil)) != nil {
                moved += 1
            }
        }
        lastStatus = "Moved \(appURL.lastPathComponent) and \(max(0, moved - 1)) related items to Trash."
    }

    /// Settings' "Choose app" lands on the reviewed list. Nothing moves until the person confirms there.
    func previewUninstall(
        appURL: URL,
        validate: ((URL) -> String?)? = nil,
        present: ((Tab) -> Void)? = nil
    ) {
        let failure: String?
        if let validate { failure = validate(appURL) } else { failure = validateUninstallTarget(appURL: appURL) }
        if let failure {
            lastStatus = failure
            return
        }
        let name = appURL.deletingPathExtension().lastPathComponent
        guard let bundle = Bundle(url: appURL), let bundleID = bundle.bundleIdentifier else {
            lastStatus = "\(name) has no bundle identifier, so its files cannot be listed."
            return
        }
        let version = (bundle.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "0"
        if let present { present(.uninstaller) } else { openWindow(tab: .uninstaller) }
        let path = appURL.standardizedFileURL.path
        Task { @MainActor [weak self] in
            let size = await Task.detached(priority: .userInitiated) {
                ZeusRustMaintenanceBridge.dirSizeBytes(path: path, allowedRoot: (path as NSString).deletingLastPathComponent)
            }.value
            self?.prepareUninstall(app: MaintenanceModels.InstalledAppSummary(
                bundleID: bundleID, name: name, version: version, path: path,
                sizeBytes: size, sparkleFeedURL: nil, githubRepo: nil))
        }
    }

    func validateUninstallTarget(appURL: URL) -> String? {
        guard appURL.pathExtension.lowercased() == "app" else {
            return "Only .app bundles can be uninstalled."
        }
        var leafStat = stat()
        if lstat(appURL.path, &leafStat) == 0, (leafStat.st_mode & S_IFMT) == S_IFLNK {
            return "Symbolic links cannot be uninstalled directly."
        }
        let standardizedRaw = appURL.standardizedFileURL.path
        let resolved = appURL.resolvingSymlinksInPath().standardizedFileURL.path
        for candidate in [standardizedRaw, resolved] {
            let lower = candidate.lowercased()
            if lower == "/system" || lower.hasPrefix("/system/") {
                return "System apps cannot be uninstalled."
            }
            if lower == "/library" || lower.hasPrefix("/library/") {
                return "Library apps cannot be uninstalled."
            }
        }
        let rawUserApps = URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent("Applications", isDirectory: true)
            .standardizedFileURL
            .path
        let resolvedUserApps = URL(fileURLWithPath: rawUserApps)
            .resolvingSymlinksInPath()
            .standardizedFileURL
            .path
        let resolvedSystemApps = URL(fileURLWithPath: "/Applications")
            .resolvingSymlinksInPath()
            .standardizedFileURL
            .path
        let allowedRoots: [(raw: String, resolved: String)] = [
            ("/Applications", resolvedSystemApps),
            (rawUserApps, resolvedUserApps),
        ]
        var matchedPrefix: String?
        let lowerRaw = standardizedRaw.lowercased()
        let lowerResolved = resolved.lowercased()
        for entry in allowedRoots {
            let lowerEntryResolved = entry.resolved.lowercased()
            guard lowerResolved.hasPrefix(lowerEntryResolved + "/") else { continue }
            let lowerEntryRaw = entry.raw.lowercased()
            if lowerRaw.hasPrefix(lowerEntryRaw + "/") {
                matchedPrefix = entry.raw
                break
            }
            if lowerRaw.hasPrefix(lowerEntryResolved + "/") {
                matchedPrefix = entry.resolved
                break
            }
        }
        guard let prefix = matchedPrefix else {
            return "Only apps inside /Applications or ~/Applications can be uninstalled."
        }
        // Walk every component below the matched Applications root to reject intermediate symlinks.
        let rel = String(standardizedRaw.dropFirst(prefix.count)).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let comps = rel.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard !comps.isEmpty, comps.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }) else {
            return "Invalid application path."
        }
        var walk = prefix
        for comp in comps {
            walk = (walk as NSString).appendingPathComponent(comp)
            var st = stat()
            if lstat(walk, &st) == 0, (st.st_mode & S_IFMT) == S_IFLNK {
                return "Symbolic links cannot be uninstalled directly."
            }
        }
        if let targetID = Bundle(url: appURL)?.bundleIdentifier {
            if targetID.lowercased().hasPrefix("com.apple.") {
                return "Apple system apps cannot be uninstalled."
            }
            if targetID == Bundle.main.bundleIdentifier {
                return "Quit Zeus before moving Zeus to Trash."
            }
            if NSWorkspace.shared.runningApplications.contains(where: { $0.bundleIdentifier == targetID }) {
                return "Quit \(appURL.deletingPathExtension().lastPathComponent) before moving it to Trash."
            }
        }
        return nil
    }

    // MARK: Confinement, App Discovery & Subprocess Helpers

    private nonisolated static let allowedLibraryTrashBuckets: Set<String> = [
        "Application Support",
        "Caches",
        "Preferences",
        "Saved Application State",
        "Logs",
        "Containers",
        "Group Containers",
        "WebKit",
        "HTTPStorages",
        "LaunchAgents",
        "Application Scripts",
    ]

    private nonisolated static func isProtectedTrashEntryName(_ name: String) -> Bool {
        let lower = name.lowercased()
        return lower.hasPrefix("com.apple.")
            || lower == "apple"
            || lower == "cloudkit"
            || lower == "geoservices"
            || lower == "familycircle"
            || lower == "crashreporter"
            || lower == "diagnosticreports"
            || lower == "keychains"
            || lower == "zeus"
            || lower == "app.zeus"
            || lower.hasPrefix("app.zeus.")
            || lower.hasPrefix("com.zeus.")
    }

    /// Walks every path component under `home` to guarantee zero intermediate or leaf symlinks,
    /// zero `..` traversal, strict confinement inside an allowlisted user `~/Library/<Bucket>/` child
    /// (or `~/Library/Messages/Attachments/` / `~/Downloads/Telegram Desktop/` in messaging mode),
    /// and exclusion of protected Apple/Zeus/database/keychain targets.
    nonisolated static func isSafeUserTrashTarget(path: String, home: String, allowTelegramDownloads: Bool) -> Bool {
        guard !path.isEmpty, !home.isEmpty else { return false }
        let fm = FileManager.default
        let canonHome = URL(fileURLWithPath: home).resolvingSymlinksInPath().standardizedFileURL.path
        let trimmedHome = home.hasSuffix("/") ? String(home.dropLast()) : home
        guard canonHome.split(separator: "/").count >= 2 else { return false }

        let relative: String
        if path.hasPrefix(canonHome + "/") {
            relative = String(path.dropFirst(canonHome.count + 1))
        } else if !trimmedHome.isEmpty && path.hasPrefix(trimmedHome + "/") {
            relative = String(path.dropFirst(trimmedHome.count + 1))
        } else {
            return false
        }

        let components = relative.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard !components.isEmpty,
              components.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }) else {
            return false
        }

        // Verify bucket allowlist and minimum depth (>= 1 level inside the bucket root).
        let bucketOK: Bool
        if components[0] == "Library" {
            if components.count >= 3 && allowedLibraryTrashBuckets.contains(components[1]) {
                guard !isProtectedTrashEntryName(components[2]) else { return false }
                bucketOK = true
            } else if allowTelegramDownloads,
                      components.count >= 4,
                      components[1] == "Messages",
                      components[2] == "Attachments" {
                bucketOK = true
            } else {
                bucketOK = false
            }
        } else if allowTelegramDownloads,
                  components.count >= 3,
                  components[0] == "Downloads",
                  components[1] == "Telegram Desktop" {
            bucketOK = true
        } else {
            bucketOK = false
        }
        guard bucketOK else { return false }

        if allowTelegramDownloads {
            let lowerComponents = components.map { $0.lowercased() }
            if lowerComponents.contains(where: { ["keychain", "accounts-metadata", "shared-data", "db", "state"].contains($0) }) {
                return false
            }
            if let leaf = lowerComponents.last,
               leaf.hasSuffix(".db") || leaf.hasSuffix(".db-wal") || leaf.hasSuffix(".db-shm")
                || leaf.hasSuffix(".sqlite") || leaf.hasSuffix(".plist") {
                return false
            }
        }

        // Walk every component from canonHome down to the target, rejecting any symlink along the path.
        var cursor = canonHome
        for component in components {
            cursor = (cursor as NSString).appendingPathComponent(component)
            guard let attrs = try? fm.attributesOfItem(atPath: cursor),
                  let ftype = attrs[.type] as? FileAttributeType,
                  ftype != .typeSymbolicLink else {
                return false
            }
        }
        return true
    }

    private nonisolated static func collectBundleAndEmbeddedIDs(at appPath: String, into ids: inout Set<String>) {
        if let id = Bundle(path: appPath)?.bundleIdentifier {
            ids.insert(id)
        }
        let fm = FileManager.default
        let embeddedDirs = [
            (appPath as NSString).appendingPathComponent("Contents/PlugIns"),
            (appPath as NSString).appendingPathComponent("Contents/Library/LoginItems"),
        ]
        for dir in embeddedDirs {
            guard let entries = try? fm.contentsOfDirectory(atPath: dir) else { continue }
            for entry in entries where entry.hasSuffix(".appex") || entry.hasSuffix(".app") {
                let sub = (dir as NSString).appendingPathComponent(entry)
                if let id = Bundle(path: sub)?.bundleIdentifier {
                    ids.insert(id)
                }
            }
        }
    }

    /// The bundle ID macOS recorded for a sandbox container whose folder is named by a UUID.
    private nonisolated static func containerBundleID(at path: String) -> String? {
        let url = URL(fileURLWithPath: path).appendingPathComponent(".com.apple.containermanagerd.metadata.plist")
        guard let data = try? Data(contentsOf: url),
              let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any]
        else { return nil }
        return plist["MCMMetadataIdentifier"] as? String
    }

    /// Every running app's ID and where it runs from.
    private static func runningApps() -> [(id: String, path: String)] {
        NSWorkspace.shared.runningApplications.compactMap { app in
            guard let id = app.bundleIdentifier else { return nil }
            return (id, app.bundleURL?.standardizedFileURL.path ?? "")
        }
    }

    /// The leftovers minus anything that belongs to a sibling app which is staying.
    nonisolated static func withoutSiblings(
        _ items: [MaintenanceModels.AppLeftoverItem],
        bundleID: String,
        appPath: String,
        running: [(id: String, path: String)],
        environment: UninstallEnvironment
    ) -> [MaintenanceModels.AppLeftoverItem] {
        let elsewhere = running.filter { !$0.path.hasPrefix(appPath) }.map(\.id)
        var others = installedBundleIDs(runningIDs: elsewhere, excludingApp: appPath,
                                        directories: environment.applicationDirectories)
        // A sibling kept outside the usual folders is known only to LaunchServices.
        others += CleanerSafetyPolicy.siblingCandidates(items, uninstalling: bundleID).filter { id in
            environment.locate(id).map { !$0.hasPrefix(appPath) } ?? false
        }
        return CleanerSafetyPolicy.leftovers(items, uninstalling: bundleID, otherInstalled: others)
    }

    private nonisolated static func installedBundleIDs(
        runningIDs: [String] = [],
        excludingApp: String? = nil,
        directories dirs: [String] = UninstallEnvironment.system.applicationDirectories
    ) -> [String] {
        let fm = FileManager.default
        var ids = Set<String>(runningIDs)
        if let own = Bundle.main.bundleIdentifier { ids.insert(own) }
        for dir in dirs {
            guard let entries = try? fm.contentsOfDirectory(atPath: dir) else { continue }
            for entry in entries where !entry.hasPrefix(".") {
                let path = (dir as NSString).appendingPathComponent(entry)
                if entry.hasSuffix(".app") {
                    if path != excludingApp { collectBundleAndEmbeddedIDs(at: path, into: &ids) }
                } else {
                    // Check one level deep (e.g. /Applications/Utilities, /Applications/Setapp).
                    var isDir: ObjCBool = false
                    if fm.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue,
                       let subEntries = try? fm.contentsOfDirectory(atPath: path) {
                        for sub in subEntries where sub.hasSuffix(".app") && (path as NSString).appendingPathComponent(sub) != excludingApp {
                            collectBundleAndEmbeddedIDs(at: (path as NSString).appendingPathComponent(sub), into: &ids)
                        }
                    }
                }
            }
        }
        return Array(ids)
    }

    private nonisolated static func discoverInstalledApps(measureSizes: Bool) -> [MaintenanceModels.InstalledAppSummary] {
        let fm = FileManager.default
        let home = NSHomeDirectory()
        let dirs: [(dir: String, root: String)] = [
            ("/Applications", "/Applications"),
            (home + "/Applications", home),
        ]
        var out: [MaintenanceModels.InstalledAppSummary] = []
        var seen = Set<String>()
        for (dir, allowedRoot) in dirs {
            guard let entries = try? fm.contentsOfDirectory(atPath: dir) else { continue }
            for entry in entries where entry.hasSuffix(".app") {
                let path = (dir as NSString).appendingPathComponent(entry)
                guard seen.insert(path).inserted,
                      let bundle = Bundle(path: path),
                      let info = bundle.infoDictionary,
                      let bundleID = bundle.bundleIdentifier else { continue }
                let name = (entry as NSString).deletingPathExtension
                let version = (info["CFBundleShortVersionString"] as? String)
                    ?? (info["CFBundleVersion"] as? String)
                    ?? "0"
                let sparkle = (info["SUFeedURL"] as? String).flatMap {
                    $0.lowercased().hasPrefix("https://") ? $0 : nil
                }
                let githubRepo = extractGitHubRepo(fromInfo: info)
                let size: UInt64 = measureSizes
                    ? ZeusRustMaintenanceBridge.dirSizeBytes(path: path, allowedRoot: allowedRoot)
                    : 0
                out.append(MaintenanceModels.InstalledAppSummary(
                    bundleID: bundleID,
                    name: name,
                    version: version,
                    path: path,
                    sizeBytes: size,
                    sparkleFeedURL: sparkle,
                    githubRepo: githubRepo
                ))
            }
        }
        return out.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private nonisolated static func extractGitHubRepo(fromInfo info: [String: Any]) -> String? {
        for key in ["GitHubRepo", "NSHomepage", "Homepage", "SUFeedURL", "CFBundleGetInfoString"] {
            if let value = info[key] as? String,
               let repo = MaintenanceModels.extractGitHubRepo(from: value) {
                return repo
            }
        }
        return nil
    }

    private nonisolated static func locateBrew() -> String? {
        for path in ["/opt/homebrew/bin/brew", "/usr/local/bin/brew"] {
            if FileManager.default.isExecutableFile(atPath: path) { return path }
        }
        return nil
    }

    private nonisolated static func locateMas() -> String? {
        for path in ["/opt/homebrew/bin/mas", "/usr/local/bin/mas"] {
            if FileManager.default.isExecutableFile(atPath: path) { return path }
        }
        return nil
    }

    private struct CommandResult: Sendable {
        let data: Data
        let status: Int32
    }

    private nonisolated static func runCommand(_ executable: String, _ arguments: [String]) async -> String? {
        guard let result = await runCommandResult(executable, arguments) else { return nil }
        return String(data: result.data, encoding: .utf8)
    }

    private nonisolated static func runCommandResult(_ executable: String, _ arguments: [String]) async -> CommandResult? {
        guard let out = await TopBarProcessRunner.run(executable: executable, arguments: arguments, captureStdout: true) else {
            return nil
        }
        return CommandResult(data: out.data, status: out.status)
    }
}
