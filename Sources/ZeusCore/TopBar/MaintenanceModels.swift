import Foundation

/// Pure parsers, filters, and safe confinement rules for the on-demand App Management Suite (#57-#62):
/// - Unified App Updates (Mac App Store, Homebrew, Sparkle appcasts, GitHub Releases)
/// - Cleaner (caches, logs, orphaned containers + opt-in reminder cadence)
/// - Messaging Downloads (retention & app filters)
/// - App Uninstaller (all 11 user ~/Library buckets, Trash-only)
/// - Full Homebrew Manager (validation, search, installed & outdated parsers)
/// - Port Manager (TCP + UDP listeners, batched `ps` command attachment, search)
public enum MaintenanceModels {
    public static let cleanerReminderEnabledSettingID = "utils.cleaner.reminder"
    public static let cleanerReminderIntervalSettingID = "utils.cleaner.reminderInterval"

    // MARK: Ports (#62)

    public enum PortProtocol: String, Equatable, Sendable, CaseIterable, Identifiable {
        case tcp = "TCP"
        case udp = "UDP"
        public var id: String { rawValue }
    }

    public struct ListeningPort: Equatable, Sendable, Identifiable {
        public var id: String { "\(pid):\(protocolKind.rawValue):\(port)" }
        public var pid: Int32
        public var processName: String
        public var port: Int
        public var address: String
        public var protocolKind: PortProtocol
        public var commandLine: String

        public init(
            pid: Int32,
            processName: String,
            port: Int,
            address: String,
            protocolKind: PortProtocol = .tcp,
            commandLine: String = ""
        ) {
            self.pid = pid
            self.processName = processName
            self.port = port
            self.address = address
            self.protocolKind = protocolKind
            self.commandLine = commandLine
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

    /// Parses machine-readable `lsof -nP -iTCP -sTCP:LISTEN -iUDP -F pcnPt` (and legacy `-F pcn`) output.
    public static func parseLsofPorts(_ output: String) -> [ListeningPort] {
        var result: [ListeningPort] = []
        var seen = Set<String>()
        var currentPID: Int32?
        var currentName = ""
        var currentProto: PortProtocol = .tcp

        for rawLine in output.split(whereSeparator: \.isNewline) {
            let line = String(rawLine)
            guard let prefix = line.first else { continue }
            let value = String(line.dropFirst())
            switch prefix {
            case "p":
                currentPID = Int32(value)
                currentName = ""
                currentProto = .tcp
            case "c":
                currentName = value
            case "f":
                currentProto = .tcp
            case "P":
                let upper = value.uppercased()
                if upper == "UDP" {
                    currentProto = .udp
                } else if upper == "TCP" {
                    currentProto = .tcp
                }
            case "n":
                // Skip connected peer sockets (`local->remote`); keep bound local listeners only.
                if value.contains("->") { continue }
                guard let pid = currentPID, let colon = value.lastIndex(of: ":") else { continue }
                let portText = String(value[value.index(after: colon)...])
                guard let port = Int(portText), (1...65535).contains(port) else { continue }
                let address = String(value[..<colon])
                let key = "\(pid):\(currentProto.rawValue):\(port)"
                if seen.insert(key).inserted {
                    result.append(ListeningPort(
                        pid: pid,
                        processName: currentName.isEmpty ? "Process \(pid)" : currentName,
                        port: port,
                        address: address,
                        protocolKind: currentProto
                    ))
                }
            default:
                continue
            }
        }
        return result.sorted { lhs, rhs in
            if lhs.port != rhs.port { return lhs.port < rhs.port }
            if lhs.protocolKind != rhs.protocolKind { return lhs.protocolKind.rawValue < rhs.protocolKind.rawValue }
            return lhs.pid < rhs.pid
        }
    }

    /// Parses batched `/bin/ps -p <pids> -o pid=,args=` output into `pid -> commandLine`.
    public static func parsePsCommandLines(_ output: String) -> [Int32: String] {
        var map: [Int32: String] = [:]
        for rawLine in output.split(whereSeparator: \.isNewline) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }
            let parts = trimmed.split(maxSplits: 1, whereSeparator: \.isWhitespace)
            guard parts.count == 2, let pid = Int32(parts[0]) else { continue }
            let cmd = String(parts[1]).trimmingCharacters(in: .whitespaces)
            if !cmd.isEmpty {
                map[pid] = cmd
            }
        }
        return map
    }

    public static func attachCommandLines(to ports: [ListeningPort], psOutput: String) -> [ListeningPort] {
        let lookup = parsePsCommandLines(psOutput)
        guard !lookup.isEmpty else { return ports }
        return ports.map { item in
            var copy = item
            if let cmd = lookup[item.pid] {
                copy.commandLine = cmd
            }
            return copy
        }
    }

    public static func filterPorts(
        _ ports: [ListeningPort],
        query: String,
        protocolFilter: PortProtocol? = nil
    ) -> [ListeningPort] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return ports.filter { item in
            if let protocolFilter, item.protocolKind != protocolFilter {
                return false
            }
            guard !trimmed.isEmpty else { return true }
            return String(item.port).contains(trimmed)
                || String(item.pid).contains(trimmed)
                || item.processName.lowercased().contains(trimmed)
                || item.address.lowercased().contains(trimmed)
                || item.commandLine.lowercased().contains(trimmed)
        }
    }

    // MARK: Homebrew (#61)

    public struct BrewOutdatedItem: Equatable, Sendable, Identifiable {
        public var id: String { "\(kind.rawValue):\(name)" }
        public enum Kind: String, Equatable, Sendable, CaseIterable { case formula, cask }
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

    public struct BrewInstalledItem: Equatable, Sendable, Identifiable {
        public var id: String { "\(kind.rawValue):\(name)" }
        public var kind: BrewOutdatedItem.Kind
        public var name: String
        public var version: String

        public init(kind: BrewOutdatedItem.Kind, name: String, version: String) {
            self.kind = kind
            self.name = name
            self.version = version
        }
    }

    public struct BrewSearchItem: Equatable, Sendable, Identifiable {
        public var id: String { "\(kind.rawValue):\(name)" }
        public var kind: BrewOutdatedItem.Kind
        public var name: String

        public init(kind: BrewOutdatedItem.Kind, name: String) {
            self.kind = kind
            self.name = name
        }
    }

    /// Strict package token validation preventing flag injection (leading `-`) and local `.rb` Ruby file execution.
    /// Accepts either `<pkg>` (0 slashes) or `<owner>/<tap>/<pkg>` (strictly 2 slashes).
    public static func validateBrewPackageName(_ raw: String) -> Bool {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty,
              name.count <= 128,
              !name.hasPrefix("-"),
              !name.hasPrefix("."),
              !name.hasPrefix("/"),
              !name.hasSuffix("/"),
              !name.contains(".."),
              !name.lowercased().hasSuffix(".rb") else {
            return false
        }
        let segments = name.split(separator: "/", omittingEmptySubsequences: false)
        guard segments.count == 1 || segments.count == 3 else {
            return false
        }
        return segments.allSatisfy { seg in
            guard !seg.isEmpty, !seg.hasPrefix("-"), !seg.hasPrefix(".") else { return false }
            return seg.unicodeScalars.allSatisfy { scalar in
                let v = scalar.value
                return (v >= 0x30 && v <= 0x39) // 0-9
                    || (v >= 0x41 && v <= 0x5A) // A-Z
                    || (v >= 0x61 && v <= 0x7A) // a-z
                    || v == 0x2D // -
                    || v == 0x5F // _
                    || v == 0x2E // .
                    || v == 0x40 // @
                    || v == 0x2B // +
            }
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

    /// Parses `brew list --formula --versions` or `brew list --cask --versions` line output.
    public static func parseBrewInstalledLines(_ output: String, kind: BrewOutdatedItem.Kind) -> [BrewInstalledItem] {
        var out: [BrewInstalledItem] = []
        for rawLine in output.split(whereSeparator: \.isNewline) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }
            let parts = trimmed.split(maxSplits: 1, whereSeparator: \.isWhitespace)
            let name = String(parts[0])
            guard validateBrewPackageName(name) else { continue }
            let version = parts.count > 1 ? String(parts[1]).trimmingCharacters(in: .whitespaces) : ""
            out.append(BrewInstalledItem(kind: kind, name: name, version: version))
        }
        return out.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// Parses `brew search --formula <q>` or `brew search --cask <q>` line output.
    public static func parseBrewSearchOutput(_ output: String, kind: BrewOutdatedItem.Kind, limit: Int = 60) -> [BrewSearchItem] {
        var out: [BrewSearchItem] = []
        var seen = Set<String>()
        for rawLine in output.split(whereSeparator: \.isNewline) {
            let token = rawLine.trimmingCharacters(in: .whitespaces)
            guard !token.isEmpty, !token.hasPrefix("==>"), validateBrewPackageName(token) else { continue }
            if seen.insert(token).inserted {
                out.append(BrewSearchItem(kind: kind, name: token))
                if out.count >= limit { break }
            }
        }
        return out
    }

    // MARK: Unified App Updates (#57)

    public enum UpdateSource: String, Equatable, Sendable, CaseIterable {
        case sparkle = "Sparkle"
        case homebrew = "Homebrew"
        case macAppStore = "App Store"
        case githubRelease = "GitHub"
    }

    public struct AppUpdateNotice: Equatable, Sendable, Identifiable {
        public var id: String { "\(source.rawValue):\(bundleID)" }
        public var bundleID: String
        public var appName: String
        public var installedVersion: String
        public var latestVersion: String
        public var downloadURL: String
        public var source: UpdateSource
        public var identifier: String

        public init(
            bundleID: String,
            appName: String,
            installedVersion: String,
            latestVersion: String,
            downloadURL: String,
            source: UpdateSource = .sparkle,
            identifier: String = ""
        ) {
            self.bundleID = bundleID
            self.appName = appName
            self.installedVersion = installedVersion
            self.latestVersion = latestVersion
            self.downloadURL = downloadURL
            self.source = source
            self.identifier = identifier
        }
    }

    /// Parses `mas outdated` lines like `497799835  Xcode  (15.3 -> 15.4)`.
    public static func parseMasOutdated(_ output: String) -> [AppUpdateNotice] {
        guard let regex = try? NSRegularExpression(
            pattern: #"^\s*(\d+)\s+(.+?)\s+\(([^()]+?)\s*->\s*([^()]+?)\)\s*$"#
        ) else { return [] }
        var out: [AppUpdateNotice] = []
        for rawLine in output.split(whereSeparator: \.isNewline) {
            let line = String(rawLine)
            let range = NSRange(line.startIndex..., in: line)
            guard let match = regex.firstMatch(in: line, range: range),
                  let idR = Range(match.range(at: 1), in: line),
                  let nameR = Range(match.range(at: 2), in: line),
                  let curR = Range(match.range(at: 3), in: line),
                  let newR = Range(match.range(at: 4), in: line) else { continue }
            let appID = String(line[idR])
            let appName = String(line[nameR]).trimmingCharacters(in: .whitespaces)
            let installed = String(line[curR]).trimmingCharacters(in: .whitespaces)
            let latest = String(line[newR]).trimmingCharacters(in: .whitespaces)
            guard !appName.isEmpty, !latest.isEmpty else { continue }
            out.append(AppUpdateNotice(
                bundleID: "mas.\(appID)",
                appName: appName,
                installedVersion: installed,
                latestVersion: latest,
                downloadURL: "",
                source: .macAppStore,
                identifier: appID
            ))
        }
        return out.sorted { $0.appName.localizedCaseInsensitiveCompare($1.appName) == .orderedAscending }
    }

    /// Extracts validated `owner/repo` strictly from an HTTPS `github.com` URL.
    public static func extractGitHubRepo(from rawURL: String) -> String? {
        guard let url = URL(string: rawURL.trimmingCharacters(in: .whitespacesAndNewlines)),
              url.scheme?.lowercased() == "https",
              let host = url.host?.lowercased(),
              host == "github.com" || host == "www.github.com" else {
            return nil
        }
        let segments = url.pathComponents.filter { $0 != "/" && !$0.isEmpty }
        guard segments.count >= 2 else { return nil }
        let owner = segments[0]
        var repo = segments[1]
        if repo.hasSuffix(".git") {
            repo = String(repo.dropLast(4))
        }
        guard isSafeGitHubSlug(owner), isSafeGitHubSlug(repo) else { return nil }
        return "\(owner)/\(repo)"
    }

    private static func isSafeGitHubSlug(_ value: String) -> Bool {
        guard !value.isEmpty, value.count <= 100, value != ".", value != "..", !value.contains("..") else {
            return false
        }
        return value.unicodeScalars.allSatisfy { scalar in
            let v = scalar.value
            return (v >= 0x30 && v <= 0x39)
                || (v >= 0x41 && v <= 0x5A)
                || (v >= 0x61 && v <= 0x7A)
                || v == 0x2D || v == 0x5F || v == 0x2E
        }
    }

    /// Parses GitHub `/repos/{owner}/{repo}/releases/latest` JSON into an `AppUpdateNotice` if newer.
    public static func parseGitHubReleaseJSON(
        _ data: Data,
        repo: String,
        bundleID: String,
        appName: String,
        installedVersion: String
    ) -> AppUpdateNotice? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = obj["tag_name"] as? String else { return nil }
        let version = stripLeadingVersionPrefix(tag)
        guard !version.isEmpty, isNewerVersion(version, than: installedVersion) else { return nil }
        var link = (obj["html_url"] as? String) ?? "https://github.com/\(repo)/releases/latest"
        if let assets = obj["assets"] as? [[String: Any]],
           let dmgAsset = assets.first(where: {
               let n = ($0["name"] as? String ?? "").lowercased()
               return n.hasSuffix(".dmg") || n.hasSuffix(".pkg") || n.hasSuffix(".zip")
           }),
           let assetURL = dmgAsset["browser_download_url"] as? String,
           let parsed = URL(string: assetURL),
           parsed.scheme?.lowercased() == "https",
           let host = parsed.host?.lowercased(),
           host == "github.com" || host.hasSuffix(".githubusercontent.com") {
            link = assetURL
        }
        guard let finalURL = URL(string: link),
              finalURL.scheme?.lowercased() == "https",
              let finalHost = finalURL.host?.lowercased(),
              finalHost == "github.com" || finalHost.hasSuffix(".githubusercontent.com") else { return nil }
        return AppUpdateNotice(
            bundleID: bundleID,
            appName: appName,
            installedVersion: installedVersion,
            latestVersion: version,
            downloadURL: link,
            source: .githubRelease,
            identifier: repo
        )
    }

    public static func stripLeadingVersionPrefix(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("v") || trimmed.hasPrefix("V") {
            let rest = String(trimmed.dropFirst())
            if rest.first?.isNumber == true { return rest }
        }
        return trimmed
    }

    /// Compares dot-separated version strings (e.g. "2.10.0" > "2.9.4", stripping optional leading `v`).
    public static func isNewerVersion(_ candidate: String, than installed: String) -> Bool {
        let lhs = stripLeadingVersionPrefix(candidate).split(separator: ".").map { Int($0.prefix(while: \.isNumber)) ?? 0 }
        let rhs = stripLeadingVersionPrefix(installed).split(separator: ".").map { Int($0.prefix(while: \.isNumber)) ?? 0 }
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

    // MARK: Cleaner (#58), Messaging Downloads (#59) & App Uninstaller (#60)

    public enum CleanerCategory: String, Equatable, Sendable, CaseIterable, Identifiable, Codable {
        case cache = "cache"
        case log = "log"
        case orphanContainer = "orphan_container"

        public var id: String { rawValue }
        public var title: String {
            switch self {
            case .cache: return "Caches"
            case .log: return "Logs"
            case .orphanContainer: return "Orphaned Containers"
            }
        }
    }

    public struct CleanerCandidate: Equatable, Sendable, Identifiable, Codable {
        public var id: String { path }
        public var category: CleanerCategory
        public var name: String
        public var path: String
        public var bytes: UInt64
        public var ageDays: UInt64

        enum CodingKeys: String, CodingKey {
            case category, name, path, bytes
            case ageDays = "age_days"
        }

        public init(category: CleanerCategory, name: String, path: String, bytes: UInt64, ageDays: UInt64) {
            self.category = category
            self.name = name
            self.path = path
            self.bytes = bytes
            self.ageDays = ageDays
        }
    }

    public enum CleanerReminderInterval: String, Equatable, Sendable, CaseIterable, Identifiable {
        case weekly = "Weekly"
        case monthly = "Monthly"

        public var id: String { rawValue }
        public var seconds: TimeInterval {
            switch self {
            case .weekly: return 7 * 86_400
            case .monthly: return 30 * 86_400
            }
        }

        public static func fromChoice(_ raw: String) -> CleanerReminderInterval {
            raw.lowercased() == "monthly" ? .monthly : .weekly
        }
    }

    public static func cleanerReminderDue(
        enabled: Bool,
        lastPromptEpoch: TimeInterval,
        nowEpoch: TimeInterval,
        interval: CleanerReminderInterval
    ) -> Bool {
        guard enabled, nowEpoch > 0 else { return false }
        if lastPromptEpoch <= 0 { return true }
        return (nowEpoch - lastPromptEpoch) >= interval.seconds
    }

    public struct MessagingDownloadItem: Equatable, Sendable, Identifiable, Codable {
        public var id: String { path }
        public var app: String
        public var name: String
        public var path: String
        public var bytes: UInt64
        public var ageDays: UInt64

        enum CodingKeys: String, CodingKey {
            case app, name, path, bytes
            case ageDays = "age_days"
        }

        public init(app: String, name: String, path: String, bytes: UInt64, ageDays: UInt64) {
            self.app = app
            self.name = name
            self.path = path
            self.bytes = bytes
            self.ageDays = ageDays
        }
    }

    public static func filterMessagingDownloads(
        _ items: [MessagingDownloadItem],
        appFilter: String?,
        query: String
    ) -> [MessagingDownloadItem] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let appLower = appFilter?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return items.filter { item in
            if let appLower, !appLower.isEmpty, appLower != "all", item.app.lowercased() != appLower {
                return false
            }
            guard !trimmed.isEmpty else { return true }
            return item.name.lowercased().contains(trimmed)
                || item.app.lowercased().contains(trimmed)
                || item.path.lowercased().contains(trimmed)
        }
    }

    public struct AppLeftoverItem: Equatable, Sendable, Identifiable, Codable {
        public var id: String { path }
        public var bucket: String
        public var name: String
        public var path: String
        public var bytes: UInt64
        public var ageDays: UInt64

        enum CodingKeys: String, CodingKey {
            case bucket, name, path, bytes
            case ageDays = "age_days"
        }

        public init(bucket: String, name: String, path: String, bytes: UInt64, ageDays: UInt64) {
            self.bucket = bucket
            self.name = name
            self.path = path
            self.bytes = bytes
            self.ageDays = ageDays
        }
    }

    public struct InstalledAppSummary: Equatable, Sendable, Identifiable {
        public var id: String { path }
        public var bundleID: String
        public var name: String
        public var version: String
        public var path: String
        public var sizeBytes: UInt64
        public var sparkleFeedURL: String?
        public var githubRepo: String?

        public init(
            bundleID: String,
            name: String,
            version: String,
            path: String,
            sizeBytes: UInt64 = 0,
            sparkleFeedURL: String? = nil,
            githubRepo: String? = nil
        ) {
            self.bundleID = bundleID
            self.name = name
            self.version = version
            self.path = path
            self.sizeBytes = sizeBytes
            self.sparkleFeedURL = sparkleFeedURL
            self.githubRepo = githubRepo
        }
    }

    /// Generates strictly confined per-user leftover paths across all 11 user `~/Library` buckets
    /// (never system paths, never traversal). Callers must move found paths to Trash via
    /// `FileManager.trashItem`, never `rm -rf`.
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
            "\(library)/Logs/\(cleanID)",
            "\(library)/Containers/\(cleanID)",
            "\(library)/Group Containers/group.\(cleanID)",
            "\(library)/WebKit/\(cleanID)",
            "\(library)/HTTPStorages/\(cleanID)",
            "\(library)/HTTPStorages/\(cleanID).binarycookies",
            "\(library)/LaunchAgents/\(cleanID).plist",
            "\(library)/Application Scripts/\(cleanID)",
        ]
        if !cleanName.isEmpty && cleanName != cleanID {
            candidates.append("\(library)/Application Support/\(cleanName)")
            candidates.append("\(library)/Caches/\(cleanName)")
            candidates.append("\(library)/Logs/\(cleanName)")
        }
        return candidates
    }

    /// Core macOS system process names that Process Killer must never signal.
    public static let protectedProcessNames: Set<String> = [
        "launchd", "kernel_task", "windowserver", "finder", "dock",
        "loginwindow", "systemuiserver", "coreaudiod", "bluetoothd",
        "mds", "mds_stores", "configd", "syslogd", "usereventagent",
    ]

    public enum ProcessSort: String, CaseIterable, Equatable, Sendable, Identifiable {
        case cpu = "CPU"
        case memory = "Memory"
        case name = "Name"

        public var id: String { rawValue }
    }

    public struct RunningProcessItem: Equatable, Sendable, Identifiable {
        public var id: Int32 { pid }
        public var pid: Int32
        public var name: String
        public var cpuPercent: Double
        public var memoryBytes: UInt64
        public var commandLine: String
        public var canSafelyStop: Bool

        public init(
            pid: Int32,
            name: String,
            cpuPercent: Double,
            memoryBytes: UInt64,
            commandLine: String = "",
            canSafelyStop: Bool = true
        ) {
            self.pid = pid
            self.name = name
            self.cpuPercent = max(0, cpuPercent.isFinite ? cpuPercent : 0)
            self.memoryBytes = memoryBytes
            self.commandLine = commandLine
            self.canSafelyStop = canSafelyStop
        }

        public static func canSafelyStop(pid: Int32, name: String, ownPID: Int32) -> Bool {
            guard pid > 1, pid != ownPID else { return false }
            let lower = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return !protectedProcessNames.contains(lower)
        }
    }

    /// Parses `ps -axo pid=,pcpu=,rss=,comm=,args=` output into `RunningProcessItem` values.
    public static func parsePsProcesses(_ output: String, ownPID: Int32 = 0) -> [RunningProcessItem] {
        var items: [RunningProcessItem] = []
        var seenPIDs = Set<Int32>()
        for rawLine in output.split(whereSeparator: \.isNewline) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }
            let parts = trimmed.split(maxSplits: 3, omittingEmptySubsequences: true, whereSeparator: { $0.isWhitespace })
            guard parts.count >= 4,
                  let pid = Int32(parts[0]),
                  let cpu = Double(parts[1]),
                  let rssKB = UInt64(parts[2]),
                  seenPIDs.insert(pid).inserted else { continue }
            let cmd = String(parts[3]).trimmingCharacters(in: .whitespaces)
            let firstToken = cmd.split(separator: " ").first.map(String.init) ?? cmd
            let baseName = (firstToken as NSString).lastPathComponent
            let name = baseName.isEmpty ? "PID \(pid)" : baseName
            items.append(RunningProcessItem(
                pid: pid,
                name: name,
                cpuPercent: cpu,
                memoryBytes: rssKB * 1024,
                commandLine: cmd,
                canSafelyStop: RunningProcessItem.canSafelyStop(pid: pid, name: name, ownPID: ownPID)
            ))
        }
        return items
    }

    public static func filterProcesses(
        _ items: [RunningProcessItem],
        query: String,
        sort: ProcessSort
    ) -> [RunningProcessItem] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = q.isEmpty ? items : items.filter {
            $0.name.lowercased().contains(q)
                || $0.commandLine.lowercased().contains(q)
                || String($0.pid).contains(q)
        }
        switch sort {
        case .cpu:
            return filtered.sorted { ($0.cpuPercent, $0.memoryBytes) > ($1.cpuPercent, $1.memoryBytes) }
        case .memory:
            return filtered.sorted { ($0.memoryBytes, $0.cpuPercent) > ($1.memoryBytes, $1.cpuPercent) }
        case .name:
            return filtered.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
    }

    /// Deterministic human-readable byte size string (`0 B`, `4.2 KB`, `12.8 MB`, `1.45 GB`).
    public static func formatByteCount(_ bytes: UInt64) -> String {
        if bytes < 1024 { return "\(bytes) B" }
        let kb = Double(bytes) / 1024.0
        if kb < 1024.0 { return String(format: "%.1f KB", kb) }
        let mb = kb / 1024.0
        if mb < 1024.0 { return String(format: "%.1f MB", mb) }
        let gb = mb / 1024.0
        return String(format: "%.2f GB", gb)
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
