import Foundation
import ZeusCore

/// One line per stage of a voice turn in ~/Library/Logs/Zeus/voice.log: wake heard, transcript,
/// route, action, spoken text, errors. Lets QA (and Tony) see where "Hey Zeus" stopped answering
/// without a debugger. Never holds audio. By default it holds metadata only: what you said and
/// what ZEUS answered are logged as a length, not as text (`logContent` below).
enum VoiceLog {
    private static let queue = DispatchQueue(label: "app.zeus.voicelog")
    static var url: URL {
        logDirectory().appendingPathComponent("voice.log")
    }

    /// Whether this process is a test run (XCTest or Swift Testing both load the app into a test bundle host).
    static let isRunningTests: Bool = {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
            || ProcessInfo.processInfo.environment["XCTestBundlePath"] != nil
            || NSClassFromString("XCTestCase") != nil
            || ["xctest", "swiftpm-testing-helper"].contains { ProcessInfo.processInfo.processName.contains($0) }
    }()

    /// `ZEUS_LOG_DIR` wins. Otherwise the owner's `~/Library/Logs/Zeus`, except under tests, which write to a
    /// temporary folder so a test run never adds lines to the real log.
    static func logDirectory(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        runningTests: Bool = isRunningTests,
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        temporary: URL = FileManager.default.temporaryDirectory
    ) -> URL {
        if let override = environment["ZEUS_LOG_DIR"], !override.isEmpty {
            return URL(fileURLWithPath: override, isDirectory: true)
        }
        if runningTests {
            return temporary.appendingPathComponent("zeus-test-logs-\(ProcessInfo.processInfo.processIdentifier)", isDirectory: true)
        }
        return home.appendingPathComponent("Library/Logs/Zeus", isDirectory: true)
    }
    /// Also echoed to stdout by the offline self-test.
    nonisolated(unsafe) static var echo = false

    /// Debug only: `defaults write app.zeus.mac voice.logContent -bool YES` (or ZEUS_VOICE_LOG_CONTENT=1)
    /// puts transcripts and spoken answers in the log. Off unless set explicitly.
    static var contentLoggingEnabled: Bool {
        if ProcessInfo.processInfo.environment["ZEUS_VOICE_LOG_CONTENT"] == "1" { return true }
        return UserDefaults.standard.bool(forKey: "voice.logContent")
    }

    /// What a log line may say about a piece of conversation text.
    static func described(_ text: String, content: Bool = contentLoggingEnabled) -> String {
        VoiceLogRecord.contentDescription(text, includeContent: content)
    }

    static func format(_ date: Date, _ stage: String, _ detail: String) -> String {
        VoiceLogRecord(stage: stage, detail: detail).line(at: date)
    }

    /// Logs conversation text (a transcript, a spoken answer): metadata unless content logging is on.
    static func logContent(_ stage: String, _ text: String, prefix: String = "") {
        log(stage, prefix + described(text))
    }

    /// `mirror: false` skips the `[ZEUS] voice:` system-log line for callers that write their own (`voice-latency`).
    static func log(_ stage: String, _ detail: String = "", mirror: Bool = true) {
        let record = VoiceLogRecord(stage: stage, detail: detail)
        let line = record.line(at: Date())
        FlightRecorder.shared.record(record.stage == "error" ? "error" : "voice", record.stage, record.detail)
        if mirror { NSLog("[ZEUS] voice: %@ %@", record.stage, record.detail) }
        if echo { print(line) }
        queue.async { append(line) }
    }

    /// Same voice.log line as `log`, written before this call returns.
    /// The speech flush uses this so a packaged turn's `stt-latency` and `stt-failure`
    /// lines are in the file when the turn ends, including when the process then quits.
    static func flush(_ stage: String, _ detail: String = "") {
        let record = VoiceLogRecord(stage: stage, detail: detail)
        let line = record.line(at: Date())
        FlightRecorder.shared.record(record.stage == "error" ? "error" : "voice", record.stage, record.detail)
        NSLog("[ZEUS] voice: %@ %@", record.stage, record.detail)
        if echo { print(line) }
        queue.sync { append(line) }
    }

    private nonisolated(unsafe) static var openPath: String?
    private nonisolated(unsafe) static var openHandle: FileHandle?
    private nonisolated(unsafe) static var openDev: dev_t?
    private nonisolated(unsafe) static var openInode: ino_t?
    private nonisolated(unsafe) static var approxSize: off_t = 0

    private static func closeCachedHandle() {
        try? openHandle?.close()
        openHandle = nil
        openPath = nil
        openDev = nil
        openInode = nil
        approxSize = 0
    }

    private static func append(_ line: String) {
        guard let data = (line + "\n").data(using: .utf8) else { return }
        let target = url
        let path = target.path

        // Fast path: reuse persistent O_APPEND handle only when dev, inode, exact 0600 mode, and size match.
        if openPath == path, let handle = openHandle, let cachedDev = openDev, let cachedInode = openInode {
            var info = stat()
            if stat(path, &info) == 0,
               info.st_dev == cachedDev,
               info.st_ino == cachedInode,
               (info.st_mode & 0o777) == 0o600,
               info.st_size == approxSize,
               Int(info.st_size) + data.count <= 1_000_000 {
                if (try? handle.write(contentsOf: data)) != nil {
                    approxSize += off_t(data.count)
                    return
                }
            }
            closeCachedHandle()
        }

        closeCachedHandle()
        let fm = FileManager.default
        let directory = target.deletingLastPathComponent()
        try? fm.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
        let old = target.deletingPathExtension().appendingPathExtension("old.log")
        if let size = (try? fm.attributesOfItem(atPath: path))?[.size] as? Int, size > 1_000_000 {
            try? fm.removeItem(at: old)
            try? fm.moveItem(at: target, to: old)
        }
        if !fm.fileExists(atPath: path) {
            _ = fm.createFile(atPath: path, contents: nil, attributes: [.posixPermissions: 0o600])
        }
        // Repairs a file an older build created with the default umask (also the rotated copy).
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: path)
        if fm.fileExists(atPath: old.path) { try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: old.path) }
        let fd = open(path, O_WRONLY | O_APPEND | O_CLOEXEC)
        if fd >= 0 {
            let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
            try? handle.write(contentsOf: data)
            var info = stat()
            if fstat(fd, &info) == 0 {
                openPath = path
                openHandle = handle
                openDev = info.st_dev
                openInode = info.st_ino
                approxSize = info.st_size
            } else {
                try? handle.close()
            }
        }
    }
}
