import Darwin
import Foundation
import Observation
import ZeusCore

/// Opt-in lifecycle controller for the local Kev (`jaredpalmer/kev`) decision server.
/// Never downloads, installs, probes, or spawns processes at app launch: every side effect
/// happens only after the user explicitly enables Kev or clicks Set up, Start, or Test.
@MainActor
@Observable
final class KevSidecarController {
    static let shared = KevSidecarController()

    private(set) var readiness: KevReadiness = .disabled
    private(set) var isLocallyInstalled = false
    private(set) var lastLogLine: String?

    private var process: Process?
    private var retiringProcesses: [Process] = []
    private var stderrCollector: KevPipeTail?
    private var setupTask: Task<Void, Never>?
    private var startTask: Task<Void, Never>?
    private var probeTask: Task<Void, Never>?
    private var runGeneration: UInt64 = 0
    private var probeGeneration: UInt64 = 0

    var isRunningManagedProcess: Bool { process?.isRunning == true }

    private init() {}

    /// Refreshes local install status and optionally probes `/v1/models` when Kev is enabled.
    func refreshStatus(config: KevConfig, apiKey: String?, probeNetwork: Bool, preserveMessage: String? = nil) {
        guard config.enabled else {
            probeGeneration &+= 1
            probeTask?.cancel()
            probeTask = nil
            if !isRunningManagedProcess && !readiness.isBusy {
                readiness = .disabled
            }
            return
        }
        guard let baseURL = config.resolvedBaseURL else {
            readiness = .invalidEndpoint
            return
        }
        guard !readiness.isBusy else { return }

        let generation = runGeneration
        probeGeneration &+= 1
        let probeGen = probeGeneration
        probeTask?.cancel()
        probeTask = Task { [weak self] in
            defer {
                if let self, self.probeGeneration == probeGen, self.runGeneration == generation {
                    self.probeTask = nil
                }
            }
            let installed = await Task.detached { Self.localInstallReady() }.value
            guard let self, !Task.isCancelled, self.probeGeneration == probeGen, self.runGeneration == generation else { return }
            self.isLocallyInstalled = installed

            if probeNetwork {
                let result = await KevDecision.probe(baseURL: baseURL, key: apiKey, timeout: 1.5)
                guard !Task.isCancelled, self.probeGeneration == probeGen, self.runGeneration == generation else { return }
                switch result {
                case .success(let info):
                    self.readiness = .ready(info)
                    if let preserveMessage {
                        self.lastLogLine = preserveMessage
                    } else {
                        self.lastLogLine = nil
                    }
                    return
                case .failure(let error):
                    if !config.isLocalEndpoint || error == .unauthorized {
                        self.readiness = .unreachable(error.message)
                        self.lastLogLine = preserveMessage ?? error.message
                        return
                    }
                }
            }
            if !config.isLocalEndpoint {
                self.readiness = .unreachable("Not verified yet. Click Test to check this remote Kev server.")
            } else if installed {
                self.readiness = .stopped
            } else {
                self.readiness = .notInstalled
            }
            if let preserveMessage { self.lastLogLine = preserveMessage }
        }
    }

    /// Explicit user-initiated connection probe (`GET /v1/models`).
    func probeNow(config: KevConfig, apiKey: String?) {
        guard config.enabled else {
            readiness = .disabled
            return
        }
        guard let baseURL = config.resolvedBaseURL else {
            readiness = .invalidEndpoint
            return
        }
        guard !readiness.isBusy else { return }
        let generation = runGeneration
        probeGeneration &+= 1
        let probeGen = probeGeneration
        probeTask?.cancel()
        lastLogLine = "Checking \(baseURL.absoluteString)..."
        probeTask = Task { [weak self] in
            defer {
                if let self, self.probeGeneration == probeGen, self.runGeneration == generation {
                    self.probeTask = nil
                }
            }
            let installed = await Task.detached { Self.localInstallReady() }.value
            let result = await KevDecision.probe(baseURL: baseURL, key: apiKey, timeout: 2.5)
            guard let self, !Task.isCancelled, self.probeGeneration == probeGen, self.runGeneration == generation else { return }
            self.isLocallyInstalled = installed
            switch result {
            case .success(let info):
                self.readiness = .ready(info)
                self.lastLogLine = "Connected to \(info.compactSummary)."
            case .failure(let error):
                self.readiness = .unreachable(error.message)
                self.lastLogLine = error.message
            }
        }
    }

    /// Explicit user-initiated setup: fetches the pinned `jaredpalmer/kev` commit into
    /// `Application Support/Zeus/Kev/repo` and runs `uv sync --extra serve --no-dev`.
    /// Cancellable via Stop/Cancel, toggle-off, or quit; never invokes `pip install kev`
    /// and never overlaps a prior install subprocess.
    func install(config: KevConfig) {
        guard !readiness.isBusy, setupTask == nil else { return }
        probeGeneration &+= 1
        probeTask?.cancel()
        probeTask = nil
        runGeneration &+= 1
        let generation = runGeneration
        readiness = .installing
        lastLogLine = "Installing Kev from source with uv. The first setup downloads MLX and PyTorch packages."

        setupTask = Task { [weak self] in
            defer {
                if let self, self.runGeneration == generation {
                    self.setupTask = nil
                }
            }
            let outcome = await Self.runCancellableInstallSteps()
            let installed = await Task.detached { Self.localInstallReady() }.value
            guard let self else { return }
            self.isLocallyInstalled = installed
            guard !Task.isCancelled, self.runGeneration == generation else { return }
            if let failure = outcome {
                self.readiness = .unreachable(failure)
                self.lastLogLine = failure
            } else {
                self.readiness = config.enabled ? .stopped : .disabled
                self.lastLogLine = "Kev is installed. Click Start to launch the local server."
            }
        }
    }

    /// Explicit user-initiated local server launch bound strictly to `127.0.0.1`.
    /// When `supersedeStarting` is true (e.g., model/key changed during restart), cancels any
    /// previous start attempt and waits for the prior managed process to exit before rebinding.
    func start(config: KevConfig, apiKey: String?, supersedeStarting: Bool = false) {
        guard config.enabled else {
            readiness = .disabled
            return
        }
        guard let baseURL = config.resolvedBaseURL else {
            readiness = .invalidEndpoint
            return
        }
        guard let port = KevEndpointPolicy.sidecarPort(for: baseURL),
              let arguments = KevSidecarPlan.pythonServeArguments(model: config.model, port: port) else {
            let message = "Local Kev needs an http://127.0.0.1 URL with a port from 1024 to 65535."
            readiness = .unreachable(message)
            lastLogLine = message
            return
        }
        if readiness == .installing || setupTask != nil { return }
        if readiness == .starting && !supersedeStarting { return }

        startTask?.cancel()
        startTask = nil
        probeGeneration &+= 1
        probeTask?.cancel()
        probeTask = nil
        stopManagedProcess()
        let priorProcesses = activeRetiringProcesses()
        runGeneration &+= 1
        let generation = runGeneration
        readiness = .starting
        lastLogLine = "Starting \(config.model.shortName) on 127.0.0.1:\(port). First load downloads weights from Hugging Face."

        startTask = Task { [weak self] in
            defer {
                if let self, self.runGeneration == generation {
                    self.startTask = nil
                }
            }
            for priorProcess in priorProcesses {
                await Self.awaitExit(of: priorProcess, graceSeconds: 3.0)
                guard let self, !Task.isCancelled, self.runGeneration == generation else { return }
            }
            self?.pruneRetiringProcesses()

            // If the user already started kev.serve externally on this port, attach cleanly.
            if case .success(let existing) = await KevDecision.probe(baseURL: baseURL, key: apiKey, timeout: 1.0) {
                guard let self, !Task.isCancelled, self.runGeneration == generation else { return }
                self.readiness = .ready(existing)
                self.lastLogLine = "Connected to an already running Kev server on 127.0.0.1:\(port)."
                return
            }

            let installed = await Task.detached { Self.localInstallReady() }.value
            guard let self, !Task.isCancelled, self.runGeneration == generation else { return }
            self.isLocallyInstalled = installed
            guard installed else {
                self.readiness = .notInstalled
                self.lastLogLine = "Kev is not installed yet. Click Set up Kev first."
                return
            }

            let pythonURL = KevSidecarPlan.venvPythonPath()
            let repoURL = KevSidecarPlan.repoDirectory()
            let proc = Process()
            proc.executableURL = pythonURL
            proc.currentDirectoryURL = repoURL
            proc.arguments = arguments

            var env = Self.augmentedEnvironment()
            env["PYTHONUNBUFFERED"] = "1"
            if let key = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty {
                env["KEV_API_KEY"] = key
            } else {
                env.removeValue(forKey: "KEV_API_KEY")
            }
            proc.environment = env

            let errPipe = Pipe()
            proc.standardInput = FileHandle.nullDevice
            proc.standardOutput = FileHandle.nullDevice
            proc.standardError = errPipe

            let collector = KevPipeTail(handle: errPipe.fileHandleForReading)
            Self.attachProcessHandlers(process: proc, collector: collector) { [weak self] status, detail in
                Task { @MainActor [weak self] in
                    self?.handleManagedExit(generation: generation, status: status, detail: detail)
                }
            }

            do {
                try proc.run()
            } catch {
                proc.terminationHandler = nil
                collector.cancel()
                try? errPipe.fileHandleForWriting.close()
                let message = "Could not launch Kev: \(error.localizedDescription)"
                self.readiness = .unreachable(message)
                self.lastLogLine = message
                return
            }
            try? errPipe.fileHandleForWriting.close()
            self.process = proc
            self.stderrCollector = collector

            // First launch downloads the checkpoint from Hugging Face and compiles MLX graphs; allow up to 3 minutes.
            for _ in 0..<360 {
                try? await Task.sleep(for: .milliseconds(500))
                guard !Task.isCancelled, self.runGeneration == generation else { return }
                guard self.process?.isRunning == true else { return }
                if case .success(let info) = await KevDecision.probe(baseURL: baseURL, key: apiKey, timeout: 1.5) {
                    guard !Task.isCancelled, self.runGeneration == generation else { return }
                    self.readiness = .ready(info)
                    self.lastLogLine = nil
                    return
                }
            }

            guard !Task.isCancelled, self.runGeneration == generation else { return }
            let detail = collector.snapshotLine()
            self.stopManagedProcess()
            let message = detail.isEmpty
                ? "Kev did not become ready in time. Try starting it again."
                : "Kev timed out during startup: \(detail)"
            self.readiness = .unreachable(message)
            self.lastLogLine = message
        }
    }

    /// Stops any Zeus-managed local Kev process or cancels an in-flight setup without blocking main.
    func stop(config: KevConfig, apiKey: String?) {
        let wasInstalling = readiness == .installing || setupTask != nil
        let wasManaged = isRunningManagedProcess || readiness == .starting
        runGeneration &+= 1
        probeGeneration &+= 1
        setupTask?.cancel()
        setupTask = nil
        startTask?.cancel()
        startTask = nil
        probeTask?.cancel()
        probeTask = nil
        stopManagedProcess()
        if !config.enabled {
            readiness = .disabled
            lastLogLine = nil
            return
        }
        if wasInstalling {
            readiness = isLocallyInstalled ? .stopped : .notInstalled
            lastLogLine = "Cancelled Kev setup."
        } else if wasManaged {
            readiness = .stopped
            lastLogLine = "Stopped local Kev server."
        } else {
            refreshStatus(
                config: config,
                apiKey: apiKey,
                probeNetwork: true,
                preserveMessage: "Zeus is not managing this Kev server. Stop the external process if you want it off."
            )
        }
    }

    /// Non-blocking termination hook called from `AppDelegate.applicationWillTerminate`.
    func shutdown() {
        runGeneration &+= 1
        probeGeneration &+= 1
        setupTask?.cancel()
        setupTask = nil
        startTask?.cancel()
        startTask = nil
        probeTask?.cancel()
        probeTask = nil
        stopManagedProcess()
    }

    private func handleManagedExit(generation: UInt64, status: Int32, detail: String) {
        guard runGeneration == generation else { return }
        process = nil
        stderrCollector = nil
        let message = detail.isEmpty
            ? "Local Kev server stopped (exit \(status))."
            : "Local Kev server stopped: \(detail)"
        readiness = .unreachable(message)
        lastLogLine = message
    }

    private func stopManagedProcess() {
        stderrCollector?.cancel()
        stderrCollector = nil
        pruneRetiringProcesses()
        guard let proc = process else { return }
        proc.terminationHandler = nil
        if proc.isRunning {
            Self.terminateWithFallback(proc)
            retiringProcesses.append(proc)
        }
        process = nil
    }

    private func pruneRetiringProcesses() {
        retiringProcesses.removeAll { !$0.isRunning }
    }

    private func activeRetiringProcesses() -> [Process] {
        pruneRetiringProcesses()
        return retiringProcesses
    }

    private nonisolated static func awaitExit(of process: Process, graceSeconds: Double) async {
        let checks = max(1, Int(graceSeconds / 0.05))
        for _ in 0..<checks {
            if !process.isRunning { return }
            try? await Task.sleep(for: .milliseconds(50))
        }
        let pid = process.processIdentifier
        if process.isRunning, pid > 0 {
            _ = Darwin.kill(pid, SIGKILL)
            for _ in 0..<10 {
                if !process.isRunning { return }
                try? await Task.sleep(for: .milliseconds(50))
            }
        }
    }

    private nonisolated static func terminateWithFallback(_ proc: Process) {
        guard proc.isRunning else { return }
        proc.terminate()
        let pid = proc.processIdentifier
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 2) {
            if proc.isRunning, pid > 0 {
                _ = Darwin.kill(pid, SIGKILL)
            }
        }
    }

    private nonisolated static func attachProcessHandlers(
        process: Process,
        collector: KevPipeTail,
        onExit: @escaping @Sendable (Int32, String) -> Void
    ) {
        collector.start()
        process.terminationHandler = { proc in
            let detail = collector.finish()
            onExit(proc.terminationStatus, detail)
        }
    }

    private nonisolated static func localInstallReady() -> Bool {
        let fm = FileManager.default
        let pyproject = KevSidecarPlan.repoDirectory().appendingPathComponent("pyproject.toml").path
        let python = KevSidecarPlan.venvPythonPath().path
        return fm.fileExists(atPath: pyproject) && fm.isExecutableFile(atPath: python)
    }

    private nonisolated static func augmentedEnvironment() -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let extra = ["\(home)/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", "\(home)/.cargo/bin"]
        let current = env["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
        env["PATH"] = (extra + [current]).joined(separator: ":")
        return env
    }

    private nonisolated static func runCancellableInstallSteps() async -> String? {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser.path
        guard let gitPath = KevSidecarPlan.gitSearchPaths().first(where: { fm.isExecutableFile(atPath: $0) }) else {
            return "Git is not installed. Run xcode-select --install in Terminal, then retry."
        }
        guard let uvPath = KevSidecarPlan.uvSearchPaths(home: home).first(where: { fm.isExecutableFile(atPath: $0) }) else {
            return "uv is not installed. Install it with brew install uv, then retry."
        }

        let installDir = KevSidecarPlan.installDirectory()
        let repoDir = KevSidecarPlan.repoDirectory()
        do {
            try fm.createDirectory(at: installDir, withIntermediateDirectories: true)
            try fm.createDirectory(at: repoDir, withIntermediateDirectories: true)
        } catch {
            return "Could not create Kev folder: \(error.localizedDescription)"
        }

        let env = augmentedEnvironment()
        let gitDir = repoDir.appendingPathComponent(".git").path
        if !fm.fileExists(atPath: gitDir) {
            let initResult = await runCancellableStep(gitPath, KevSidecarPlan.initArguments(repoDirectory: repoDir), environment: env, timeout: 30)
            guard !Task.isCancelled else { return nil }
            guard initResult.status == 0 else {
                return initResult.detail.isEmpty ? "Could not initialize Kev repository." : "Git init failed: \(initResult.detail)"
            }
        }

        let fetchResult = await runCancellableStep(gitPath, KevSidecarPlan.fetchArguments(repoDirectory: repoDir), environment: env, timeout: 120)
        guard !Task.isCancelled else { return nil }
        guard fetchResult.status == 0 else {
            return fetchResult.detail.isEmpty ? "Could not fetch Kev from GitHub." : "Git fetch failed: \(fetchResult.detail)"
        }

        let checkoutResult = await runCancellableStep(gitPath, KevSidecarPlan.checkoutArguments(repoDirectory: repoDir), environment: env, timeout: 60)
        guard !Task.isCancelled else { return nil }
        guard checkoutResult.status == 0 else {
            return checkoutResult.detail.isEmpty ? "Could not check out Kev source." : "Git checkout failed: \(checkoutResult.detail)"
        }

        let syncResult = await runCancellableStep(uvPath, KevSidecarPlan.syncArguments(repoDirectory: repoDir), environment: env, timeout: 900)
        guard !Task.isCancelled else { return nil }
        guard syncResult.status == 0 else {
            return syncResult.detail.isEmpty ? "uv sync failed while setting up Kev." : "uv sync failed: \(syncResult.detail)"
        }

        guard localInstallReady() else {
            return "Kev finished syncing, but its Python environment was not found."
        }
        return nil
    }

    private struct StepResult: Sendable {
        let status: Int32
        let detail: String
    }

    private final class StepLaunchState: @unchecked Sendable {
        private let lock = NSLock()
        private var cancelled = false
        private var launched = false
        private var finished = false
        private var timeoutTask: Task<Void, Never>?

        func canLaunch() -> Bool {
            lock.withLock { !cancelled && !finished }
        }

        /// Marks the process as launched; returns true if cancellation already occurred while launching.
        func markLaunched() -> Bool {
            lock.withLock {
                launched = true
                return cancelled && !finished
            }
        }

        func installTimeout(_ task: Task<Void, Never>) {
            let shouldCancel = lock.withLock { () -> Bool in
                if finished || cancelled { return true }
                timeoutTask = task
                return false
            }
            if shouldCancel { task.cancel() }
        }

        func markFinished() {
            let task = lock.withLock { () -> Task<Void, Never>? in
                finished = true
                let t = timeoutTask
                timeoutTask = nil
                return t
            }
            task?.cancel()
        }

        func markCancelled() -> Bool {
            let (shouldTerminate, task) = lock.withLock { () -> (Bool, Task<Void, Never>?) in
                cancelled = true
                let t = timeoutTask
                timeoutTask = nil
                return (launched && !finished, t)
            }
            task?.cancel()
            return shouldTerminate
        }
    }

    /// Runs a single install step (`git` or `uv`) without a shell; cancels and terminates the child
    /// (with `SIGKILL` fallback) cleanly if the parent Task is cancelled or the timeout elapses.
    private nonisolated static func runCancellableStep(
        _ executable: String,
        _ arguments: [String],
        environment: [String: String],
        timeout: TimeInterval
    ) async -> StepResult {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: executable)
        proc.arguments = arguments
        proc.environment = environment
        let pipe = Pipe()
        proc.standardInput = FileHandle.nullDevice
        proc.standardOutput = pipe
        proc.standardError = pipe

        let collector = KevPipeTail(handle: pipe.fileHandleForReading)
        let launchState = StepLaunchState()

        return await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<StepResult, Never>) in
                if Task.isCancelled || !launchState.canLaunch() {
                    try? pipe.fileHandleForWriting.close()
                    continuation.resume(returning: StepResult(status: 130, detail: ""))
                    return
                }
                collector.start()
                proc.terminationHandler = { finished in
                    launchState.markFinished()
                    let detail = collector.finish()
                    continuation.resume(returning: StepResult(status: finished.terminationStatus, detail: detail))
                }
                do {
                    try proc.run()
                    try? pipe.fileHandleForWriting.close()
                } catch {
                    launchState.markFinished()
                    proc.terminationHandler = nil
                    collector.cancel()
                    try? pipe.fileHandleForWriting.close()
                    continuation.resume(returning: StepResult(status: 126, detail: KevSidecarPlan.sanitizeDiagnosticLine(error.localizedDescription)))
                    return
                }
                if launchState.markLaunched() || Task.isCancelled {
                    Self.terminateWithFallback(proc)
                    return
                }
                let timeoutTask = Task {
                    try? await Task.sleep(for: .seconds(timeout))
                    guard !Task.isCancelled else { return }
                    Self.terminateWithFallback(proc)
                }
                launchState.installTimeout(timeoutTask)
            }
        } onCancel: {
            if launchState.markCancelled() {
                Self.terminateWithFallback(proc)
            }
        }
    }
}

/// Lock-protected pipe tail collector: avoids cross-thread FileHandle.close() hazards against a live
/// readabilityHandler and safely drains remaining buffered bytes without blocking if a grandchild keeps the pipe open.
private final class KevPipeTail: @unchecked Sendable {
    private let lock = NSLock()
    private let handle: FileHandle
    private var buffer = Data()
    private var finished = false
    private let maxBytes = 8192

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
                return
            }
            appendLocked(chunk)
        }
    }

    func finish() -> String {
        let text = lock.withLock { () -> String in
            finished = true
            handle.readabilityHandler = nil
            drainReadyBytesLocked()
            return String(decoding: buffer, as: UTF8.self)
        }
        return KevSidecarPlan.sanitizeDiagnosticLine(text)
    }

    func snapshotLine() -> String {
        let text = lock.withLock { String(decoding: buffer, as: UTF8.self) }
        return KevSidecarPlan.sanitizeDiagnosticLine(text)
    }

    func cancel() {
        lock.withLock {
            finished = true
            handle.readabilityHandler = nil
        }
    }

    private func drainReadyBytesLocked() {
        let fd = handle.fileDescriptor
        guard fd >= 0 else { return }
        var scratch = [UInt8](repeating: 0, count: 4096)
        var timeoutMs: Int32 = 50
        for _ in 0..<16 {
            var pfd = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            let ready = Darwin.poll(&pfd, 1, timeoutMs)
            timeoutMs = 0
            guard ready > 0, (pfd.revents & Int16(POLLIN)) != 0 else { break }
            let count = Darwin.read(fd, &scratch, scratch.count)
            if count <= 0 { break }
            appendLocked(Data(scratch.prefix(count)))
        }
    }

    private func appendLocked(_ chunk: Data) {
        buffer.append(chunk)
        if buffer.count > maxBytes {
            buffer.removeFirst(buffer.count - maxBytes)
        }
    }
}
