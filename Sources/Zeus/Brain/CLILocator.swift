import Foundation
import ZeusCore

/// Finds the AI and dev CLIs ZEUS can drive. An app launched from Finder gets a minimal PATH
/// (/usr/bin:/bin:/usr/sbin:/sbin), so the usual install locations are searched explicitly.
enum CLILocator {
    struct Tool: Sendable {
        let name: String
        let provider: ProviderID?
        /// Locations outside the normal bin folders, e.g. Codex bundled inside ChatGPT.app.
        let extraPaths: [String]
    }

    static let tools: [Tool] = CLIToolCatalog.tools.map { record in
        Tool(name: record.name, provider: record.provider, extraPaths: record.extraPaths)
    }

    static var searchDirectories: [String] {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        var dirs = CLIToolCatalog.searchDirectories(
            home: home,
            pathEnvironment: ProcessInfo.processInfo.environment["PATH"] ?? ""
        )
        var extras = [
            "\(home)/.volta/bin",
            "\(home)/.fnm/current/bin",
            "\(home)/.asdf/shims",
            "\(home)/.local/share/mise/shims",
        ]
        let nvmRoot = "\(home)/.nvm/versions/node"
        if let versions = try? FileManager.default.contentsOfDirectory(atPath: nvmRoot) {
            let sorted = versions.sorted { $0.localizedStandardCompare($1) == .orderedDescending }
            extras.append(contentsOf: sorted.prefix(3).map { "\(nvmRoot)/\($0)/bin" })
        }
        var seen = Set(dirs)
        for dir in extras where seen.insert(dir).inserted && FileManager.default.fileExists(atPath: dir) {
            dirs.append(dir)
        }
        return dirs
    }

    static func locate(_ tool: Tool) -> String? {
        let candidates = searchDirectories.map { "\($0)/\(tool.name)" } + tool.extraPaths
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// First line of `<tool> --version`, or nil if it fails or takes longer than 5 s.
    static func version(at path: String) async -> String? {
        await withCheckedContinuation { continuation in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: path)
            process.arguments = ["--version"]
            var environment = ProcessInfo.processInfo.environment
            environment["PATH"] = searchDirectories.joined(separator: ":")
            process.environment = CLILaunchPolicy.environment(environment, tool: (path as NSString).lastPathComponent)
            let output = Pipe()
            process.standardOutput = output
            process.standardError = Pipe()
            process.standardInput = FileHandle.nullDevice

            process.terminationHandler = { finished in
                let data = output.fileHandleForReading.readDataToEndOfFile()
                let firstLine = String(decoding: data, as: UTF8.self)
                    .split(whereSeparator: \.isNewline).first
                    .map { CLIVersionLineBox.trimmedLine(String($0)) }
                continuation.resume(returning: finished.terminationStatus == 0 ? firstLine : nil)
            }
            do {
                try process.run()
            } catch {
                continuation.resume(returning: nil)
                return
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + 5) {
                if process.isRunning { process.terminate() }
            }
        }
    }
}
