import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

// Ending the whole tree and capping output follow Hover (MIT, Copyright (c) 2026 Prompt Advisers),
// src-rust/src/providers.rs `ProcessTree` at commit 10cbaa6. See NOTICES.md.

/// Stops a CLI together with what it started. An npm launcher runs the real tool as a child, so ending only the
/// launcher leaves that child working. Foundation starts each `Process` as the leader of its own process group.
public enum CLIProcessTree {
    public static let outputLimit = 4 * 1024 * 1024

    /// The polite `signal` to the group, then SIGKILL after `grace`.
    public static func stop(_ process: Process, signal: Int32 = SIGTERM, grace: TimeInterval = 1) {
        let pid = process.processIdentifier
        guard pid > 1 else { return }
        if kill(-pid, signal) != 0, process.isRunning { _ = kill(pid, signal) }
        DispatchQueue.global().asyncAfter(deadline: .now() + grace) {
            _ = kill(-pid, SIGKILL)
            if process.isRunning { _ = kill(pid, SIGKILL) }
        }
    }

    /// Ends anything a finished CLI left behind, which would otherwise hold its pipes open.
    public static func reap(_ process: Process) {
        let pid = process.processIdentifier
        if pid > 1 { _ = kill(-pid, SIGKILL) }
    }
}

/// Counts a CLI's stdout against `CLIProcessTree.outputLimit`.
public final class CLIOutputBudget: @unchecked Sendable {
    private let lock = NSLock()
    private var used = 0
    private var over = false
    public init() {}
    public var exceeded: Bool { lock.withLock { over } }
    /// How many of `count` more bytes may be kept.
    public func take(_ count: Int) -> Int {
        lock.withLock {
            let kept = max(0, min(count, CLIProcessTree.outputLimit - used))
            used += kept
            if kept < count { over = true }
            return kept
        }
    }
    /// A persistent session starts each turn afresh.
    public func reset() { lock.withLock { used = 0; over = false } }
}
