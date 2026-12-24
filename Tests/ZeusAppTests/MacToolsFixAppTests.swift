import AppKit
import CoreGraphics
import Foundation
import Testing
@testable import Zeus
@testable import ZeusCore
@testable import ZeusFling

private final class Recorder: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [[String]] = []
    func add(_ value: [String]) { lock.withLock { values.append(value) } }
    var all: [[String]] { lock.withLock { values } }
}

private struct FailingRunner: InsomniaCommandRunner {
    func run(_ tool: String, _ arguments: [String]) -> InsomniaCommandResult {
        .init(status: tool.hasSuffix("osascript") ? 1 : 0)
    }
}

/// Fail-first guards for the Mac tools and settings fixes (cleaner, uninstaller, fans, keys, updates, Fling).
@MainActor
@Suite struct MacToolsFixAppTests {
    private static func throwawayDefaults() -> UserDefaults? {
        UserDefaults(suiteName: NSTemporaryDirectory() + "zeus.mactools.\(UUID().uuidString)")
    }

    @Test func everyHistoryChangeIsSaved() throws {
        let model = TopBarModel(defaults: try #require(Self.throwawayDefaults()))
        var saves = 0
        _ = model.clipboard.add("secret", sourceApp: nil)
        model.onClipboardHistoryChange = { saves += 1 }
        let id = try #require(model.clipboard.entries.first?.id)
        model.clipboard.togglePin(id)
        model.clipboard.remove(id)
        model.clipboard.clear()
        #expect(saves == 3)
    }

    @Test func choosingAnAppInSettingsShowsTheListAndMovesNothing() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("zeus-app-\(UUID().uuidString)")
        let app = root.appendingPathComponent("Quokka.app/Contents")
        try fm.createDirectory(at: app, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let plist: [String: Any] = ["CFBundleIdentifier": "test.zeus.quokka.\(UUID().uuidString)"]
        try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            .write(to: app.appendingPathComponent("Info.plist"))
        let bundle = app.deletingLastPathComponent()
        let id = try #require(plist["CFBundleIdentifier"] as? String)
        let home = root.appendingPathComponent("home")
        let preferences = home.appendingPathComponent("Library/Preferences")
        try fm.createDirectory(at: preferences, withIntermediateDirectories: true)
        try Data().write(to: preferences.appendingPathComponent("\(id).plist"))
        let controller = MaintenanceController()
        controller.uninstallEnvironment = .init(home: home.path, applicationDirectories: [], locate: { _ in nil })
        var shown: [MaintenanceController.Tab] = []
        controller.previewUninstall(appURL: bundle, validate: { _ in nil }, present: { shown.append($0) })
        for _ in 0..<200 where controller.pendingUninstallApp == nil {
            try await Task.sleep(nanoseconds: 25_000_000)
        }
        #expect(shown == [.uninstaller])
        #expect(controller.pendingUninstallApp?.name == "Quokka")
        #expect(controller.pendingUninstallLeftovers.map(\.name) == ["\(id).plist"])
        #expect(fm.fileExists(atPath: bundle.path))
    }

    @Test func aRefusedEmptyTrashIsNotReportedAsDone() async {
        let refused = await QuickUtilitiesController.emptyTrash { _, _, _ in false }
        #expect(!refused.contains("Emptied"))
        #expect(await QuickUtilitiesController.emptyTrash { _, _, _ in true } == "Emptied Trash.")
    }

    @Test func emptyingAFullTrashIsNeverCutShort() async {
        let asked = Recorder()
        _ = await QuickUtilitiesController.emptyTrash { _, arguments, limit in
            asked.add(arguments + [limit.map { "\($0)" } ?? "no limit"])
            return true
        }
        #expect(asked.all.first?.last == "no limit")
        #expect(asked.all.first?.contains("with timeout of 86400 seconds") == true)
    }

    @Test func aCutThatCopiedNothingIsDroppedSoALaterCopyIsNotMoved() {
        let state = FinderCutTapState()
        state.setConfig(cutPaste: true, f2Rename: false, pasteImageAsPNG: false)
        func press(_ key: String, code: UInt16, change: Int) -> FinderCutPastePolicy.ShortcutAction {
            state.decide(frontBundleID: FinderCutPastePolicy.finderBundleID, focusedRole: nil, keyCode: code,
                         character: key, command: true, option: false, shift: false, control: false,
                         pasteboardChange: change)
        }
        #expect(press("x", code: 7, change: 10) == .rewriteCutToCopy)
        state.awaitCutLanding(after: 10, changeCount: { 10 }, pause: { _ in })
        #expect(press("v", code: 9, change: 11) == .passThrough)
    }

    @Test func aSiblingKeptOutsideTheUsualFoldersIsNotSelected() {
        func item(_ name: String) -> MaintenanceModels.AppLeftoverItem {
            .init(bucket: "Preferences", name: name, path: "/p/\(name)", bytes: 1, ageDays: 1)
        }
        let environment = MaintenanceController.UninstallEnvironment(
            home: "/nowhere", applicationDirectories: [],
            locate: { $0 == "test.zeus.quokka.canary" ? "/Volumes/Tools/Canary.app" : nil })
        let kept = MaintenanceController.withoutSiblings(
            [item("test.zeus.quokka.plist"), item("test.zeus.quokka.canary.plist"), item("test.zeus.quokka.helper.plist")],
            bundleID: "test.zeus.quokka", appPath: "/nowhere/Quokka.app", running: [], environment: environment)
        #expect(kept.map(\.name) == ["test.zeus.quokka.plist", "test.zeus.quokka.helper.plist"])
    }

    /// A stand-in helper file and a launcher that only records, so nothing is ever executed.
    private func fakeHelper(marked: Bool) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("zeus-fake-helper-\(UUID().uuidString)")
        let body = marked ? FanHelperIdentity.marker(ownerUID: getuid()) : "an older helper"
        try Data(body.utf8).write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
        return url
    }

    @Test func theFanExecutorOnlyDrivesFansThroughTheGate() async throws {
        for marked in [false, true] {
            let helper = try fakeHelper(marked: marked)
            defer { try? FileManager.default.removeItem(at: helper) }
            let launched = Recorder()
            let gate = FanHelperGenerationGate()
            let executor = FanHelperExecutor(gate: gate, helperPath: helper.path) { launched.add($1) }
            await executor.applyTarget(args: ["set-rpm", "0", "3000"], expectedGeneration: gate.current())
            #expect(launched.all == (marked ? [["set-rpm", "0", "3000"]] : []))
        }
    }

    @Test func anOlderHelperIsAskedOnceToHandTheFansBack() async throws {
        let helper = try fakeHelper(marked: false)
        defer { try? FileManager.default.removeItem(at: helper) }
        let launched = Recorder()
        let controller = FanControlController(helperPath: helper.path) { launched.add($1) }
        controller.releaseFansIfHelperRefused()
        controller.releaseFansIfHelperRefused()
        for _ in 0..<200 where launched.all.count < 2 { try await Task.sleep(nanoseconds: 10_000_000) }
        try await Task.sleep(nanoseconds: 100_000_000)
        #expect(launched.all.map(\.first) == ["set-auto", "set-auto"])
    }

    /// The real watcher code, pointed at a script that records its argument. No helper `main` runs.
    @Test func theWatchdogHandsTheFansBackWhenZeusDies() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("zeus-watchdog-\(UUID().uuidString)")
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let said = root.appendingPathComponent("said")
        let stub = root.appendingPathComponent("stub.sh")
        try "#!/bin/sh\necho \"$1\" > '\(said.path)'\n".write(to: stub, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: stub.path)
        try FanControlController.helperCSource
            .write(to: root.appendingPathComponent("helper.c"), atomically: true, encoding: .utf8)
        try """
        #include <unistd.h>
        #define main zeus_helper_main
        #include "helper.c"
        #undef main
        int main(void) {
            pid_t app = fork();
            if (app == 0) { usleep(300000); _exit(0); }
            start_watchdog(app);
            waitpid(app, NULL, 0);
            for (int i = 0; i < 500 && access("\(said.path)", F_OK) != 0; i++) usleep(10000);
            usleep(50000);
            return 0;
        }
        """.write(to: root.appendingPathComponent("harness.c"), atomically: true, encoding: .utf8)
        let binary = root.appendingPathComponent("harness")
        let built = try run("/usr/bin/clang", ["-Wall", "-DZEUS_OWNER_UID=501", "-DHELPER_PATH=\"\(stub.path)\"",
                                               "-DWATCHDOG_LOCK_DIR=\"\(root.path)\"", "-include", "sys/wait.h",
                                               "-framework", "IOKit", "-framework", "CoreFoundation",
                                               root.appendingPathComponent("harness.c").path, "-o", binary.path])
        #expect(built.status == 0, "\(built.output)")
        guard built.status == 0 else { return }
        _ = try run(binary.path, [])
        #expect((try? String(contentsOf: said, encoding: .utf8)) == "set-auto-all\n")
    }

    @Test func unreadableKeyMappingsAreNeverOverwritten() async throws {
        let suite = NSTemporaryDirectory() + "zeus.mactools-keys.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let written = Recorder()
        for (printed, expected) in [("hidutil: something went wrong", false), ("(null)", true)] {
            defaults.set(true, forKey: "active")
            let coordinator = KeyboardUtilityController.HidUtilCoordinator(
                gate: KeyboardUtilityController.HidUtilGenerationGate(),
                read: { TopBarProcessRunner.Output(status: 0, data: Data(printed.utf8)) },
                write: { written.add([$0]) },
                defaults: suite)
            let read = await coordinator.applyCapsLockRemap(expectedGen: 0, activeKey: "active", prevKey: "previous",
                                                            capsUsage: 1, f18Usage: 2)
            #expect(read == expected)
            #expect(written.all.count == (expected ? 1 : 0))
        }
    }

    @Test func aRestoreThatFailsIsKeptForTheNextTry() throws {
        let store = InsomniaJournalStore(files: InsomniaMemoryStore())
        var journal = InsomniaJournal(start: Date(), plannedEnd: nil, zeusPID: 4242, zeusExecutable: "/Z")
        journal.record(.disableSleep(previous: false))
        journal.record(.lowPowerMode(previous: false))
        journal.record(.audio(volume: 40, muted: false))
        try store.save(journal)
        let runner = FailingRunner()
        let lid = LidSleepGuard(runner: runner, store: store, signal: { _, _ in true }, tmuxPath: { nil },
                                zeusPID: 4242, zeusExecutable: "/Z")
        lid.loadForTesting()
        _ = lid.lidOpened()
        #expect(lid.journal?.changes.contains(.audio(volume: 40, muted: false)) == true)
        #expect(lid.journal?.changes.contains(.lowPowerMode(previous: false)) == false)
        #expect(store.load()?.changes.contains(.audio(volume: 40, muted: false)) == true)
    }

    private func brightnessUp() throws -> CGEvent {
        let event = NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: [], timestamp: 0,
                                       windowNumber: 0, context: nil, subtype: 8,
                                       data1: (2 << 16) | (0xA << 8), data2: -1)
        return try #require(event?.cgEvent)
    }

    @Test func aBrightnessKeyZeusCannotApplyReachesMacOS() throws {
        for applied in [false, true] {
            let tap = SystemHUDEventTap(volumeDevice: { 0 }, currentVolume: { nil },
                                        stepBrightness: { _, _ in applied }, onChange: {})
            #expect((tap.handle(try brightnessUp()) == nil) == applied)
        }
    }

    @Test func theAppNeverLaunchesAnOlderHelperToDriveFans() async {
        let launched = Recorder()
        let older = Data("an older helper".utf8)
        let why = await FanControlController.runHelper(arguments: ["set-rpm", "0", "3000"], binary: older,
                                                       ownerUID: 501) { launched.add($0) }
        #expect(why != nil)
        #expect(launched.all.isEmpty)
    }

    @Test func theInstalledHelperIsBuiltForOneAccount() {
        let args = FanControlController.helperCompileArguments(source: "s.c", binary: "b", ownerUID: 501)
        #expect(args.contains("-DZEUS_OWNER_UID=501"))
    }

    /// Compiles the helper's C into a harness and calls its own functions. The helper's `main` is renamed
    /// and never called, so nothing talks to the fan hardware.
    @Test func theHelperRefusesStrangersAndItsWatchdogWaitsForZeus() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("zeus-helper-\(UUID().uuidString)")
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        try FanControlController.helperCSource
            .write(to: root.appendingPathComponent("helper.c"), atomically: true, encoding: .utf8)
        try """
        #include <unistd.h>
        #include <stdio.h>
        #define main zeus_helper_main
        #include "helper.c"
        #undef main
        int main(void) {
            if (!caller_allowed(501, 501) || !caller_allowed(0, 501) || caller_allowed(502, 501)) return 1;
            pid_t child = fork();
            if (child == 0) { usleep(300000); _exit(0); }
            if (wait_for_exit(child) != 0) return 2;
            puts(helper_marker);
            return 0;
        }
        """.write(to: root.appendingPathComponent("harness.c"), atomically: true, encoding: .utf8)
        let binary = root.appendingPathComponent("harness")
        let built = try run("/usr/bin/clang", ["-Wall", "-DZEUS_OWNER_UID=501", "-framework", "IOKit",
                                               "-framework", "CoreFoundation",
                                               root.appendingPathComponent("harness.c").path, "-o", binary.path])
        #expect(built.status == 0, "\(built.output)")
        guard built.status == 0 else { return }
        let ran = try run(binary.path, [])
        #expect(ran.status == 0)
        #expect(ran.output.contains(FanHelperIdentity.marker(ownerUID: 501)))
    }

    private func run(_ path: String, _ arguments: [String]) throws -> (status: Int32, output: String) {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, String(decoding: data, as: UTF8.self))
    }

    private struct Feed: UpdateSource {
        let asked: Recorder
        func currentVersion() -> ZeusVersion { ZeusVersion(major: 1, minor: 0, patch: 0) }
        func latestOffer(feedEnabled: Bool, feedURL: String?) async -> UpdateOffer? {
            asked.add([String(feedEnabled)])
            return feedEnabled ? UpdateOffer(latest: ZeusVersion(major: 2, minor: 0, patch: 0)) : nil
        }
    }

    @Test func checkNowAsksTheFeedEvenWithAutomaticChecksOff() async throws {
        let suite = NSTemporaryDirectory() + "zeus.mactools-updates.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let asked = Recorder()
        let updates = UpdateCoordinator(defaults: defaults, source: Feed(asked: asked),
                                        feedSettings: { (false, "https://example.com/feed.json") })
        await updates.checkNow()
        #expect(asked.all.contains(["true"]))
        #expect(updates.menuBarBadgeText != nil)
        #expect(updates.checkNote?.contains("2.0") == true)
    }

    @Test func aTransferThatDiesOnTheReceivingSideSaysSo() async {
        let transport = FakeTransport()
        let model = TopBarModel(defaults: Self.throwawayDefaults()!)
        let service = FlingService(model: model, transport: transport, setting: { id in
            id == "fling.enabled" ? "true" : (SettingsCatalog.option(id)?.defaultValue ?? "")
        }, downloadsGranted: { true })
        service.reconfigure()
        let lost = UUID()
        transport.emit(.progress(stackID: lost, direction: .receive, done: 1, total: 9))
        transport.emit(.failed(stackID: lost, direction: .receive, reason: "peerLost"))
        for _ in 0..<200 where service.lastProblem == nil { try? await Task.sleep(nanoseconds: 10_000_000) }
        #expect(service.lastProblem?.contains("before it finished") == true)
        transport.emit(.declined(stackID: UUID(), direction: .receive, reason: .diskFull))
        for _ in 0..<200 where service.lastProblem?.contains("room") != true { try? await Task.sleep(nanoseconds: 10_000_000) }
        #expect(service.lastProblem?.contains("room") == true)
    }

    @Test func thePointerSettingNamesWhatItMoves() {
        #expect(SettingsCatalog.option("presence.nearCursor")?.title == "Show the dictation recorder next to the pointer")
    }
}
