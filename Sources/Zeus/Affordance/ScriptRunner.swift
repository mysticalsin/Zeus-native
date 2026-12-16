import AppKit
import Foundation
import ZeusCore

struct ScriptExecutionError: Error, Equatable {
    let message: String
}

/// Runs AppleScript source and returns its result as text. Blocking: the runner calls it off the main thread.
protocol ScriptExecuting: Sendable {
    func execute(source: String) throws -> String
}

struct NSAppleScriptExecutor: ScriptExecuting {
    func execute(source: String) throws -> String {
        guard let script = NSAppleScript(source: source) else { throw ScriptExecutionError(message: "The script did not compile.") }
        var errorInfo: NSDictionary?
        let result = script.executeAndReturnError(&errorInfo)
        if let errorInfo {
            throw ScriptExecutionError(message: (errorInfo["NSAppleScriptErrorMessage"] as? String) ?? "The script failed.")
        }
        return result.stringValue ?? ""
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

    init(_ error: ScriptApprovalError) {
        switch error {
        case .missingToken: self = .missingToken
        case .notIssuedForThisScript: self = .notIssuedForThisScript
        case .badSignature: self = .badSignature
        case .expired: self = .expired
        case .alreadyUsed: self = .alreadyUsed
        case .blockedCapabilities(let set): self = .blockedCapabilities(set)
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
        executor: any ScriptExecuting = NSAppleScriptExecutor(),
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

        for target in ScriptPolicy.targetApplications(in: source) {
            guard let bundleID = bundleIDResolver(target) else {
                let name: String
                switch target { case .named(let value), .bundleID(let value): name = value }
                return finish(.refused(.unknownTarget(name: name)), .refused)
            }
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

    // MARK: Execution with a timeout

    private enum Execution: Sendable {
        case finished(String)
        case failed(String)
        case timedOut
    }

    private final class OneShot: @unchecked Sendable {
        private let lock = NSLock()
        private var continuation: CheckedContinuation<Execution, Never>?
        init(_ continuation: CheckedContinuation<Execution, Never>) { self.continuation = continuation }
        func resume(_ value: Execution) {
            lock.lock()
            let pending = continuation
            continuation = nil
            lock.unlock()
            pending?.resume(returning: value)
        }
    }

    /// NSAppleScript cannot be cancelled. On timeout the caller gets `timedOut` at once and the abandoned
    /// script's thread finishes (or hangs) on its own; the timer runs on another queue so it is never blocked by it.
    private func execute(_ source: String) async -> Execution {
        await withCheckedContinuation { (continuation: CheckedContinuation<Execution, Never>) in
            let box = OneShot(continuation)
            let executor = self.executor
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    box.resume(.finished(try executor.execute(source: source)))
                } catch let error as ScriptExecutionError {
                    box.resume(.failed(error.message))
                } catch {
                    box.resume(.failed(String(describing: error)))
                }
            }
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeout) { box.resume(.timedOut) }
        }
    }
}
