import Foundation
import ZeusCore

struct ProcessResult: Equatable, Sendable {
    let status: Int32
    let stdout: String
    let stderr: String
    let timedOut: Bool
}

/// Runs a helper without a shell. Injectable so tests launch nothing.
protocol ProcessRunning: Sendable {
    func run(executable: String, arguments: [String], timeout: TimeInterval) async -> ProcessResult
}

struct SystemProcessRunner: ProcessRunning {
    private static let allowedEnvironmentKeys: Set<String> = [
        "PATH", "HOME", "USER", "LOGNAME", "TMPDIR", "LANG", "LC_ALL",
        "XPC_FLAGS", "XPC_SERVICE_NAME", "TERM", "__CF_USER_TEXT_ENCODING",
    ]

    static func sanitizedEnvironment(from source: [String: String] = ProcessInfo.processInfo.environment) -> [String: String] {
        var clean: [String: String] = [:]
        for key in allowedEnvironmentKeys {
            if let value = source[key] { clean[key] = value }
        }
        if clean["PATH"] == nil { clean["PATH"] = "/usr/bin:/bin:/usr/sbin:/sbin" }
        return clean
    }

    func run(executable: String, arguments: [String], timeout: TimeInterval) async -> ProcessResult {
        let env = Self.sanitizedEnvironment()
        return await Task.detached(priority: .userInitiated) {
            let result = BoundedSubprocess.run(
                executable, arguments, environment: env, ownProcessGroup: true,
                timeout: timeout, maxOutputBytes: 1_048_576
            )
            return ProcessResult(status: result.status, stdout: result.output, stderr: result.error, timedOut: result.status == 124)
        }.value
    }
}

enum ShortcutRunOutcome: Equatable, Sendable {
    case ran(output: String)
    case notFound
    case invalidName
    case failed(status: Int32, message: String)
    case timedOut
}

enum ShortcutsBridgeError: Error, Equatable {
    case listFailed(status: Int32, message: String)
    case listTimedOut
}

/// The user's own Shortcuts, by name, through `/usr/bin/shortcuts`. Apple offers no public way to call another
/// app's App Intents, so this is the reachable slice [V]. A name must be in the user's list and is passed as one
/// argument; nothing is built into a shell string.
actor ShortcutsBridge {
    private let runner: any ProcessRunning
    private let executable: String
    private let timeout: TimeInterval
    private var cachedNames: [String]?

    init(runner: any ProcessRunning = SystemProcessRunner(), executable: String = "/usr/bin/shortcuts", timeout: TimeInterval = 30) {
        self.runner = runner
        self.executable = executable
        self.timeout = timeout
    }

    func list(refresh: Bool = false) async throws -> [String] {
        if !refresh, let cachedNames { return cachedNames }
        let result = await runner.run(executable: executable, arguments: ["list"], timeout: 10)
        if result.timedOut { throw ShortcutsBridgeError.listTimedOut }
        guard result.status == 0 else {
            throw ShortcutsBridgeError.listFailed(status: result.status, message: result.stderr.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        var seen = Set<String>()
        let names = result.stdout.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
        cachedNames = names
        return names
    }

    /// A name is safe to pass when it is not empty, is not an option, and has no control characters or path tricks.
    static func isValid(name: String) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("-"), !trimmed.contains("..") else { return false }
        return !trimmed.unicodeScalars.contains { $0.properties.generalCategory == .control || $0.properties.generalCategory == .format }
    }

    func run(name: String) async -> ShortcutRunOutcome {
        guard Self.isValid(name: name) else { return .invalidName }
        guard let names = try? await list() else { return .notFound }
        let wanted = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard let canonical = names.first(where: { $0.lowercased() == wanted }) else { return .notFound }
        let result = await runner.run(executable: executable, arguments: ["run", canonical], timeout: timeout)
        if result.timedOut { return .timedOut }
        guard result.status == 0 else {
            return .failed(status: result.status, message: result.stderr.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return .ran(output: result.stdout.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}

/// Lets the actuator run Shortcuts without knowing about actors.
@MainActor
final class ShortcutsBridgeRunner: AffordanceShortcutRunning {
    private let bridge: ShortcutsBridge
    init(bridge: ShortcutsBridge = ShortcutsBridge()) { self.bridge = bridge }
    func run(name: String) async -> ShortcutRunOutcome { await bridge.run(name: name) }
}
