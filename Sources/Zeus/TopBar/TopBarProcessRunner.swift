import ApplicationServices
import Darwin
import Foundation
import ZeusCore

/// Shared bounded subprocess runner for TopBar utilities.
///
/// Guarantees:
/// - Non-blocking `readabilityHandler` pipe drain capped at `maxBytes` (default 8 MB) so large child output
///   can never deadlock a 64 KB pipe buffer or exhaust memory.
/// - Explicit `FileHandle.close()` on both completion and cancellation/error paths.
/// - Optional wall-clock timeout with `SIGTERM` -> `SIGKILL` escalation and one-shot continuation resumption.
/// - Zero synchronous `waitUntilExit()` calls.
enum TopBarProcessRunner {
    struct Output: Sendable {
        let status: Int32
        let data: Data
    }

    private final class BoundedPipeCollector: @unchecked Sendable {
        private let lock = NSLock()
        private let handle: FileHandle
        private let maxBytes: Int
        private var buffer = Data()
        private var finished = false

        init(handle: FileHandle, maxBytes: Int) {
            self.handle = handle
            self.maxBytes = max(0, maxBytes)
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
                let remaining = maxBytes - buffer.count
                if remaining > 0 {
                    buffer.append(chunk.count > remaining ? chunk.prefix(remaining) : chunk)
                }
            }
        }

        func finish() -> Data {
            lock.withLock {
                if finished { return buffer }
                finished = true
                handle.readabilityHandler = nil
                let remaining = maxBytes - buffer.count
                if remaining > 0 {
                    let tail = handle.readData(ofLength: remaining)
                    if !tail.isEmpty { buffer.append(tail) }
                }
                try? handle.close()
                return buffer
            }
        }

        func cancel() {
            lock.withLock {
                if finished { return }
                finished = true
                handle.readabilityHandler = nil
                try? handle.close()
            }
        }
    }

    private final class RunGate: @unchecked Sendable {
        private let lock = NSLock()
        private var process: Process?
        private let collector: BoundedPipeCollector?
        private var exited = false
        private var resumed = false
        private var timeoutItem: DispatchWorkItem?
        private var killItem: DispatchWorkItem?
        private var continuation: CheckedContinuation<Output?, Never>?

        init(
            process: Process,
            collector: BoundedPipeCollector?,
            continuation: CheckedContinuation<Output?, Never>
        ) {
            self.process = process
            self.collector = collector
            self.continuation = continuation
        }

        func setTimers(timeout: DispatchWorkItem, kill: DispatchWorkItem) {
            lock.withLock {
                if resumed || exited {
                    timeout.cancel()
                    kill.cancel()
                } else {
                    timeoutItem = timeout
                    killItem = kill
                }
            }
        }

        func start() {
            guard let proc: Process = lock.withLock({ self.process }) else {
                collector?.cancel()
                resumeOnce(nil)
                return
            }
            proc.terminationHandler = { finished in
                self.handleExit(status: finished.terminationStatus)
            }
            do {
                try proc.run()
            } catch {
                proc.terminationHandler = nil
                collector?.cancel()
                resumeOnce(nil)
            }
        }

        private func handleExit(status: Int32) {
            let shouldFinish: Bool = lock.withLock {
                exited = true
                return !resumed
            }
            guard shouldFinish else { return }
            let data = collector?.finish() ?? Data()
            resumeOnce(Output(status: status, data: data))
        }

        func handleTimeout(on queue: DispatchQueue) {
            let action: (proc: Process?, kill: DispatchWorkItem?) = lock.withLock {
                guard !resumed, !exited else { return (nil, nil) }
                return (process, killItem)
            }
            guard let kill = action.kill else { return }
            if let proc = action.proc, proc.isRunning {
                proc.terminate()
            }
            // Even if !isRunning, wait briefly for terminationHandler to deliver valid output before cancelling.
            queue.asyncAfter(deadline: .now() + 0.5, execute: kill)
        }

        func handleKill() {
            let pidToKill: pid_t? = lock.withLock {
                guard !resumed, !exited else { return nil }
                guard let proc = process, proc.isRunning else { return 0 }
                let pid = proc.processIdentifier
                return pid > 0 ? pid : 0
            }
            guard let pid = pidToKill else { return }
            if pid > 0 {
                _ = Darwin.kill(pid, SIGKILL)
            }
            collector?.cancel()
            resumeOnce(nil)
        }

        func resumeOnce(_ value: Output?) {
            let cont: CheckedContinuation<Output?, Never>? = lock.withLock {
                guard !resumed else { return nil }
                resumed = true
                timeoutItem?.cancel()
                killItem?.cancel()
                timeoutItem = nil
                killItem = nil
                process?.terminationHandler = nil
                process = nil
                let c = continuation
                continuation = nil
                return c
            }
            cont?.resume(returning: value)
        }
    }

    static func run(
        executable: String,
        arguments: [String],
        captureStdout: Bool = true,
        maxBytes: Int = 8 * 1024 * 1024,
        timeoutSeconds: TimeInterval? = 60
    ) async -> Output? {
        guard FileManager.default.isExecutableFile(atPath: executable) else { return nil }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let collector: BoundedPipeCollector?
        if captureStdout {
            let pipe = Pipe()
            process.standardOutput = pipe
            let created = BoundedPipeCollector(handle: pipe.fileHandleForReading, maxBytes: maxBytes)
            created.start()
            collector = created
        } else {
            process.standardOutput = FileHandle.nullDevice
            collector = nil
        }

        return await withCheckedContinuation { continuation in
            let gate = RunGate(process: process, collector: collector, continuation: continuation)
            if let timeoutSeconds, timeoutSeconds > 0 {
                let queue = DispatchQueue.global(qos: .utility)
                let killItem = DispatchWorkItem {
                    gate.handleKill()
                }
                let timeoutItem = DispatchWorkItem {
                    gate.handleTimeout(on: queue)
                }
                gate.setTimers(timeout: timeoutItem, kill: killItem)
                queue.asyncAfter(deadline: .now() + timeoutSeconds, execute: timeoutItem)
            }
            gate.start()
        }
    }

    @discardableResult
    static func runStatus(
        executable: String,
        arguments: [String],
        timeoutSeconds: TimeInterval? = 30
    ) async -> Bool {
        guard let output = await run(
            executable: executable,
            arguments: arguments,
            captureStdout: false,
            timeoutSeconds: timeoutSeconds
        ) else { return false }
        return output.status == 0
    }
}

/// Shared CGEvent modifier flag conversions used by Mouse and Keyboard event taps.
enum TopBarCGEventHelpers {
    static func cgFlagsMask(_ flags: CGEventFlags) -> UInt32 {
        var mask: UInt32 = 0
        if flags.contains(.maskShift) { mask |= UtilityShortcutRegistry.modShift }
        if flags.contains(.maskControl) { mask |= UtilityShortcutRegistry.modControl }
        if flags.contains(.maskAlternate) { mask |= UtilityShortcutRegistry.modOption }
        if flags.contains(.maskCommand) { mask |= UtilityShortcutRegistry.modCommand }
        return mask
    }

    static func cgFlags(fromMask mask: UInt32) -> CGEventFlags {
        var flags: CGEventFlags = []
        if (mask & UtilityShortcutRegistry.modShift) != 0 { flags.insert(.maskShift) }
        if (mask & UtilityShortcutRegistry.modControl) != 0 { flags.insert(.maskControl) }
        if (mask & UtilityShortcutRegistry.modOption) != 0 { flags.insert(.maskAlternate) }
        if (mask & UtilityShortcutRegistry.modCommand) != 0 { flags.insert(.maskCommand) }
        return flags
    }
}
