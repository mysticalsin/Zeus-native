import Foundation
import ZeusCore

/// Reads the sign-in keys of the owner's own user-level Claude settings file (never a project's) for a launch that
/// loads no settings. Env keys go into the child's environment. An `apiKeyHelper` command is handed over in a
/// private settings file, so neither a value nor the command is in argv. Nothing here is logged.
enum ClaudeSettingsSignIn {
    private static func read(_ base: [String: String]) -> ClaudeSignIn {
        let folder = base["CLAUDE_CONFIG_DIR"].map { URL(fileURLWithPath: $0, isDirectory: true) }
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude", isDirectory: true)
        return ClaudeSignIn(settings: try? Data(contentsOf: folder.appendingPathComponent("settings.json")))
    }

    /// `base`, with Claude's sign-in variables from the settings file. Other engines get `base` unchanged.
    static func environment(_ base: [String: String], engine: RouterEngine) -> [String: String] {
        engine == .claude ? read(base).merged(into: base) : base
    }

    /// `--settings <file>` when the owner uses an `apiKeyHelper`, else nothing. The file holds that one key.
    static func arguments(base: [String: String] = ProcessInfo.processInfo.environment,
                          directory: URL = ZeusPaths.supportDirectory) -> [String] {
        let file = directory.appendingPathComponent("claude-signin.json")
        guard let helper = read(base).apiKeyHelper,
              let data = try? JSONSerialization.data(withJSONObject: ["apiKeyHelper": helper], options: .sortedKeys) else {
            try? FileManager.default.removeItem(at: file)
            return []
        }
        // Unchanged content is left alone: the warm process reads this path too.
        if (try? Data(contentsOf: file)) != data {
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try? FileManager.default.removeItem(at: file)
            guard FileManager.default.createFile(atPath: file.path, contents: data,
                                                 attributes: [.posixPermissions: 0o600]) else { return [] }
        }
        return ["--settings", file.path]
    }
}
