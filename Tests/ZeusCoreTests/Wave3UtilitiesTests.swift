import Foundation
import Testing
@testable import ZeusCore

@Suite("Wave 3 clipboard, finder, everyday tools, and AI agent policies")
struct Wave3UtilitiesTests {
    @Test func clipboardAutoClearSupportsSleepAndScreenLockEventsAndExpandedLinkCleaning() {
        #expect(!ClipboardAutoClearPolicy.shouldClearForEvent(clearOnSleep: false, clearOnLock: false, event: .sleep))
        #expect(ClipboardAutoClearPolicy.shouldClearForEvent(clearOnSleep: true, clearOnLock: false, event: .sleep))
        #expect(!ClipboardAutoClearPolicy.shouldClearForEvent(clearOnSleep: true, clearOnLock: false, event: .screenLock))
        #expect(ClipboardAutoClearPolicy.shouldClearForEvent(clearOnSleep: false, clearOnLock: true, event: .screenLock))

        let dirty = "https://shop.example.com/item?id=99&utm_campaign=launch&gbraid=123&msclkid=xyz&_hsmi=44&keep=1#spec"
        #expect(LinkClean.cleaned(dirty) == "https://shop.example.com/item?id=99&keep=1#spec")

        let genericKept = "https://app.example.com/search?qid=123&feature=beta&pp=50&si=4&at_home=1&sc_id=7"
        #expect(LinkClean.cleaned(genericKept) == genericKept)
        #expect(LinkClean.cleaned("https://www.amazon.com/dp/B09V3KXJPB?qid=1700000&psc=1&th=1") == "https://www.amazon.com/dp/B09V3KXJPB?th=1")
        #expect(LinkClean.cleaned("https://www.youtube.com/watch?v=abc&feature=youtu.be&pp=ygU&si=xyz") == "https://www.youtube.com/watch?v=abc")
        #expect(LinkClean.cleaned("https://open.spotify.com/track/123?si=sharetoken") == "https://open.spotify.com/track/123")
    }

    @Test func finderSupportsF2RenameAndPasteImageAsPNGWhileRespectingTextFields() {
        let f2InList = FinderCutPastePolicy.State.evaluateExtraShortcut(
            f2RenameEnabled: true,
            pasteImageEnabled: false,
            frontmostBundleID: FinderCutPastePolicy.finderBundleID,
            focusedAXRole: "AXOutline",
            keyCode: 120,
            keyCharacter: "",
            command: false,
            option: false,
            shift: false,
            control: false,
            clipboardHasImageWithoutFiles: false
        )
        #expect(f2InList == .rewriteF2ToReturn)

        let f2InTextField = FinderCutPastePolicy.State.evaluateExtraShortcut(
            f2RenameEnabled: true,
            pasteImageEnabled: false,
            frontmostBundleID: FinderCutPastePolicy.finderBundleID,
            focusedAXRole: "AXTextField",
            keyCode: 120,
            keyCharacter: "",
            command: false,
            option: false,
            shift: false,
            control: false,
            clipboardHasImageWithoutFiles: false
        )
        #expect(f2InTextField == .passThrough)

        let pasteImg = FinderCutPastePolicy.State.evaluateExtraShortcut(
            f2RenameEnabled: false,
            pasteImageEnabled: true,
            frontmostBundleID: FinderCutPastePolicy.finderBundleID,
            focusedAXRole: "AXOutline",
            keyCode: 9,
            keyCharacter: "v",
            command: true,
            option: false,
            shift: false,
            control: false,
            clipboardHasImageWithoutFiles: true
        )
        #expect(pasteImg == .pasteImageAsPNG)
    }

    @Test func dmgAutoWatchRespectsSentinelSkipsTempMountsAndConfirmsUntaggedOutsideDownloads() {
        let off = DMGInstallPolicy.evaluateMountedVolume(
            autoWatchEnabled: false,
            volumePath: "/Volumes/AppInstall",
            topLevelEntries: ["Demo.app"],
            backingImagePath: "/Users/me/Downloads/Demo.dmg",
            downloadsDirectory: "/Users/me/Downloads",
            hasQuarantineAttribute: true
        )
        #expect(off == .ignore(reason: "disabled"))

        let optOut = DMGInstallPolicy.evaluateMountedVolume(
            autoWatchEnabled: true,
            volumePath: "/Volumes/AppInstall",
            topLevelEntries: ["Demo.app", DMGInstallPolicy.optOutSentinel],
            backingImagePath: "/Users/me/Downloads/Demo.dmg",
            downloadsDirectory: "/Users/me/Downloads",
            hasQuarantineAttribute: true
        )
        #expect(optOut == .ignore(reason: "opt-out-sentinel"))

        let tempImg = DMGInstallPolicy.evaluateMountedVolume(
            autoWatchEnabled: true,
            volumePath: "/Volumes/AppInstall",
            topLevelEntries: ["Demo.app"],
            backingImagePath: "/private/tmp/build.dmg",
            downloadsDirectory: "/Users/me/Downloads",
            hasQuarantineAttribute: false
        )
        #expect(tempImg == .ignore(reason: "temp-or-hidden-image"))

        let downloadsOffer = DMGInstallPolicy.evaluateMountedVolume(
            autoWatchEnabled: true,
            volumePath: "/Volumes/Demo",
            topLevelEntries: ["Demo.app"],
            backingImagePath: "/Users/me/Downloads/Demo.dmg",
            downloadsDirectory: "/Users/me/Downloads",
            hasQuarantineAttribute: false
        )
        #expect(downloadsOffer == .offerInstall(appName: "Demo.app", requiresExplicitTrashConfirmation: false))

        let outsideUntagged = DMGInstallPolicy.evaluateMountedVolume(
            autoWatchEnabled: true,
            volumePath: "/Volumes/Demo",
            topLevelEntries: ["Demo.app"],
            backingImagePath: "/Users/me/Desktop/Demo.dmg",
            downloadsDirectory: "/Users/me/Downloads",
            hasQuarantineAttribute: false
        )
        #expect(outsideUntagged == .offerInstall(appName: "Demo.app", requiresExplicitTrashConfirmation: true))
    }

    @Test func floatingShelfQuickPanelRadialProfilesScratchpadTabsQuitExclusionsAndDownloads() {
        let link = FloatingShelfPolicy.makeParkedTextOrLink("https://docs.swift.org/guide?utm_source=x")
        #expect(link?.kind == .link)
        #expect(link?.payload == "https://docs.swift.org/guide")

        let text = FloatingShelfPolicy.makeParkedTextOrLink("Meeting checklist\nLine 2")
        #expect(text?.kind == .text)
        #expect(text?.title == "Meeting checklist")

        #expect(QuickPanelPolicy.defaultTiles.count == 8)

        let essentials = RadialMenuProfilePolicy.sectors(forProfile: "Essentials")
        #expect(essentials.contains(where: { !$0.submenu.isEmpty }))
        #expect(RadialMenuProfilePolicy.sectors(forProfile: "Windowing").count == 6)

        var tabs = ScratchpadTabsState()
        tabs.updateActiveBody("# Heading\nNote one")
        let second = tabs.addTab(title: "Release Checklist")
        #expect(second != nil)
        #expect(tabs.tabs.count == 2)
        #expect(ScratchpadTabsState.safeExportFilename(title: "Release / Checklist!", ext: "md") == "Release---Checklist.md")
        tabs.removeTab(id: tabs.activeTabID)
        #expect(tabs.tabs.count == 1)

        let running = [
            QuitAllPolicy.AppInfo(bundleID: "com.apple.Safari", name: "Safari"),
            QuitAllPolicy.AppInfo(bundleID: "com.apple.TextEdit", name: "TextEdit"),
            QuitAllPolicy.AppInfo(bundleID: "com.apple.Music", name: "Music"),
        ]
        let parsedExcluded = QuitAllPolicy.parseExcluded("Music, com.apple.Mail")
        let targets = QuitAllPolicy.targets(
            running: running,
            ownBundleID: "app.zeus.native",
            userExcluded: parsedExcluded,
            frontmostBundleID: "com.apple.Safari",
            excludeFrontmost: true
        )
        #expect(targets.map(\.bundleID) == ["com.apple.TextEdit"])

        #expect(CleaningLockOverlayStyle.resolve("Compact Indicator") == .compactIndicator)
        #expect(CleaningLockOverlayStyle.resolve("unknown") == .opaqueBlack)

        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let rawDownloads = [
            NotchDownloadsPolicy.Entry(path: "/Downloads/.DS_Store", name: ".DS_Store", sizeBytes: 100, modifiedAt: now),
            NotchDownloadsPolicy.Entry(path: "/Downloads/big.crdownload", name: "big.crdownload", sizeBytes: 999, modifiedAt: now),
            NotchDownloadsPolicy.Entry(path: "/Downloads/old.pdf", name: "old.pdf", sizeBytes: 2048, modifiedAt: now.addingTimeInterval(-300)),
            NotchDownloadsPolicy.Entry(path: "/Downloads/new.png", name: "new.png", sizeBytes: 2_097_152, modifiedAt: now),
        ]
        let cleanDownloads = NotchDownloadsPolicy.filterAndSort(rawDownloads)
        #expect(cleanDownloads.map(\.name) == ["new.png", "old.pdf"])
        #expect(NotchDownloadsPolicy.formatSize(2_097_152) == "2.0 MB")
    }

    @Test func multiAgentParsersAndMultiCodexHomeBankedResetsAndBreakdownsWork() throws {
        let fm = FileManager.default
        let tempHome = fm.temporaryDirectory.appendingPathComponent("zeus-wave3-agents-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: tempHome) }

        let now = Date()
        let iso = ISO8601DateFormatter()
        let stamp = iso.string(from: now.addingTimeInterval(-120))

        // OpenCode log
        let ocDir = tempHome.appendingPathComponent(".local/share/opencode", isDirectory: true)
        try fm.createDirectory(at: ocDir, withIntermediateDirectories: true)
        let ocFile = ocDir.appendingPathComponent("session.jsonl")
        let ocLine = "{\"timestamp\":\"\(stamp)\",\"modelID\":\"claude-sonnet-4-5\",\"cwd\":\"/src/zeus\",\"tokens\":{\"input\":1500,\"output\":500,\"cacheRead\":200}}\n"
        try ocLine.write(to: ocFile, atomically: true, encoding: .utf8)

        // Copilot shutdown metrics log
        let cpDir = tempHome.appendingPathComponent(".copilot/logs", isDirectory: true)
        try fm.createDirectory(at: cpDir, withIntermediateDirectories: true)
        let cpFile = cpDir.appendingPathComponent("cli.log")
        let cpLine = "\(stamp) [shutdown] model=gpt-4.1 project=zeus-web prompt_tokens=800 completion_tokens=300\n"
        try cpLine.write(to: cpFile, atomically: true, encoding: .utf8)

        // Cursor agent-transcripts log
        let cuDir = tempHome.appendingPathComponent(".cursor/projects/my-app/agent-transcripts", isDirectory: true)
        try fm.createDirectory(at: cuDir, withIntermediateDirectories: true)
        let cuFile = cuDir.appendingPathComponent("run.jsonl")
        let cuLine = "{\"createdAt\":\"\(stamp)\",\"model\":\"claude-4-sonnet\",\"workspace\":\"/work/my-app\",\"usage\":{\"inputTokens\":2200,\"outputTokens\":700}}\n"
        try cuLine.write(to: cuFile, atomically: true, encoding: .utf8)

        // Two Codex homes with distinct banked reset times
        let codex1 = tempHome.appendingPathComponent(".codex/sessions", isDirectory: true)
        let codex2 = tempHome.appendingPathComponent("codex-work/sessions", isDirectory: true)
        try fm.createDirectory(at: codex1, withIntermediateDirectories: true)
        try fm.createDirectory(at: codex2, withIntermediateDirectories: true)
        let reset1 = Int(now.addingTimeInterval(3600).timeIntervalSince1970)
        let reset2 = Int(now.addingTimeInterval(7200).timeIntervalSince1970)
        let c1File = codex1.appendingPathComponent("rollout-1.jsonl")
        let c2File = codex2.appendingPathComponent("rollout-2.jsonl")
        let c1Line = "{\"timestamp\":\"\(stamp)\",\"type\":\"event_msg\",\"payload\":{\"type\":\"token_count\",\"rate_limits\":{\"plan_type\":\"pro\",\"primary\":{\"used_percent\":40,\"window_minutes\":300,\"resets_at\":\(reset1)}}}}\n"
        let c2Line = "{\"timestamp\":\"\(stamp)\",\"type\":\"event_msg\",\"payload\":{\"type\":\"token_count\",\"rate_limits\":{\"plan_type\":\"plus\",\"primary\":{\"used_percent\":20,\"window_minutes\":300,\"resets_at\":\(reset2)}}}}\n"
        try c1Line.write(to: c1File, atomically: true, encoding: .utf8)
        try c2Line.write(to: c2File, atomically: true, encoding: .utf8)
        for file in [ocFile, cpFile, cuFile, c1File, c2File] {
            try fm.setAttributes([.modificationDate: now], ofItemAtPath: file.path)
        }

        let scanner = UsageScanner(home: tempHome, days: 8, extraCodexHomes: tempHome.appendingPathComponent("codex-work").path)
        let snap = scanner.scan(now: now)

        #expect(snap.codexBankedResets.count == 2)
        let ocUsage = UsageSummary.make(provider: .opencode, entries: snap.entries, now: now)
        #expect(ocUsage.weekTokens == 2200)
        #expect(ocUsage.byModel.first?.name == "claude-sonnet-4-5")
        #expect(ocUsage.byProject.first?.name == "zeus")

        let cpUsage = UsageSummary.make(provider: .copilot, entries: snap.entries, now: now)
        #expect(cpUsage.weekTokens == 1100)
        #expect(cpUsage.byProject.first?.name == "zeus-web")

        let cuUsage = UsageSummary.make(provider: .cursor, entries: snap.entries, now: now)
        #expect(cuUsage.weekTokens == 2900)
        #expect(cuUsage.byProject.first?.name == "my-app")

        let codexUsage = UsageSummary.make(provider: .codex, entries: snap.entries, codexLimits: snap.codexLimits, now: now, codexBankedResets: snap.codexBankedResets)
        #expect(codexUsage.bankedResets.count == 2)
    }
}
