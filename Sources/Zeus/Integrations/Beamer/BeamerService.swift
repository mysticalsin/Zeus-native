import AppKit
import ApplicationServices
import Darwin
import Observation
import ZeusCore

/// The real Mac behind `BeamerClient`.
struct SystemBeamerEnvironment: BeamerEnvironment {
    /// Background polling must never raise an Automation TCC prompt on launch; explicit user commands may.
    let allowAutomationPrompt: Bool

    init(allowAutomationPrompt: Bool = false) {
        self.allowAutomationPrompt = allowAutomationPrompt
    }

    var isInstalled: Bool {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: BeamerFiles.bundleID) != nil
            || FileManager.default.fileExists(atPath: BeamerFiles.appPath)
    }
    var isRunning: Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: BeamerFiles.bundleID).isEmpty }
    var accessibilityGranted: Bool { AXIsProcessTrusted() }
    func settingsData() -> Data? { try? Data(contentsOf: BeamerFiles.settings()) }

    func sendToSocket(_ payload: Data) -> Bool {
        UnixSocket.request(path: BeamerFiles.socket().path, payload: payload, expectReply: false, timeout: 1) != nil
    }

    /// osascript with a 6 second ceiling, so a menu that never answers cannot hang Zeus.
    func runScript(_ source: String) -> String? {
        if !allowAutomationPrompt, source.contains("System Events"), !Automation.allowed("com.apple.systemevents") {
            return nil
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", source]
        let out = Pipe()
        process.standardOutput = out
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        let deadline = Date().addingTimeInterval(6)
        while process.isRunning, Date() < deadline { Thread.sleep(forTimeInterval: 0.02) }
        if process.isRunning { process.terminate(); return nil }
        guard process.terminationStatus == 0 else { return nil }
        return String(data: out.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)
    }

    func launch(window: Bool) -> Bool {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: BeamerFiles.bundleID) ?? URL(string: "file://\(BeamerFiles.appPath)") else { return false }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.arguments = window ? [] : ["--hidden"]
        NSWorkspace.shared.openApplication(at: url, configuration: configuration) { _, _ in }
        return true
    }
}

/// Settings › Beamer › Install: copies Beamer.app out of the downloaded disk image.
enum BeamerInstaller {
    /// The newest Beamer-*.dmg in Downloads, if any.
    static func downloadedImage(downloads: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads")) -> URL? {
        let files = (try? FileManager.default.contentsOfDirectory(at: downloads, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        return files.filter { $0.lastPathComponent.hasPrefix("Beamer") && $0.pathExtension.lowercased() == "dmg" }
            .max { a, b in
                let da = (try? a.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                let db = (try? b.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                return da < db
            }
    }

    /// hdiutil attach (with verification), validate bundle ID, save rollback copy, ditto to /Applications, hdiutil detach.
    static func install(from image: URL) async -> String? {
        let fm = FileManager.default
        let mount = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("zeus-beamer-\(UUID().uuidString)")
        do {
            try fm.createDirectory(
                at: mount,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
        } catch {
            return "Couldn't prepare a place to open the disk image."
        }
        defer { try? fm.removeItem(at: mount) }
        guard await run("/usr/bin/hdiutil", ["attach", "-readonly", "-nobrowse", "-mountpoint", mount.path, image.path]) else {
            return "The disk image wouldn't open or failed verification."
        }
        let app = mount.appendingPathComponent("Beamer.app")
        var problem: String?
        var st = stat()
        if lstat(app.path, &st) != 0 || (st.st_mode & S_IFMT) != S_IFDIR {
            problem = "That disk image has no valid Beamer.app directory."
        } else if Bundle(url: app)?.bundleIdentifier != BeamerFiles.bundleID {
            problem = "The app inside that disk image does not match Beamer's bundle identifier."
        } else {
            let destURL = URL(fileURLWithPath: BeamerFiles.appPath)
            var dstStat = stat()
            if lstat(destURL.path, &dstStat) == 0 && (dstStat.st_mode & S_IFMT) == S_IFLNK {
                problem = "Destination \(BeamerFiles.appPath) is a symbolic link; refusing to overwrite."
            } else {
                var rollbackURL: URL?
                var movedExisting = false
                if fm.fileExists(atPath: destURL.path) {
                    let rollbacksDir = ZeusPaths.supportDirectory.appendingPathComponent("Rollbacks", isDirectory: true)
                    try? fm.createDirectory(at: rollbacksDir, withIntermediateDirectories: true)
                    let tag = String(Int(Date().timeIntervalSince1970))
                    let target = rollbacksDir.appendingPathComponent("Beamer-\(tag).app")
                    do {
                        if fm.fileExists(atPath: target.path) { try? fm.removeItem(at: target) }
                        try fm.moveItem(at: destURL, to: target)
                        rollbackURL = target
                        movedExisting = true
                    } catch {
                        problem = "Couldn't create rollback copy of existing Beamer.app."
                    }
                }
                if problem == nil {
                    if !(await run("/usr/bin/ditto", [app.path, destURL.path])) {
                        if movedExisting, let rollbackURL {
                            if fm.fileExists(atPath: destURL.path) { try? fm.removeItem(at: destURL) }
                            try? fm.moveItem(at: rollbackURL, to: destURL)
                        }
                        problem = "Copying Beamer to Applications failed."
                    }
                }
            }
        }
        _ = await run("/usr/bin/hdiutil", ["detach", mount.path])
        return problem
    }

    private static func run(_ executable: String, _ arguments: [String]) async -> Bool {
        await withCheckedContinuation { continuation in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: executable)
            process.arguments = arguments
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            process.terminationHandler = { continuation.resume(returning: $0.terminationStatus == 0) }
            do { try process.run() } catch { continuation.resume(returning: false) }
        }
    }
}

/// What the Settings page, the Continuity tab and the voice commands share.
@MainActor
@Observable
final class BeamerModel {
    static let shared = BeamerModel()

    private(set) var status = BeamerStatus.missing
    /// The Continuity tab speaks where the keyboard is.
    var speakPlace: () -> Void = {}
    private(set) var busy = false
    var message: String?
    /// Counts overlapping commands, so the first to finish cannot clear `busy` under another.
    @ObservationIgnored private var operations = OverlapCounter()
    @ObservationIgnored var onCrossing: ((Bool) -> Void)?
    @ObservationIgnored private let client: BeamerClient
    @ObservationIgnored private let commandClient: BeamerClient
    @ObservationIgnored private var viewers = 0
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var lastCrossed: Bool?

    init(client: BeamerClient? = nil) {
        if let client {
            self.client = client
            self.commandClient = client
        } else {
            self.client = BeamerClient(environment: SystemBeamerEnvironment(allowAutomationPrompt: false))
            self.commandClient = BeamerClient(environment: SystemBeamerEnvironment(allowAutomationPrompt: true))
        }
    }

    var downloadedImage: URL? { BeamerInstaller.downloadedImage() }

    /// Reads state off the main thread (the menu read shells out).
    func refresh() async {
        let client = self.client
        let fresh = await Task.detached { client.status() }.value
        if status != fresh { status = fresh }
        let crossed = fresh.availability == .ready ? fresh.isCrossed : nil
        if let crossed, let before = lastCrossed, crossed != before, SettingsStore.shared.bool("beamer.cue") { onCrossing?(crossed) }
        lastCrossed = crossed
    }

    @discardableResult
    func perform(_ command: BeamerCommand) async -> BeamerOutcome {
        let client = self.commandClient
        beginOperation()
        let outcome = await Task.detached { client.perform(command) }.value
        endOperation()
        message = outcome.message
        try? await Task.sleep(for: .milliseconds(command == .start ? 1500 : 400))
        await refresh()
        return outcome
    }

    private func beginOperation() { operations.begin(); busy = operations.isActive }
    private func endOperation() { operations.end(); busy = operations.isActive }

    func install() async {
        guard let image = downloadedImage else { message = "No Beamer disk image in Downloads. Download Beamer first."; return }
        beginOperation()
        message = "Installing Beamer…"
        let problem = await BeamerInstaller.install(from: image)
        endOperation()
        message = problem ?? "Beamer is in Applications. Open it once and allow what it asks for."
        await refresh()
    }

    /// A page that shows Beamer calls this while it is on screen, so the status keeps up.
    func watch() {
        viewers += 1
        startLoop()
    }

    func unwatch() { viewers = max(0, viewers - 1) }

    /// The cue and the Continuity chip need a slow watcher even with no page open.
    func startBackgroundWatch() { startLoop() }

    private func startLoop() {
        guard loop == nil else { return }
        loop = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refresh()
                let wanted = (self?.viewers ?? 0) > 0
                let cue = SettingsStore.shared.bool("beamer.cue")
                let running = self?.status.isRunning ?? false
                try? await Task.sleep(for: .seconds(wanted ? 3 : (cue && running ? 6 : 20)))
            }
        }
    }

    /// Zeus start: opens Beamer in the menu bar when Settings asks for it.
    func startIfWanted() {
        guard SettingsStore.shared.bool("beamer.autoStart") else { return }
        Task { _ = await perform(.start) }
    }
}
