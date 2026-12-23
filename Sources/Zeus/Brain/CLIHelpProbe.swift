import Foundation
import ZeusCore

/// Which flags an installed CLI defines, read from its `--help` (nothing is sent to a model) and kept until the
/// binary changes.
enum CLIHelpProbe {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var known: [String: Set<String>] = [:]
    nonisolated(unsafe) private static var failed: [String: Date] = [:]
    private static let retryCooldown: TimeInterval = 45

    static func advertised(_ engine: RouterEngine, path: String, timeout: TimeInterval = 5) -> Set<String>? {
        guard let arguments = CLILaunchPolicy.helpArguments(for: engine) else { return nil }
        let changed = (try? FileManager.default.attributesOfItem(atPath: path)[.modificationDate]) as? Date
        let key = "\(engine.rawValue)|\(path)|\(changed?.timeIntervalSince1970 ?? 0)"
        let state: (flags: Set<String>?, cooling: Bool) = lock.withLock {
            (known[key], failed[key].map { Date().timeIntervalSince($0) < retryCooldown } ?? false)
        }
        if let flags = state.flags { return flags }
        if state.cooling { return nil }
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = CLILocator.searchDirectories.joined(separator: ":")
        let result = BoundedSubprocess.run(path, arguments,
            environment: CLILaunchPolicy.environment(environment, engine: engine, level: .answerOnly),
            ownProcessGroup: true, timeout: 5, maxOutputBytes: 512 * 1024)
        let flags = result.status == 0 ? CLILaunchPolicy.flags(inHelp: result.output + "\n" + result.error) : []
        lock.withLock { if flags.isEmpty { failed[key] = Date() } else { known[key] = flags } }
        return flags.isEmpty ? nil : flags
    }
}
