import Foundation
import ZeusCore

/// Which flags an installed CLI defines, read from its `--help` (nothing is sent to a model) and kept until the
/// binary changes. The launch runs off the caller's actor, and callers that arrive while it runs share it.
enum CLIHelpProbe {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var known: [String: Set<String>] = [:]
    nonisolated(unsafe) private static var failed: [String: Date] = [:]
    nonisolated(unsafe) private static var running: [String: Task<Set<String>?, Never>] = [:]
    nonisolated(unsafe) private static var slow: Set<String> = []
    private static let retryCooldown: TimeInterval = 45

    private static func key(_ engine: RouterEngine, _ path: String) -> String {
        // The installed name is often a symlink: an update changes its target, not the link.
        let real = URL(fileURLWithPath: path).resolvingSymlinksInPath().path
        let changed = (try? FileManager.default.attributesOfItem(atPath: real)[.modificationDate]) as? Date
        return "\(engine.rawValue)|\(real)|\(changed?.timeIntervalSince1970 ?? 0)"
    }

    /// What an earlier probe read. Never launches anything, so it is safe on the main actor.
    static func cached(_ engine: RouterEngine, path: String) -> Set<String>? {
        let key = key(engine, path)
        return lock.withLock { known[key] }
    }

    /// Nil: the CLI's help could not be read. `warming` is the talk key's early probe, which leaves a CLI whose
    /// help already timed out to the next turn.
    static func advertised(_ engine: RouterEngine, path: String, timeout: TimeInterval = 5,
                           warming: Bool = false) async -> Set<String>? {
        guard let arguments = CLILaunchPolicy.helpArguments(for: engine) else { return nil }
        let key = key(engine, path)
        let (flags, probe): (Set<String>?, Task<Set<String>?, Never>?) = lock.withLock {
            if let flags = known[key] { return (flags, nil) }
            if let since = failed[key], Date().timeIntervalSince(since) < retryCooldown { return (nil, nil) }
            if let probe = running[key] { return (nil, probe) }
            if warming, slow.contains(key) { return (nil, nil) }
            let probe = Task.detached(priority: .userInitiated) {
                await read(engine, path: path, arguments: arguments, timeout: timeout, key: key)
            }
            running[key] = probe
            return (nil, probe)
        }
        guard let probe else { return flags }
        return await probe.value
    }

    private static func read(_ engine: RouterEngine, path: String, arguments: [String], timeout: TimeInterval,
                             key: String) async -> Set<String>? {
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = CLILocator.searchDirectories.joined(separator: ":")
        let allowed = CLILaunchPolicy.environment(environment, engine: engine)
        let result = await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: BoundedSubprocess.run(path, arguments, environment: allowed,
                    ownProcessGroup: true, timeout: timeout, maxOutputBytes: 512 * 1024))
            }
        }
        let flags = result.status == 0 ? CLILaunchPolicy.flags(inHelp: result.output + "\n" + result.error) : []
        return lock.withLock {
            running[key] = nil
            guard flags.isEmpty else { known[key] = flags; slow.remove(key); return flags }
            // A timeout is the Mac being slow, not the CLI: ask again on the next turn.
            if result.status == 124 { slow.insert(key) } else { failed[key] = Date() }
            return nil
        }
    }
}

/// A cancel that may arrive before the child exists, since the help probe runs first.
final class CLILaunchGate: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false
    private var stop: (@Sendable () -> Void)?

    var isCancelled: Bool { lock.withLock { cancelled } }

    func cancel() {
        let stop = lock.withLock {
            cancelled = true
            defer { self.stop = nil }
            return self.stop
        }
        stop?()
    }

    /// Call once the child is running. A turn cancelled in between is stopped at once.
    func onCancel(_ stop: @escaping @Sendable () -> Void) {
        let late = lock.withLock {
            if !cancelled { self.stop = stop }
            return cancelled
        }
        if late { stop() }
    }
}
