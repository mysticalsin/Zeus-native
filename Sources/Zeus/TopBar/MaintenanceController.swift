import AppKit
import Darwin
import Foundation
import Observation
import ZeusCore

/// Strictly on-demand macOS Maintenance utilities:
/// - Active listening TCP ports (`lsof`) + safe `SIGTERM` stop
/// - Homebrew outdated packages (`brew outdated --json=v2`) + explicit upgrade
/// - Trash-only app cleaner & uninstaller (`FileManager.trashItem`, never `rm -rf`)
/// - On-demand Sparkle HTTPS app update scanner
///
/// Nothing here runs at launch, polls in the background, or touches the network until explicitly invoked.
@MainActor
@Observable
final class MaintenanceController {
    static let shared = MaintenanceController()

    private(set) var ports: [MaintenanceModels.ListeningPort] = []
    private(set) var brewOutdated: [MaintenanceModels.BrewOutdatedItem] = []
    private(set) var appUpdates: [MaintenanceModels.AppUpdateNotice] = []
    private(set) var busyMessage: String?
    private(set) var lastStatus: String?

    // MARK: Ports

    func refreshPorts(completion: (@MainActor @Sendable ([MaintenanceModels.ListeningPort]) -> Void)? = nil) {
        Task.detached(priority: .userInitiated) {
            let output = await Self.runCommand("/usr/sbin/lsof", ["-iTCP", "-sTCP:LISTEN", "-n", "-P", "-F", "pcn"]) ?? ""
            let parsed = MaintenanceModels.parseLsofPorts(output)
            await MainActor.run {
                self.ports = parsed
                completion?(parsed)
            }
        }
    }

    @discardableResult
    func stopPort(pid: Int32) -> Bool {
        guard let item = ports.first(where: { $0.pid == pid }), item.canSafelyStop else {
            lastStatus = "Cannot safely stop PID \(pid)."
            return false
        }
        if Darwin.kill(pid, SIGTERM) != 0 {
            let reason = String(cString: strerror(errno))
            lastStatus = "Could not stop \(item.processName) (PID \(pid)): \(reason)."
            return false
        }
        lastStatus = "Sent stop signal to \(item.processName) (PID \(pid))."
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.refreshPorts()
        }
        return true
    }

    // MARK: Homebrew

    func checkHomebrew(preservingStatus: String? = nil) {
        busyMessage = "Checking Homebrew..."
        Task.detached(priority: .userInitiated) {
            guard let brew = Self.locateBrew() else {
                await MainActor.run {
                    self.busyMessage = nil
                    self.lastStatus = preservingStatus ?? "Homebrew is not installed on this Mac."
                }
                return
            }
            let result = await Self.runCommandResult(brew, ["outdated", "--json=v2"])
            let ok = result?.status == 0
            let parsed = ok ? MaintenanceModels.parseBrewOutdated(result?.data ?? Data()) : []
            await MainActor.run {
                self.brewOutdated = parsed
                self.busyMessage = nil
                if let preservingStatus {
                    self.lastStatus = preservingStatus
                } else if !ok {
                    self.lastStatus = "Homebrew check failed (brew exited with an error)."
                } else {
                    self.lastStatus = parsed.isEmpty ? "Homebrew packages are up to date." : "\(parsed.count) Homebrew updates available."
                }
            }
        }
    }

    func upgradeBrewItem(_ item: MaintenanceModels.BrewOutdatedItem) {
        busyMessage = "Upgrading \(item.name)..."
        Task.detached(priority: .userInitiated) {
            guard let brew = Self.locateBrew() else {
                await MainActor.run {
                    self.busyMessage = nil
                    self.lastStatus = "Homebrew is not installed on this Mac."
                }
                return
            }
            let args = item.kind == .cask ? ["upgrade", "--cask", item.name] : ["upgrade", item.name]
            let result = await Self.runCommandResult(brew, args)
            let ok = result?.status == 0
            let statusMessage = ok
                ? "Upgraded \(item.name)."
                : "Upgrade failed for \(item.name)."
            await MainActor.run {
                self.busyMessage = nil
                self.lastStatus = statusMessage
                self.checkHomebrew(preservingStatus: statusMessage)
            }
        }
    }

    // MARK: Trash-only Cleaner & Uninstaller

    /// Lists existing user cache/leftover paths for a chosen `.app` bundle (strictly confined to ~/Library).
    func scanLeftovers(forAppAt appURL: URL) -> [URL] {
        guard let bundle = Bundle(url: appURL), let bundleID = bundle.bundleIdentifier else { return [] }
        let appName = appURL.deletingPathExtension().lastPathComponent
        let paths = MaintenanceModels.confinedLeftoverPaths(
            homeDirectory: NSHomeDirectory(),
            bundleID: bundleID,
            appName: appName
        )
        let fm = FileManager.default
        return paths.compactMap { path in fm.fileExists(atPath: path) ? URL(fileURLWithPath: path) : nil }
    }

    /// Moves a chosen app and its confined ~/Library leftovers to Trash via `FileManager.trashItem`.
    func uninstallAppToTrash(appURL: URL, includeLeftovers: Bool) {
        let standardized = appURL.resolvingSymlinksInPath().standardizedFileURL.path
        if standardized.hasPrefix("/System/Applications/") || standardized == "/System/Applications" {
            lastStatus = "System apps cannot be uninstalled."
            return
        }
        if let targetID = Bundle(url: appURL)?.bundleIdentifier {
            if targetID == Bundle.main.bundleIdentifier {
                lastStatus = "Quit Zeus before moving Zeus to Trash."
                return
            }
            if NSWorkspace.shared.runningApplications.contains(where: { $0.bundleIdentifier == targetID }) {
                lastStatus = "Quit \(appURL.deletingPathExtension().lastPathComponent) before moving it to Trash."
                return
            }
        }
        let fm = FileManager.default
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
            if (try? fm.trashItem(at: item, resultingItemURL: nil)) != nil {
                moved += 1
            }
        }
        lastStatus = "Moved \(appURL.lastPathComponent) and \(max(0, moved - 1)) related items to Trash."
    }

    /// Moves stale user caches inside `~/Library/Caches` (skipping Apple system caches) to Trash.
    func cleanOldUserCaches(olderThanDays days: Int = 30) {
        let cutoff = Date().addingTimeInterval(-TimeInterval(max(1, days)) * 86_400)
        busyMessage = "Cleaning old caches..."
        Task.detached(priority: .utility) {
            let cachesDir = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Caches")
            let fm = FileManager.default
            guard let items = try? fm.contentsOfDirectory(
                at: cachesDir,
                includingPropertiesForKeys: [.contentModificationDateKey],
                options: [.skipsHiddenFiles]
            ) else {
                await MainActor.run {
                    self.busyMessage = nil
                    self.lastStatus = "Could not read user caches."
                }
                return
            }
            var count = 0
            for item in items {
                let name = item.lastPathComponent
                if name.hasPrefix("com.apple.") || name.hasPrefix("CloudKit") { continue }
                guard let modified = try? item.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
                      modified < cutoff else { continue }
                if (try? fm.trashItem(at: item, resultingItemURL: nil)) != nil {
                    count += 1
                }
            }
            let message = count == 0 ? "No old user caches found." : "Moved \(count) old cache folders to Trash."
            await MainActor.run {
                self.busyMessage = nil
                self.lastStatus = message
            }
        }
    }

    // MARK: On-demand Third-Party Sparkle App Updates

    func checkInstalledAppUpdates() {
        busyMessage = "Checking installed apps for updates..."
        Task.detached(priority: .userInitiated) {
            let candidates = Self.discoverSparkleApps()
            var notices: [MaintenanceModels.AppUpdateNotice] = []
            let session = URLSession(configuration: .ephemeral)
            defer { session.finishTasksAndInvalidate() }
            for app in candidates {
                guard let url = URL(string: app.feedURL), url.scheme?.lowercased() == "https" else { continue }
                var req = URLRequest(url: url, timeoutInterval: 6)
                req.cachePolicy = .reloadIgnoringLocalCacheData
                guard let (data, response) = try? await session.data(for: req),
                      let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
                      let xml = String(data: data, encoding: .utf8),
                      let latest = MaintenanceModels.parseSparkleAppcast(xml: xml),
                      MaintenanceModels.isNewerVersion(latest.version, than: app.version) else { continue }
                notices.append(MaintenanceModels.AppUpdateNotice(
                    bundleID: app.bundleID,
                    appName: app.name,
                    installedVersion: app.version,
                    latestVersion: latest.version,
                    downloadURL: latest.url
                ))
            }
            let sorted = notices.sorted { $0.appName.localizedCaseInsensitiveCompare($1.appName) == .orderedAscending }
            await MainActor.run {
                self.appUpdates = sorted
                self.busyMessage = nil
                self.lastStatus = sorted.isEmpty ? "All checked apps are up to date." : "\(sorted.count) app updates found."
            }
        }
    }

    private struct SparkleAppCandidate: Sendable {
        var bundleID: String
        var name: String
        var version: String
        var feedURL: String
    }

    private final class PipeCollector: @unchecked Sendable {
        private let lock = NSLock()
        private let handle: FileHandle
        private var buffer = Data()
        private var finished = false

        init(handle: FileHandle) {
            self.handle = handle
        }

        func start() {
            handle.readabilityHandler = { [weak self] _ in
                self?.readAvailable()
            }
        }

        private func readAvailable() {
            lock.withLock {
                guard !finished else { return }
                let chunk = handle.availableData
                if chunk.isEmpty {
                    handle.readabilityHandler = nil
                } else {
                    buffer.append(chunk)
                }
            }
        }

        func finish() -> Data {
            lock.withLock {
                finished = true
                handle.readabilityHandler = nil
                let tail = handle.readDataToEndOfFile()
                if !tail.isEmpty { buffer.append(tail) }
                return buffer
            }
        }

        func cancel() {
            lock.withLock {
                finished = true
                handle.readabilityHandler = nil
            }
        }
    }

    private nonisolated static func discoverSparkleApps() -> [SparkleAppCandidate] {
        let fm = FileManager.default
        let dirs = ["/Applications", NSHomeDirectory() + "/Applications"]
        var out: [SparkleAppCandidate] = []
        for dir in dirs {
            guard let entries = try? fm.contentsOfDirectory(atPath: dir) else { continue }
            for entry in entries where entry.hasSuffix(".app") {
                let path = (dir as NSString).appendingPathComponent(entry)
                guard let bundle = Bundle(path: path),
                      let info = bundle.infoDictionary,
                      let bundleID = bundle.bundleIdentifier,
                      let feed = info["SUFeedURL"] as? String,
                      feed.lowercased().hasPrefix("https://"),
                      let version = (info["CFBundleShortVersionString"] as? String) ?? (info["CFBundleVersion"] as? String) else {
                    continue
                }
                let name = (entry as NSString).deletingPathExtension
                out.append(SparkleAppCandidate(bundleID: bundleID, name: name, version: version, feedURL: feed))
            }
        }
        return out
    }

    private nonisolated static func locateBrew() -> String? {
        for path in ["/opt/homebrew/bin/brew", "/usr/local/bin/brew"] {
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
        guard FileManager.default.isExecutableFile(atPath: executable) else { return nil }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        let pipe = Pipe()
        let collector = PipeCollector(handle: pipe.fileHandleForReading)
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        collector.start()
        return await withCheckedContinuation { continuation in
            process.terminationHandler = { finished in
                continuation.resume(returning: CommandResult(data: collector.finish(), status: finished.terminationStatus))
            }
            do {
                try process.run()
            } catch {
                process.terminationHandler = nil
                collector.cancel()
                continuation.resume(returning: nil)
            }
        }
    }
}
