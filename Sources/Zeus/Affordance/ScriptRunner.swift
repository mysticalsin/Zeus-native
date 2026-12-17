import AppKit
import Foundation
import ZeusCore

enum ScriptExecutionOutcome: Equatable, Sendable {
    case finished(String)
    case failed(String)
    case timedOut
}

/// Runs AppleScript source and returns its result as text. The executor owns the timeout: when it says
/// `timedOut` the script is no longer running.
protocol ScriptExecuting: Sendable {
    func execute(source: String, timeout: TimeInterval) async -> ScriptExecutionOutcome
}

/// Starts a helper process with the given stdin, argv only (no shell), and kills it at the deadline.
protocol ScriptProcessRunning: Sendable {
    func run(executable: String, arguments: [String], input: Data, environment: [String: String]?, timeout: TimeInterval) async -> ProcessResult
}

struct SystemScriptProcessRunner: ScriptProcessRunning {
    func run(executable: String, arguments: [String], input: Data, environment: [String: String]?, timeout: TimeInterval) async -> ProcessResult {
        await Task.detached(priority: .userInitiated) {
            let result = BoundedSubprocess.run(
                executable, arguments, input: input, environment: environment, ownProcessGroup: true, timeout: timeout, maxOutputBytes: 1_048_576
            )
            return ProcessResult(status: result.status, stdout: result.output, stderr: result.error, timedOut: result.status == 124)
        }.value
    }
}

/// Runs approved source in a child `/usr/bin/osascript` that reads the script from stdin.
struct OsascriptProcessExecutor: ScriptExecuting {
    var runner: any ScriptProcessRunning = SystemScriptProcessRunner()
    static let executable = "/usr/bin/osascript"
    /// What the child sees: a fixed PATH, the home folder and a locale. Zeus's own environment (tokens, proxy
    /// settings, anything a launcher exported) is never handed to a script the model wrote.
    static var minimalEnvironment: [String: String] {
        ["PATH": "/usr/bin:/bin", "HOME": NSHomeDirectory(), "LANG": "en_US.UTF-8"]
    }

    /// The child is killed at the deadline (SIGTERM, then SIGKILL), so a script that times out is no longer
    /// running. In-process `NSAppleScript` could not offer that: it is main-thread-only and cannot be stopped.
    func execute(source: String, timeout: TimeInterval) async -> ScriptExecutionOutcome {
        let result = await runner.run(executable: Self.executable, arguments: ["-"], input: Data(source.utf8), environment: Self.minimalEnvironment, timeout: timeout)
        if result.timedOut || result.status == 124 { return .timedOut }
        if result.status == 0 { return .finished(result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)) }
        let message = result.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        return .failed(message.isEmpty ? "osascript exited with status \(result.status)" : message)
    }
}

enum ScriptRunRefusal: Equatable, Sendable {
    case missingToken
    case notIssuedForThisScript
    case badSignature
    case expired
    case alreadyUsed
    case blockedCapabilities(Set<ScriptCapability>)
    case unknownTarget(name: String)
    case nonLiteralTarget
    case targetsNotResolved
    case targetsChanged

    init(_ error: ScriptApprovalError) {
        switch error {
        case .missingToken: self = .missingToken
        case .notIssuedForThisScript: self = .notIssuedForThisScript
        case .badSignature: self = .badSignature
        case .expired: self = .expired
        case .alreadyUsed: self = .alreadyUsed
        case .blockedCapabilities(let set): self = .blockedCapabilities(set)
        case .nonLiteralTarget: self = .nonLiteralTarget
        case .targetsNotResolved: self = .targetsNotResolved
        }
    }
}

enum ScriptRunOutcome: Equatable, Sendable {
    case ran(output: String)
    case refused(ScriptRunRefusal)
    case needsAutomationPermission(bundleID: String)
    case targetNotRunning(bundleID: String)
    case timedOut
    case failed(message: String)
}

/// The journal line for one script: the hash and what happened, never the source.
struct ScriptRunRecord: Equatable, Sendable {
    enum Outcome: String, Sendable { case ran, refused, needsPermission, timedOut, failed }
    let scriptHash: String
    let outcome: Outcome
    let durationMs: Int
}

/// Runs a model-written AppleScript only with an approval token the review card issued for that exact script.
///
/// Order: the token is checked (without using it up), the static policy is checked again against what the
/// approval named, every addressed app's Automation permission is read (never requested), and only then is the
/// token redeemed and the script run with a timeout. A script that cannot start leaves its approval usable.
final class ScriptRunner: @unchecked Sendable {
    private let authority: ScriptApprovalAuthority
    private let executor: any ScriptExecuting
    private let permission: any AutomationPermissionChecking
    private let bundleIDResolver: @Sendable (ScriptTarget) -> String?
    private let timeout: TimeInterval
    private let log: @Sendable (ScriptRunRecord) -> Void

    init(
        authority: ScriptApprovalAuthority,
        executor: any ScriptExecuting = OsascriptProcessExecutor(),
        permission: any AutomationPermissionChecking = SystemAutomationPermission(),
        bundleIDResolver: @escaping @Sendable (ScriptTarget) -> String? = ScriptRunner.resolveWithWorkspace,
        timeout: TimeInterval = 30,
        log: @escaping @Sendable (ScriptRunRecord) -> Void = { _ in }
    ) {
        self.authority = authority
        self.executor = executor
        self.permission = permission
        self.bundleIDResolver = bundleIDResolver
        self.timeout = timeout
        self.log = log
    }

    /// Finds an installed app by name or bundle id. Launch Services lookup only; nothing is launched.
    static func resolveWithWorkspace(_ target: ScriptTarget) -> String? {
        switch target {
        case .bundleID(let id): return id
        case .named(let name):
            let workspace = NSWorkspace.shared
            guard let path = workspace.fullPath(forApplication: name), let bundle = Bundle(path: path) else { return nil }
            return bundle.bundleIdentifier
        }
    }

    func run(source: String, token: ScriptApprovalToken?) async -> ScriptRunOutcome {
        let started = ContinuousClock.now
        let hash = ScriptHash.sha256Hex(source)
        func finish(_ outcome: ScriptRunOutcome, _ kind: ScriptRunRecord.Outcome) -> ScriptRunOutcome {
            let elapsed = ContinuousClock.now - started
            let milliseconds = Int(elapsed.components.seconds * 1000 + elapsed.components.attoseconds / 1_000_000_000_000_000)
            log(ScriptRunRecord(scriptHash: hash, outcome: kind, durationMs: milliseconds))
            return outcome
        }

        let named: Set<ScriptCapability>
        do { named = try authority.validate(token, source: source) } catch let error as ScriptApprovalError {
            return finish(.refused(ScriptRunRefusal(error)), .refused)
        } catch {
            return finish(.refused(.badSignature), .refused)
        }

        let blocked = ScriptPolicy.blocked(source: source, named: named)
        guard blocked.isEmpty else { return finish(.refused(.blockedCapabilities(blocked)), .refused) }

        // Resolve every addressed app first, and require that they are the apps the card was shown for: a name can
        // point at another app by the time the script runs (a second copy installed, an app renamed).
        var resolved: [(target: ScriptTarget, bundleID: String)] = []
        for target in ScriptPolicy.targetApplications(in: source) {
            guard let bundleID = bundleIDResolver(target) else {
                let name: String
                switch target { case .named(let value), .bundleID(let value): name = value }
                return finish(.refused(.unknownTarget(name: name)), .refused)
            }
            resolved.append((target, bundleID))
        }
        guard Set(resolved.map(\.bundleID)) == (token?.targetBundleIDs ?? []) else { return finish(.refused(.targetsChanged), .refused) }

        for (_, bundleID) in resolved {
            switch permission.status(forBundleID: bundleID) {
            case .granted: continue
            case .denied, .notDetermined: return finish(.needsAutomationPermission(bundleID: bundleID), .needsPermission)
            case .targetNotRunning: return finish(.targetNotRunning(bundleID: bundleID), .needsPermission)
            }
        }

        do { _ = try authority.redeem(token, source: source) } catch let error as ScriptApprovalError {
            return finish(.refused(ScriptRunRefusal(error)), .refused)
        } catch {
            return finish(.refused(.badSignature), .refused)
        }

        switch await execute(source) {
        case .finished(let output): return finish(.ran(output: output), .ran)
        case .failed(let message): return finish(.failed(message: message), .failed)
        case .timedOut: return finish(.timedOut, .timedOut)
        }
    }

    private func execute(_ source: String) async -> ScriptExecutionOutcome {
        await executor.execute(source: source, timeout: timeout)
    }
}
