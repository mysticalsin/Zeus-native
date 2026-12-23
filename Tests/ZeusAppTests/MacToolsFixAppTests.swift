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
        let controller = MaintenanceController()
        var shown: [MaintenanceController.Tab] = []
        controller.previewUninstall(appURL: bundle, validate: { _ in nil }, present: { shown.append($0) })
        for _ in 0..<200 where controller.pendingUninstallApp == nil {
            try await Task.sleep(nanoseconds: 25_000_000)
        }
        #expect(shown == [.uninstaller])
        #expect(controller.pendingUninstallApp?.name == "Quokka")
        #expect(fm.fileExists(atPath: bundle.path))
    }

    @Test func aRefusedEmptyTrashIsNotReportedAsDone() async {
        let refused = await QuickUtilitiesController.emptyTrash { _, _ in false }
        #expect(!refused.contains("Emptied"))
        #expect(await QuickUtilitiesController.emptyTrash { _, _ in true } == "Emptied Trash.")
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
