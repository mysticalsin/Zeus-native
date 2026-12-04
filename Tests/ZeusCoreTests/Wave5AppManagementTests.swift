import Foundation
import Testing
@testable import ZeusCore

@Suite("Wave 5 App Management parsers, validators, filters & confinement rules")
struct Wave5AppManagementTests {
    @Test func lsofTCPAndUDPWithPsAttachmentAndSearchFilter() {
        let lsof = """
        p101
        cnode
        f12
        tIPv4
        PTCP
        n*:3000
        f13
        tIPv4
        PUDP
        n*:5353
        f14
        tIPv4
        PUDP
        n10.0.0.2:50123->8.8.8.8:53
        p202
        cpostgres
        f8
        tIPv6
        PTCP
        n[::1]:5432
        """
        let rawPorts = MaintenanceModels.parseLsofPorts(lsof)
        #expect(rawPorts.count == 3)
        #expect(rawPorts[0].port == 3000 && rawPorts[0].protocolKind == .tcp)
        #expect(rawPorts[1].port == 5353 && rawPorts[1].protocolKind == .udp)
        #expect(rawPorts[2].port == 5432 && rawPorts[2].protocolKind == .tcp)

        let ps = """
          101 /opt/homebrew/bin/node /Users/dev/server.js
          202 /opt/homebrew/opt/postgresql/bin/postgres -D /var/pg
        """
        let enriched = MaintenanceModels.attachCommandLines(to: rawPorts, psOutput: ps)
        #expect(enriched[0].commandLine.contains("server.js"))
        #expect(enriched[2].commandLine.contains("postgres -D"))

        let udpOnly = MaintenanceModels.filterPorts(enriched, query: "", protocolFilter: .udp)
        #expect(udpOnly.count == 1 && udpOnly[0].port == 5353)

        let byCmd = MaintenanceModels.filterPorts(enriched, query: "server.js", protocolFilter: nil)
        #expect(byCmd.count == 2) // both TCP 3000 and UDP 5353 belong to PID 101
    }

    @Test func unifiedUpdateParsersForMasGitHubAndVersionComparison() {
        let mas = """
        497799835  Xcode  (15.3 -> 15.4)
        1295203466 Microsoft Remote Desktop (10.9.6 -> 10.9.7)
        """
        let masItems = MaintenanceModels.parseMasOutdated(mas)
        #expect(masItems.count == 2)
        #expect(masItems[0].appName == "Microsoft Remote Desktop")
        #expect(masItems[0].identifier == "1295203466")
        #expect(masItems[0].source == .macAppStore)
        #expect(masItems[1].appName == "Xcode" && masItems[1].latestVersion == "15.4")

        #expect(MaintenanceModels.extractGitHubRepo(from: "https://github.com/acme/tool/releases") == "acme/tool")
        #expect(MaintenanceModels.extractGitHubRepo(from: "https://github.com/acme/tool.git") == "acme/tool")
        #expect(MaintenanceModels.extractGitHubRepo(from: "http://github.com/acme/tool") == nil)
        #expect(MaintenanceModels.extractGitHubRepo(from: "https://evil.example.com/acme/tool") == nil)
        #expect(MaintenanceModels.extractGitHubRepo(from: "https://github.com/../etc") == nil)

        let ghJSON = """
        {
          "tag_name": "v2.4.0",
          "html_url": "https://github.com/acme/tool/releases/tag/v2.4.0",
          "assets": [
            {"name": "Tool-2.4.0.dmg", "browser_download_url": "https://github.com/acme/tool/releases/download/v2.4.0/Tool-2.4.0.dmg"}
          ]
        }
        """
        let notice = MaintenanceModels.parseGitHubReleaseJSON(
            Data(ghJSON.utf8),
            repo: "acme/tool",
            bundleID: "com.acme.tool",
            appName: "Tool",
            installedVersion: "2.3.9"
        )
        #expect(notice?.latestVersion == "2.4.0")
        #expect(notice?.source == .githubRelease)
        #expect(notice?.downloadURL.hasSuffix("Tool-2.4.0.dmg") == true)

        // Same version returns nil
        let upToDate = MaintenanceModels.parseGitHubReleaseJSON(
            Data(ghJSON.utf8),
            repo: "acme/tool",
            bundleID: "com.acme.tool",
            appName: "Tool",
            installedVersion: "2.4.0"
        )
        #expect(upToDate == nil)
        #expect(MaintenanceModels.isNewerVersion("v2.10.0", than: "2.9.9"))
        // NB3: reject non-GitHub html_url
        let evilJSON = """
        {"tag_name": "v9.0.0", "html_url": "https://evil.example.com/phish"}
        """
        #expect(MaintenanceModels.parseGitHubReleaseJSON(
            Data(evilJSON.utf8),
            repo: "acme/tool",
            bundleID: "com.acme.tool",
            appName: "Tool",
            installedVersion: "1.0.0"
        ) == nil)
    }

    @Test func homebrewValidatorsAndSearchInstalledParsers() {
        #expect(MaintenanceModels.validateBrewPackageName("ripgrep"))
        #expect(MaintenanceModels.validateBrewPackageName("python@3.12"))
        #expect(MaintenanceModels.validateBrewPackageName("homebrew/cask/iterm2"))
        #expect(!MaintenanceModels.validateBrewPackageName("--force"))
        #expect(!MaintenanceModels.validateBrewPackageName("-v"))
        #expect(!MaintenanceModels.validateBrewPackageName("/tmp/evil.rb"))
        #expect(!MaintenanceModels.validateBrewPackageName("./evil.rb"))
        #expect(!MaintenanceModels.validateBrewPackageName("foo/bar"))
        #expect(!MaintenanceModels.validateBrewPackageName("owner/tap/evil.rb"))
        #expect(!MaintenanceModels.validateBrewPackageName("foo; rm -rf /"))
        #expect(!MaintenanceModels.validateBrewPackageName("../evil"))
        #expect(!MaintenanceModels.validateBrewPackageName(""))

        let searchOut = """
        ==> Formulae
        jq
        jq-lsp
        --bad-flag
        """
        let results = MaintenanceModels.parseBrewSearchOutput(searchOut, kind: .formula)
        #expect(results.map(\.name) == ["jq", "jq-lsp"])

        let installedOut = """
        git 2.47.0
        ripgrep 14.1.1
        """
        let installed = MaintenanceModels.parseBrewInstalledLines(installedOut, kind: .formula)
        #expect(installed.count == 2)
        #expect(installed[0].name == "git" && installed[0].version == "2.47.0")
    }

    @Test func cleanerReminderMessagingFiltersLeftoversAndByteFormatting() {
        #expect(!MaintenanceModels.cleanerReminderDue(enabled: false, lastPromptEpoch: 0, nowEpoch: 1000, interval: .weekly))
        #expect(MaintenanceModels.cleanerReminderDue(enabled: true, lastPromptEpoch: 0, nowEpoch: 1000, interval: .weekly))
        #expect(!MaintenanceModels.cleanerReminderDue(enabled: true, lastPromptEpoch: 1000, nowEpoch: 1000 + 3 * 86_400, interval: .weekly))
        #expect(MaintenanceModels.cleanerReminderDue(enabled: true, lastPromptEpoch: 1000, nowEpoch: 1000 + 8 * 86_400, interval: .weekly))
        #expect(!MaintenanceModels.cleanerReminderDue(enabled: true, lastPromptEpoch: 1000, nowEpoch: 1000 + 10 * 86_400, interval: .monthly))
        #expect(MaintenanceModels.cleanerReminderDue(enabled: true, lastPromptEpoch: 1000, nowEpoch: 1000 + 31 * 86_400, interval: .monthly))

        let downloads = [
            MaintenanceModels.MessagingDownloadItem(app: "Messages", name: "photo.heic", path: "/a", bytes: 2_000_000, ageDays: 14),
            MaintenanceModels.MessagingDownloadItem(app: "Telegram", name: "clip.mp4", path: "/b", bytes: 9_000_000, ageDays: 40),
        ]
        #expect(MaintenanceModels.filterMessagingDownloads(downloads, appFilter: "Telegram", query: "").count == 1)
        #expect(MaintenanceModels.filterMessagingDownloads(downloads, appFilter: "All", query: "photo").count == 1)

        let paths = MaintenanceModels.confinedLeftoverPaths(homeDirectory: "/Users/alice", bundleID: "com.acme.app", appName: "Acme")
        #expect(paths.contains("/Users/alice/Library/WebKit/com.acme.app"))
        #expect(paths.contains("/Users/alice/Library/HTTPStorages/com.acme.app"))
        #expect(paths.contains("/Users/alice/Library/LaunchAgents/com.acme.app.plist"))
        #expect(paths.contains("/Users/alice/Library/Application Scripts/com.acme.app"))
        #expect(paths.contains("/Users/alice/Library/Group Containers/group.com.acme.app"))
        #expect(paths.allSatisfy { $0.hasPrefix("/Users/alice/Library/") })

        #expect(MaintenanceModels.formatByteCount(512) == "512 B")
        #expect(MaintenanceModels.formatByteCount(2048) == "2.0 KB")
        #expect(MaintenanceModels.formatByteCount(5 * 1_048_576) == "5.0 MB")
    }
}
