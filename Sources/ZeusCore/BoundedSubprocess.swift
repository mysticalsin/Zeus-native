import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

/// Runs a local helper without a shell. The caller supplies a worker thread: this API is synchronous.
/// All three pipes share one monotonic deadline and an output budget. A stalled helper cannot retain
/// unbounded output or leave a caller waiting for stdin, SIGTERM, or an inherited output descriptor.
///
/// `ownProcessGroup` starts the helper as the leader of a new process group and, on a timeout or failure,
/// signals the whole group, so helpers the child started (an `osascript` that ran `do shell script`) die with it.
/// A descendant that leaves the group on purpose (`setsid`, or `set -m` in a shell) escapes the group kill; that
/// is accepted because such a script needs the shell capability, which the review card names.
///
/// On Darwin the child starts with every descriptor closed except stdin, stdout and stderr
/// (`POSIX_SPAWN_CLOEXEC_DEFAULT`), so a helper never inherits a descriptor the app left inheritable.
public enum BoundedSubprocess {
    private static let launchLock = NSLock()
    public struct Result: Sendable {
        public let status: Int32
        public let output: String
        public let error: String
    }

    public static func run(_ executable: String, _ arguments: [String], input: Data? = nil,
                           environment: [String: String]? = nil, ownProcessGroup: Bool = false,
                           timeout: TimeInterval = 600, maxOutputBytes: Int = 8 * 1024 * 1024) -> Result {
        guard timeout.isFinite, timeout > 0, maxOutputBytes > 0 else {
            return Result(status: 125, output: "", error: "Invalid helper limits.")
        }
        let deadline = ProcessInfo.processInfo.systemUptime + timeout
        launchLock.lock()
        var launching = true
        defer { if launching { launchLock.unlock() } }
        let out = Pipe(), err = Pipe(), incoming = Pipe()
        let handles = [out.fileHandleForReading, out.fileHandleForWriting,
                       err.fileHandleForReading, err.fileHandleForWriting,
                       incoming.fileHandleForReading, incoming.fileHandleForWriting]
        defer { for handle in handles { try? handle.close() } }
        // Serialize this runner's pipe creation through spawn; CLOEXEC prevents its existing
        // parent ends from surviving later execs. This is not a process-tree sandbox.
        for handle in handles {
            guard fcntl(handle.fileDescriptor, F_SETFD, FD_CLOEXEC) >= 0 else {
                return Result(status: 125, output: "", error: "Could not configure helper pipes.")
            }
        }
        let process: Child
        do {
            process = try Child.spawn(executable, arguments, environment: environment, ownProcessGroup: ownProcessGroup,
                                      stdin: incoming.fileHandleForReading.fileDescriptor,
                                      stdout: out.fileHandleForWriting.fileDescriptor,
                                      stderr: err.fileHandleForWriting.fileDescriptor)
        } catch {
            return Result(status: 126, output: "", error: "Could not start the helper.")
        }
        try? out.fileHandleForWriting.close()
        try? err.fileHandleForWriting.close()
        try? incoming.fileHandleForReading.close()
        launching = false
        launchLock.unlock()

        let inputFD = incoming.fileHandleForWriting.fileDescriptor
        var outputFD = out.fileHandleForReading.fileDescriptor
        var errorFD = err.fileHandleForReading.fileDescriptor
        var inputOpen = true
        var stdout = Data(), stderr = Data()
        var offset = 0
        let payload = input ?? Data()
        var failure: String?
        var failureStatus: Int32 = 125
        for descriptor in [inputFD, outputFD, errorFD] {
            if fcntl(descriptor, F_SETFL, fcntl(descriptor, F_GETFL) | O_NONBLOCK) < 0 {
                failure = "Could not configure nonblocking helper pipes."
            }
        }
        #if canImport(Darwin)
        if fcntl(inputFD, F_SETNOSIGPIPE, 1) < 0 { failure = "Could not configure helper input." }
        #else
        // Suppress only this worker's SIGPIPE; do not change the application's signal policy.
        var mask = sigset_t(), oldMask = sigset_t(), pending = sigset_t()
        sigemptyset(&mask); sigaddset(&mask, SIGPIPE)
        let maskInstalled = pthread_sigmask(SIG_BLOCK, &mask, &oldMask) == 0
        sigpending(&pending)
        let alreadyPending = sigismember(&pending, SIGPIPE) == 1
        if !maskInstalled { failure = "Could not configure helper input." }
        defer {
            if maskInstalled {
                if !alreadyPending {
                    sigpending(&pending)
                    if sigismember(&pending, SIGPIPE) == 1 {
                        var zero = timespec(tv_sec: 0, tv_nsec: 0)
                        _ = sigtimedwait(&mask, nil, &zero)
                    }
                }
                pthread_sigmask(SIG_SETMASK, &oldMask, nil)
            }
        }
        #endif

        func closeInput() {
            if inputOpen { inputOpen = false; try? incoming.fileHandleForWriting.close() }
        }
        // One bounded read per stream per turn preserves the deadline even for an endlessly noisy child.
        func readChunk(_ descriptor: inout Int32, remaining: Int) -> Data {
            guard descriptor >= 0 else { return Data() }
            var bytes = [UInt8](repeating: 0, count: 16_384)
            #if canImport(Darwin)
            let count = Darwin.read(descriptor, &bytes, bytes.count)
            #else
            let count = Glibc.read(descriptor, &bytes, bytes.count)
            #endif
            if count == 0 { descriptor = -1; return Data() }
            if count < 0 {
                if errno != EINTR && errno != EAGAIN { failure = "Could not read helper output." }
                return Data()
            }
            guard count <= remaining else {
                failure = "Helper output exceeded its byte limit."
                return Data()
            }
            return Data(bytes.prefix(count))
        }

        while failure == nil {
            if ProcessInfo.processInfo.systemUptime >= deadline {
                failure = "Helper timed out."
                failureStatus = 124
                break
            }
            if offset == payload.count { closeInput() }
            var descriptors = [pollfd(fd: outputFD, events: Int16(POLLIN), revents: 0),
                               pollfd(fd: errorFD, events: Int16(POLLIN), revents: 0),
                               pollfd(fd: inputOpen ? inputFD : -1, events: Int16(POLLOUT), revents: 0)]
            let remainingMS = Int(max(0.001, min(0.025, deadline - ProcessInfo.processInfo.systemUptime)) * 1000)
            let ready = poll(&descriptors, nfds_t(descriptors.count), Int32(remainingMS))
            if ready < 0 {
                if errno == EINTR { continue }
                failure = "Could not wait for helper pipes."
                break
            }
            if descriptors[0].revents != 0 {
                stdout.append(readChunk(&outputFD, remaining: maxOutputBytes - stdout.count - stderr.count))
            }
            if descriptors[1].revents != 0 {
                stderr.append(readChunk(&errorFD, remaining: maxOutputBytes - stdout.count - stderr.count))
            }
            if inputOpen, descriptors[2].revents != 0 {
                if descriptors[2].revents & Int16(POLLERR | POLLHUP | POLLNVAL) != 0 {
                    failure = "Helper closed its input before accepting the request."
                } else {
                    let count = payload.withUnsafeBytes { bytes -> Int in
                        guard let base = bytes.baseAddress else { return 0 }
                        #if canImport(Darwin)
                        return Darwin.write(inputFD, base.advanced(by: offset), min(16_384, bytes.count - offset))
                        #else
                        return Glibc.write(inputFD, base.advanced(by: offset), min(16_384, bytes.count - offset))
                        #endif
                    }
                    if count > 0 { offset += count }
                    else if count < 0, errno != EINTR && errno != EAGAIN { failure = "Could not write helper input." }
                }
            }
            if failure == nil, !process.isRunning, outputFD < 0, errorFD < 0 {
                return Result(status: process.terminationStatus ?? 0,
                              output: String(decoding: stdout, as: UTF8.self),
                              error: String(decoding: stderr, as: UTF8.self))
            }
        }
        closeInput()
        stop(process)
        // No waitUntilExit/read-to-EOF after a failure: a descendant may still own a pipe end.
        return Result(status: failureStatus, output: String(decoding: stdout, as: UTF8.self),
                      error: failure ?? "Helper failed.")
    }

    private static func stop(_ process: Child) {
        // With its own group the signals go to every member; the group leader may already be gone while a
        // descendant is not, so the group is always sent the kill.
        guard process.ownsGroup || process.isRunning else { return }
        process.signal(SIGTERM)
        let gracefulEnd = ProcessInfo.processInfo.systemUptime + 0.25
        while process.isRunning, ProcessInfo.processInfo.systemUptime < gracefulEnd {
            Thread.sleep(forTimeInterval: 0.005)
        }
        if process.ownsGroup || process.isRunning { process.signal(SIGKILL) }
        let reapEnd = ProcessInfo.processInfo.systemUptime + 1
        while process.isRunning, ProcessInfo.processInfo.systemUptime < reapEnd {
            Thread.sleep(forTimeInterval: 0.005)
        }
    }

    /// A spawned child, polled with `waitpid`. Spawned with `posix_spawn` because Foundation's `Process`
    /// cannot start a child in its own process group.
    private final class Child {
        let pid: pid_t
        let ownsGroup: Bool
        private var status: Int32?

        private init(pid: pid_t, ownsGroup: Bool) {
            self.pid = pid
            self.ownsGroup = ownsGroup
        }

        struct SpawnError: Error {}

        static func spawn(_ executable: String, _ arguments: [String], environment: [String: String]?, ownProcessGroup: Bool,
                          stdin: Int32, stdout: Int32, stderr: Int32) throws -> Child {
            #if canImport(Darwin)
            var actions: posix_spawn_file_actions_t?
            var attributes: posix_spawnattr_t?
            #else
            var actions = posix_spawn_file_actions_t()
            var attributes = posix_spawnattr_t()
            #endif
            posix_spawn_file_actions_init(&actions)
            defer { posix_spawn_file_actions_destroy(&actions) }
            posix_spawn_file_actions_adddup2(&actions, stdin, 0)
            posix_spawn_file_actions_adddup2(&actions, stdout, 1)
            posix_spawn_file_actions_adddup2(&actions, stderr, 2)
            posix_spawnattr_init(&attributes)
            defer { posix_spawnattr_destroy(&attributes) }
            var flags: Int32 = 0
            if ownProcessGroup {
                flags |= Int32(POSIX_SPAWN_SETPGROUP)
                posix_spawnattr_setpgroup(&attributes, 0)
            }
            #if canImport(Darwin)
            flags |= Int32(POSIX_SPAWN_CLOEXEC_DEFAULT)
            #endif
            posix_spawnattr_setflags(&attributes, Int16(flags))
            let argv: [UnsafeMutablePointer<CChar>?] = ([executable] + arguments).map { strdup($0) } + [nil]
            defer { for pointer in argv { free(pointer) } }
            let variables = environment.map { $0.map { "\($0.key)=\($0.value)" } } ?? ProcessInfo.processInfo.environment.map { "\($0.key)=\($0.value)" }
            let envp: [UnsafeMutablePointer<CChar>?] = variables.map { strdup($0) } + [nil]
            defer { for pointer in envp { free(pointer) } }
            var pid: pid_t = 0
            guard posix_spawn(&pid, executable, &actions, &attributes, argv, envp) == 0 else { throw SpawnError() }
            return Child(pid: pid, ownsGroup: ownProcessGroup)
        }

        private func reap() {
            guard status == nil else { return }
            var raw: Int32 = 0
            let result = waitpid(pid, &raw, WNOHANG)
            if result == pid {
                status = (raw & 0x7f) == 0 ? (raw >> 8) & 0xff : raw & 0x7f
            } else if result < 0, errno != EINTR {
                status = -1
            }
        }

        var isRunning: Bool { reap(); return status == nil }
        var terminationStatus: Int32? { reap(); return status }

        func signal(_ signal: Int32) {
            if ownsGroup { _ = killpg(pid, signal) }
            if isRunning || !ownsGroup { _ = kill(pid, signal) }
        }
    }
}
