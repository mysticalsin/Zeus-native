import Foundation

/// Pure parsers and safe path rules for on-demand Maintenance tools:
/// active listening ports, Homebrew outdated packages, Trash-only app leftovers, and Sparkle appcasts.
public enum MaintenanceModels {
    public struct ListeningPort: Equatable, Sendable, Identifiable {
        public var id: String { "\(pid):\(port)" }
        public var pid: Int32
        public var processName: String
        public var port: Int
        public var address: String

        public init(pid: Int32, processName: String, port: Int, address: String) {
            self.pid = pid
            self.processName = processName
            self.port = port
            self.address = address
        }

        /// System PIDs, launchd, and Zeus itself must never be terminated from Zeus.
        public var canSafelyStop: Bool {
            canSafelyStop(ownPID: ProcessInfo.processInfo.processIdentifier)
        }

        public func canSafelyStop(ownPID: Int32) -> Bool {
            pid > 1
                && pid != ownPID
                && processName.lowercased() != "launchd"
                && processName.lowercased() != "kernel_task"
        }
    }

    public struct BrewOutdatedItem: Equatable, Sendable, Identifiable {
        public var id: String { "\(kind.rawValue):\(name)" }
        public enum Kind: String, Equatable, Sendable { case formula, cask }
        public var kind: Kind
        public var name: String
        public var installedVersion: String
        public var currentVersion: String

        public init(kind: Kind, name: String, installedVersion: String, currentVersion: String) {
            self.kind = kind
            self.name = name
            self.installedVersion = installedVersion
            self.currentVersion = currentVersion
        }
    }

    public struct AppUpdateNotice: Equatable, Sendable, Identifiable {
        public var id: String { bundleID }
        public var bundleID: String
        public var appName: String
        public var installedVersion: String
        public var latestVersion: String
        public var downloadURL: String

        public init(bundleID: String, appName: String, installedVersion: String, latestVersion: String, downloadURL: String) {
            self.bundleID = bundleID
            self.appName = appName
            self.installedVersion = installedVersion
            self.latestVersion = latestVersion
            self.downloadURL = downloadURL
        }
    }

    /// Parses machine-readable `lsof -iTCP -sTCP:LISTEN -n -P -F pcn` output.
    public static func parseLsofPorts(_ output: String) -> [ListeningPort] {
        var result: [ListeningPort] = []
        var seen = Set<String>()
        var currentPID: Int32?
        var currentName = ""

        for rawLine in output.split(whereSeparator: \.isNewline) {
            let line = String(rawLine)
            guard let prefix = line.first else { continue }
            let value = String(line.dropFirst())
            switch prefix {
            case "p":
                currentPID = Int32(value)
                currentName = ""
            case "c":
                currentName = value
            case "n":
                guard let pid = currentPID, let colon = value.lastIndex(of: ":") else { continue }
                let portText = String(value[value.index(after: colon)...])
                guard let port = Int(portText), (1...65535).contains(port) else { continue }
                let address = String(value[..<colon])
                let key = "\(pid):\(port)"
                if seen.insert(key).inserted {
                    result.append(ListeningPort(
                        pid: pid,
                        processName: currentName.isEmpty ? "Process \(pid)" : currentName,
                        port: port,
                        address: address
                    ))
                }
            default:
                continue
            }
        }
        return result.sorted { lhs, rhs in
            if lhs.port != rhs.port { return lhs.port < rhs.port }
            return lhs.pid < rhs.pid
        }
    }

    /// Parses `brew outdated --json=v2` JSON output into formulae and casks.
    public static func parseBrewOutdated(_ data: Data) -> [BrewOutdatedItem] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [] }
        var items: [BrewOutdatedItem] = []

        if let formulae = root["formulae"] as? [[String: Any]] {
            for entry in formulae {
                guard let name = entry["name"] as? String, !name.isEmpty,
                      let current = entry["current_version"] as? String else { continue }
                let installed = (entry["installed_versions"] as? [String])?.first ?? ""
                items.append(BrewOutdatedItem(kind: .formula, name: name, installedVersion: installed, currentVersion: current))
            }
        }
        if let casks = root["casks"] as? [[String: Any]] {
            for entry in casks {
                guard let name = entry["name"] as? String, !name.isEmpty,
                      let current = entry["current_version"] as? String else { continue }
                let installed: String
                if let list = entry["installed_versions"] as? [String] {
                    installed = list.first ?? ""
                } else if let text = entry["installed_versions"] as? String {
                    installed = text
                } else {
                    installed = ""
                }
                items.append(BrewOutdatedItem(kind: .cask, name: name, installedVersion: installed, currentVersion: current))
            }
        }
        return items.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// Generates strictly confined per-user leftover paths for an app (never system paths, never traversal).
    /// Callers must move found paths to the Trash via `FileManager.trashItem`, never `rm -rf`.
    public static func confinedLeftoverPaths(homeDirectory: String, bundleID: String, appName: String) -> [String] {
        let cleanID = bundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanName = appName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !homeDirectory.isEmpty, !cleanID.isEmpty,
              !cleanID.contains("/"), !cleanID.contains(".."),
              !cleanName.contains("/"), !cleanName.contains("..") else { return [] }

        let library = (homeDirectory as NSString).appendingPathComponent("Library")
        var candidates: [String] = [
            "\(library)/Application Support/\(cleanID)",
            "\(library)/Caches/\(cleanID)",
            "\(library)/Preferences/\(cleanID).plist",
            "\(library)/Saved Application State/\(cleanID).savedState",
            "\(library)/Containers/\(cleanID)",
            "\(library)/Logs/\(cleanID)",
        ]
        if !cleanName.isEmpty && cleanName != cleanID {
            candidates.append("\(library)/Application Support/\(cleanName)")
            candidates.append("\(library)/Caches/\(cleanName)")
            candidates.append("\(library)/Logs/\(cleanName)")
        }
        return candidates
    }

    /// Compares dot-separated version strings (e.g. "2.10.0" > "2.9.4").
    public static func isNewerVersion(_ candidate: String, than installed: String) -> Bool {
        let lhs = candidate.split(separator: ".").map { Int($0.prefix(while: \.isNumber)) ?? 0 }
        let rhs = installed.split(separator: ".").map { Int($0.prefix(while: \.isNumber)) ?? 0 }
        let count = max(lhs.count, rhs.count)
        for index in 0..<count {
            let a = index < lhs.count ? lhs[index] : 0
            let b = index < rhs.count ? rhs[index] : 0
            if a != b { return a > b }
        }
        return false
    }

    /// Extracts the newest HTTPS enclosure version and URL from a Sparkle RSS appcast XML payload.
    /// Supports both Sparkle 1 `<enclosure sparkle:shortVersionString=...>` attributes and Sparkle 2
    /// `<item>` child elements (`<sparkle:shortVersionString>` / `<sparkle:version>`).
    public static func parseSparkleAppcast(xml: String) -> (version: String, url: String)? {
        guard let enclosureRegex = try? NSRegularExpression(pattern: "<enclosure\\b[^>]*>", options: [.caseInsensitive]) else {
            return nil
        }
        let itemBlocks: [String]
        if let itemRegex = try? NSRegularExpression(pattern: "<item\\b[^>]*>[\\s\\S]*?</item>", options: [.caseInsensitive]) {
            let matches = itemRegex.matches(in: xml, range: NSRange(xml.startIndex..., in: xml))
            itemBlocks = matches.isEmpty ? [xml] : matches.compactMap { Range($0.range, in: xml).map { String(xml[$0]) } }
        } else {
            itemBlocks = [xml]
        }
        var best: (version: String, url: String)?
        for block in itemBlocks {
            let itemVersion = xmlElement("sparkle:shortVersionString", in: block)
                ?? xmlElement("sparkle:version", in: block)
            let range = NSRange(block.startIndex..., in: block)
            for match in enclosureRegex.matches(in: block, range: range) {
                guard let tagRange = Range(match.range, in: block) else { continue }
                let tag = String(block[tagRange])
                guard let url = xmlAttribute("url", in: tag),
                      let parsed = URL(string: url),
                      parsed.scheme?.lowercased() == "https" else { continue }
                let version = xmlAttribute("sparkle:shortVersionString", in: tag)
                    ?? xmlAttribute("sparkle:version", in: tag)
                    ?? itemVersion
                guard let version, !version.isEmpty else { continue }
                if let current = best {
                    if isNewerVersion(version, than: current.version) {
                        best = (version, url)
                    }
                } else {
                    best = (version, url)
                }
            }
        }
        return best
    }

    private static func xmlAttribute(_ name: String, in tag: String) -> String? {
        let escaped = NSRegularExpression.escapedPattern(for: name)
        guard let regex = try? NSRegularExpression(pattern: "\(escaped)\\s*=\\s*\"([^\"]+)\""),
              let match = regex.firstMatch(in: tag, range: NSRange(tag.startIndex..., in: tag)),
              let valueRange = Range(match.range(at: 1), in: tag) else { return nil }
        return String(tag[valueRange])
    }

    private static func xmlElement(_ name: String, in block: String) -> String? {
        let escaped = NSRegularExpression.escapedPattern(for: name)
        guard let regex = try? NSRegularExpression(pattern: "<\(escaped)\\b[^>]*>\\s*([^<\\s][^<]*?)\\s*</\(escaped)>", options: [.caseInsensitive]),
              let match = regex.firstMatch(in: block, range: NSRange(block.startIndex..., in: block)),
              let valueRange = Range(match.range(at: 1), in: block) else { return nil }
        return String(block[valueRange]).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
