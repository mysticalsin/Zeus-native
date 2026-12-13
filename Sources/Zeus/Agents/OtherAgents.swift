import Foundation
import Observation
import SwiftUI
import ZeusCore

/// Connects Codex, Gemini CLI and cursor-agent to the notch by adding ZEUS's hook to each
/// tool's own config, with a timestamped backup first. Only ZEUS's entries are ever removed.
enum AgentHookInstaller {
    /// `ZEUS_AGENT_CONFIG_HOME` points the installer at a fake home, for tests and scripts.
    static var home: URL {
        if let override = ProcessInfo.processInfo.environment["ZEUS_AGENT_CONFIG_HOME"], !override.isEmpty {
            return URL(fileURLWithPath: override)
        }
        return FileManager.default.homeDirectoryForCurrentUser
    }

    static func url(_ agent: AgentHookConfig.Agent) -> URL {
        if agent == .codex,
           (ProcessInfo.processInfo.environment["ZEUS_AGENT_CONFIG_HOME"] ?? "").isEmpty,
           let rawCodexHome = ProcessInfo.processInfo.environment["CODEX_HOME"] {
            let codexHome = rawCodexHome.trimmingCharacters(in: .whitespacesAndNewlines)
            if !codexHome.isEmpty {
                return URL(fileURLWithPath: (codexHome as NSString).expandingTildeInPath, isDirectory: true)
                    .appendingPathComponent("hooks.json")
            }
        }
        return home.appendingPathComponent(agent.relativePath)
    }

    /// Whether the agent's CLI looks present (its config folder exists).
    static func isAvailable(_ agent: AgentHookConfig.Agent) -> Bool {
        FileManager.default.fileExists(atPath: url(agent).deletingLastPathComponent().path)
    }

    /// The config file exists but is not strict JSON (a comment, a trailing comma): it is left alone.
    struct UnreadableConfig: LocalizedError {
        let path: String
        var errorDescription: String? { "couldn't read \(path). Fix it or move it aside, then try again." }
    }

    private struct InstalledCacheEntry: Equatable {
        let dev: dev_t
        let ino: ino_t
        let size: off_t
        let mode: mode_t
        let mtimeSec: Int64
        let mtimeNsec: Int64
        let ctimeSec: Int64
        let ctimeNsec: Int64
        let installed: Bool
    }
    private static let installedCacheLock = NSLock()
    private nonisolated(unsafe) static var installedCache: [String: InstalledCacheEntry] = [:]

    static func isInstalled(_ agent: AgentHookConfig.Agent) -> Bool {
        let path = url(agent).path
        var info = stat()
        guard stat(path, &info) == 0 else {
            installedCacheLock.lock()
            installedCache.removeValue(forKey: path)
            installedCacheLock.unlock()
            return false
        }
        let dev = info.st_dev
        let ino = info.st_ino
        let size = info.st_size
        let mode = info.st_mode
        let mtimeSec = Int64(info.st_mtimespec.tv_sec)
        let mtimeNsec = Int64(info.st_mtimespec.tv_nsec)
        let ctimeSec = Int64(info.st_ctimespec.tv_sec)
        let ctimeNsec = Int64(info.st_ctimespec.tv_nsec)
        installedCacheLock.lock()
        if let hit = installedCache[path],
           hit.dev == dev, hit.ino == ino, hit.size == size, hit.mode == mode,
           hit.mtimeSec == mtimeSec, hit.mtimeNsec == mtimeNsec,
           hit.ctimeSec == ctimeSec, hit.ctimeNsec == ctimeNsec {
            installedCacheLock.unlock()
            return hit.installed
        }
        installedCacheLock.unlock()
        let result: Bool
        if let config = try? read(agent) {
            result = AgentHookConfig.isInstalled(in: config, agent: agent)
        } else {
            result = false
        }
        installedCacheLock.lock()
        if installedCache.count >= 32, installedCache[path] == nil {
            installedCache.removeAll(keepingCapacity: true)
        }
        installedCache[path] = InstalledCacheEntry(
            dev: dev, ino: ino, size: size, mode: mode,
            mtimeSec: mtimeSec, mtimeNsec: mtimeNsec,
            ctimeSec: ctimeSec, ctimeNsec: ctimeNsec,
            installed: result
        )
        installedCacheLock.unlock()
        return result
    }

    static func install(_ agent: AgentHookConfig.Agent) throws {
        // Read first: a file that doesn't parse stops here, before anything is written.
        let config = try read(agent)
        try ClaudeHookInstaller.refreshHelper()
        try backup(agent)
        try write(AgentHookConfig.install(into: config, agent: agent, helper: ClaudeHookInstaller.installedHook.path), to: agent)
    }

    static func uninstall(_ agent: AgentHookConfig.Agent) throws {
        guard let config = try read(agent) else { return }
        try backup(agent)
        try write(AgentHookConfig.uninstall(from: config, agent: agent), to: agent)
    }

    static var installedZeusCLI: URL {
        ZeusPaths.binDirectory.appendingPathComponent("zeus")
    }

    static func isGeminiMCPInstalled() -> Bool {
        guard let config = try? read(.gemini) else { return false }
        return AgentHookConfig.isGeminiMCPInstalled(in: config)
    }

    struct MissingZeusCLI: LocalizedError {
        var errorDescription: String? { "The bundled zeus helper binary was not found. Build or install Zeus.app first." }
    }

    static func resolvedZeusCLI() -> URL? {
        CLIInstaller.install()
        let fm = FileManager.default
        if fm.isExecutableFile(atPath: installedZeusCLI.path) { return installedZeusCLI }
        let bundled = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/zeus")
        if fm.isExecutableFile(atPath: bundled.path) { return bundled }
        return nil
    }

    static func installGeminiMCP() throws {
        guard let binary = resolvedZeusCLI() else { throw MissingZeusCLI() }
        let config = try read(.gemini)
        try backup(.gemini)
        let updated = AgentHookConfig.installGeminiMCP(into: config, zeusBinary: binary.path)
        try write(updated, to: .gemini)
    }

    static func uninstallGeminiMCP() throws {
        guard let config = try read(.gemini) else { return }
        try backup(.gemini)
        try write(AgentHookConfig.uninstallGeminiMCP(from: config), to: .gemini)
    }

    /// Nil when the file is missing or empty; throws when it exists but is not a JSON object.
    private static func read(_ agent: AgentHookConfig.Agent) throws -> JSONValue? {
        let target = url(agent)
        guard FileManager.default.fileExists(atPath: target.path) else { return nil }
        let shown = "~/\(agent.relativePath)"
        guard let data = try? Data(contentsOf: target) else { throw UnreadableConfig(path: shown) }
        if data.allSatisfy({ [0x20, 0x09, 0x0A, 0x0D].contains($0) }) { return nil }
        guard let value = try? JSONDecoder().decode(JSONValue.self, from: data), case .object = value else {
            throw UnreadableConfig(path: shown)
        }
        return value
    }

    private static func backup(_ agent: AgentHookConfig.Agent) throws {
        let source = url(agent)
        guard FileManager.default.fileExists(atPath: source.path) else { return }
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        var target = source.deletingLastPathComponent().appendingPathComponent("\(source.lastPathComponent).zeus-backup-\(stamp)")
        var counter = 2
        while FileManager.default.fileExists(atPath: target.path) {
            target = source.deletingLastPathComponent().appendingPathComponent("\(source.lastPathComponent).zeus-backup-\(stamp)-\(counter)")
            counter += 1
        }
        try FileManager.default.copyItem(at: source, to: target)
    }

    private static func write(_ config: JSONValue, to agent: AgentHookConfig.Agent) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let target = url(agent)
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encoder.encode(config).write(to: target, options: .atomic)
        installedCacheLock.lock()
        installedCache.removeValue(forKey: target.path)
        installedCacheLock.unlock()
    }
}

/// The other-agent rows speak whether each one shows in the notch. They do not connect or remove a hook.
enum HookShowVoice {
    @MainActor static var speakHooks: () -> Void = {}
}

/// Settings rows to connect each agent.
@MainActor
@Observable
final class OtherAgentsState {
    static let shared = OtherAgentsState()
    var installed: [AgentHookConfig.Agent: Bool] = [:]
    var geminiMCPInstalled = false
    var problem: String?

    func refresh() {
        for agent in AgentHookConfig.Agent.allCases { installed[agent] = AgentHookInstaller.isInstalled(agent) }
        geminiMCPInstalled = AgentHookInstaller.isGeminiMCPInstalled()
    }

    func set(_ agent: AgentHookConfig.Agent, on: Bool) {
        do {
            if on { try AgentHookInstaller.install(agent) } else { try AgentHookInstaller.uninstall(agent) }
            problem = nil
        } catch {
            problem = "\(agent.title): \(error.localizedDescription)"
        }
        refresh()
    }

    func setGeminiMCP(_ on: Bool) {
        do {
            if on { try AgentHookInstaller.installGeminiMCP() } else { try AgentHookInstaller.uninstallGeminiMCP() }
            problem = nil
        } catch {
            problem = "Gemini CLI MCP: \(error.localizedDescription)"
        }
        refresh()
    }
}

struct OtherAgentsSection: View {
    let state = OtherAgentsState.shared

    var body: some View {
        Section("Other agents") {
            ForEach(AgentHookConfig.Agent.allCases, id: \.self) { agent in
                Toggle(isOn: Binding(get: { state.installed[agent] == true }, set: { state.set(agent, on: $0) })) {
                    VStack(alignment: leadingAlignment, spacing: 2) {
                        Text("Show \(agent.title) in the notch")
                        Text(AgentHookInstaller.isAvailable(agent) ? "Adds Zeus to ~/\(agent.relativePath), with a backup." : "\(agent.title) is not set up on this Mac.")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                }
                .disabled(!AgentHookInstaller.isAvailable(agent) && state.installed[agent] != true)
            }
            Toggle(isOn: Binding(get: { state.geminiMCPInstalled }, set: { state.setGeminiMCP($0) })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Manage Zeus from Gemini CLI (MCP)")
                    Text("Adds zeus mcp to ~/.gemini/settings.json for voice, STT, TTS, and Mac tools.")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            .disabled(!AgentHookInstaller.isAvailable(.gemini) && !state.geminiMCPInstalled)
            if let problem = state.problem {
                Text(problem).font(.callout).foregroundStyle(.red)
            }
            Text("Codex sessions show up from their logs even without this; the hook adds approvals and is instant.")
                .font(.callout).foregroundStyle(.secondary)
        }
        .onAppear { state.refresh() }
    }

    private var leadingAlignment: HorizontalAlignment { .leading }
}

/// Off-main-thread state and filesystem poller for `CodexSessionWatcher`.
private actor CodexPollWorker {
    private let root: URL
    private let idleTimeout: TimeInterval
    private var files: [URL: (offset: Int, watch: CodexRolloutWatch)] = [:]
    private var shown: [URL: (session: String, last: Date)] = [:]
    private var seeded = false

    init(root: URL, idleTimeout: TimeInterval) {
        self.root = root
        self.idleTimeout = idleTimeout
    }

    func seed() {
        guard !seeded else { return }
        seeded = true
        // Start at the end of today's files so old sessions don't replay.
        for url in recentFiles(within: 600) {
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            files[url] = (size, CodexRolloutWatch())
        }
    }

    func poll() -> [HookEvent] {
        guard !Task.isCancelled else { return [] }
        if !seeded { seed() }
        guard !Task.isCancelled else { return [] }
        // Hooks are faster and richer; the watcher steps aside once they are connected.
        // With hooks on, the logs are read only for errors, which the Codex hook does not report.
        let hooksOn = AgentHookInstaller.isInstalled(.codex)
        var events: [HookEvent] = []
        for url in recentFiles(within: 120) {
            if Task.isCancelled { return [] }
            var state = files[url] ?? (0, CodexRolloutWatch())
            var offset = state.offset
            guard let (data, start) = UsageScanner.read(url, from: &offset) else { continue }
            if start == 0 { state.watch = CodexRolloutWatch() }
            let consumed = JSONLines.forEach(data, markers: ["\"session_meta\"", "\"user_message\"", "\"UserMessage\"",
                                                            "\"task_complete\"", "\"task_started\"", "\"turn_context\"",
                                                            "\"function_call\"", "\"custom_tool_call\"", "\"error\""], prefixLimit: 320) { line in
                if let change = state.watch.apply(line: line) {
                    if hooksOn {
                        if case .failed = change { events.append(makeEvent(change, watch: state.watch, file: url)) }
                    } else {
                        events.append(makeEvent(change, watch: state.watch, file: url))
                    }
                }
            }
            state.offset = start + consumed
            files[url] = state
        }
        guard !hooksOn, !Task.isCancelled else { return events }
        let now = Date()
        for (url, entry) in shown where now.timeIntervalSince(entry.last) > idleTimeout && files[url]?.watch.working != true {
            events.append(HookEvent(source: .codex, event: "SessionEnd", session: entry.session, needsDecision: false))
            shown[url] = nil
            files[url] = nil
        }
        return events
    }

    private func makeEvent(_ change: CodexRolloutWatch.Change, watch: CodexRolloutWatch, file: URL) -> HookEvent {
        let session = watch.session ?? file.deletingPathExtension().lastPathComponent
        shown[file] = (session, Date())
        let event: (String, String?, String?) = switch change {
        case .started: ("SessionStart", nil, nil)
        case .prompt(let text): ("UserPromptSubmit", text, nil)
        case .tool(let name): ("PreToolUse", nil, ["shell", "exec", "exec_command", "local_shell"].contains(name) ? "Bash" : name)
        case .finished(let message): ("Stop", message, nil)
        case .failed(let reason): ("StopFailure", reason, nil)
        }
        return HookEvent(source: .codex, event: event.0, session: session, cwd: watch.cwd, tool: event.2,
                         detail: event.1.map { String($0.prefix(400)) }, needsDecision: false)
    }

    private func recentFiles(within seconds: TimeInterval) -> [URL] {
        let cutoff = Date().addingTimeInterval(-seconds)
        let calendar = Calendar.current
        // Rollouts live in YYYY/MM/DD folders; only today's and yesterday's are looked at.
        let days = [Date(), Date().addingTimeInterval(-86_400)].map { date -> URL in
            let parts = calendar.dateComponents([.year, .month, .day], from: date)
            return root.appendingPathComponent(String(format: "%04d/%02d/%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0))
        }
        return days.flatMap { folder -> [URL] in
            let items = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
            return items.filter { url in
                url.pathExtension == "jsonl"
                    && ((try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast) >= cutoff
            }
        }
    }
}

/// Follows Codex from its rollout logs when its hooks are not connected: every 4 seconds it
/// reads only what recently touched files gained. Nothing runs while Codex is idle.
@MainActor
final class CodexSessionWatcher {
    private let ingest: (HookEvent) -> Void
    private var timer: Timer?
    private var pollTask: Task<Void, Never>?
    private var generation: UInt64 = 0
    /// A finished session leaves the notch after this long without new lines.
    static let idleTimeout: TimeInterval = 20 * 60
    private let sessionsRoot: URL
    private let worker: CodexPollWorker

    init(ingest: @escaping (HookEvent) -> Void) {
        self.ingest = ingest
        let codexHome = ProcessInfo.processInfo.environment["CODEX_HOME"].map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex")
        let root = codexHome.appendingPathComponent("sessions", isDirectory: true)
        self.sessionsRoot = root
        self.worker = CodexPollWorker(root: root, idleTimeout: Self.idleTimeout)
    }

    func start() {
        guard timer == nil else { return }
        generation &+= 1
        let gen = generation
        let worker = self.worker
        pollTask?.cancel()
        pollTask = Task(priority: .utility) { [weak self] in
            await worker.seed()
            guard let self, self.generation == gen else { return }
            self.pollTask = nil
        }
        armTimer(interval: FileManager.default.fileExists(atPath: sessionsRoot.path) ? 4 : 30)
    }

    private func armTimer(interval: TimeInterval) {
        timer?.invalidate()
        let nextTimer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.schedulePoll() }
        }
        nextTimer.tolerance = min(interval * 0.25, 5)
        RunLoop.main.add(nextTimer, forMode: .common)
        self.timer = nextTimer
    }

    func stop() {
        generation &+= 1
        timer?.invalidate()
        timer = nil
        pollTask?.cancel()
        pollTask = nil
    }

    private func schedulePoll() {
        guard pollTask == nil else { return }
        let exists = FileManager.default.fileExists(atPath: sessionsRoot.path)
        let desiredInterval: TimeInterval = exists ? 4 : 30
        if let current = timer, abs(current.timeInterval - desiredInterval) > 0.5 {
            armTimer(interval: desiredInterval)
        }
        guard exists else { return }
        let gen = generation
        let worker = self.worker
        pollTask = Task(priority: .utility) { [weak self] in
            let events = await worker.poll()
            guard let self, self.generation == gen, self.timer != nil else { return }
            self.pollTask = nil
            for event in events { self.ingest(event) }
        }
    }
}
