import Foundation
import Testing
import ZeusCore
@testable import Zeus

/// A process runner that runs nothing. It answers from a script and records every launch it was asked for.
final class FakeProcessRunner: ProcessRunning, @unchecked Sendable {
    struct Launch: Equatable { let executable: String; let arguments: [String] }
    private let lock = NSLock()
    private var launches: [Launch] = []
    var results: [[String]: ProcessResult] = [:]
    var fallback = ProcessResult(status: 0, stdout: "", stderr: "", timedOut: false)

    var recorded: [Launch] { lock.lock(); defer { lock.unlock() }; return launches }

    private func record(_ launch: Launch) -> ProcessResult {
        lock.lock(); defer { lock.unlock() }
        launches.append(launch)
        return results[launch.arguments] ?? fallback
    }

    func run(executable: String, arguments: [String], timeout: TimeInterval) async -> ProcessResult {
        record(Launch(executable: executable, arguments: arguments))
    }
}

@Suite("Shortcuts bridge")
struct ShortcutsBridgeAppTests {
    private func bridge(listing: String = "Resize Images\nDaily Summary\n\nResize Images\n  Spaced  \n") -> (ShortcutsBridge, FakeProcessRunner) {
        let runner = FakeProcessRunner()
        runner.results[["list"]] = ProcessResult(status: 0, stdout: listing, stderr: "", timedOut: false)
        return (ShortcutsBridge(runner: runner), runner)
    }

    @Test func listUsesTheSystemShortcutsToolWithNoShellAndParsesNames() async throws {
        let (bridge, runner) = bridge()
        let names = try await bridge.list()
        #expect(names == ["Resize Images", "Daily Summary", "Spaced"], "trimmed, blank lines dropped, duplicates removed, order kept")
        #expect(runner.recorded == [.init(executable: "/usr/bin/shortcuts", arguments: ["list"])])
    }

    @Test func runUsesTheCanonicalNameAsOneArgumentNotAShellString() async {
        let (bridge, runner) = bridge()
        runner.results[["run", "Resize Images"]] = ProcessResult(status: 0, stdout: "done\n", stderr: "", timedOut: false)
        let outcome = await bridge.run(name: "resize IMAGES")
        #expect(outcome == .ran(output: "done"))
        #expect(runner.recorded.last == .init(executable: "/usr/bin/shortcuts", arguments: ["run", "Resize Images"]))
    }

    @Test func aNameNotInTheUsersListIsNotFoundAndNothingRuns() async {
        let (bridge, runner) = bridge()
        let outcome = await bridge.run(name: "Wipe Disk")
        #expect(outcome == .notFound)
        #expect(runner.recorded.map(\.arguments) == [["list"]])
    }

    @Test(arguments: ["", "  ", "-h", "--help", "a\u{0}b", "line\nbreak", "../../x"])
    func anInvalidNameIsRefusedBeforeAnythingLaunches(_ name: String) async {
        let (bridge, runner) = bridge(listing: "\(name)\nOther")
        let outcome = await bridge.run(name: name)
        #expect(outcome == .invalidName)
        #expect(runner.recorded.isEmpty)
    }

    @Test func aNonZeroExitIsAFailureWithTheTrimmedMessage() async {
        let (bridge, runner) = bridge()
        runner.results[["run", "Daily Summary"]] = ProcessResult(status: 1, stdout: "", stderr: "  Error: boom \n", timedOut: false)
        #expect(await bridge.run(name: "Daily Summary") == .failed(status: 1, message: "Error: boom"))
    }

    @Test func aTimeoutIsReportedAsTimedOut() async {
        let (bridge, runner) = bridge()
        runner.results[["run", "Daily Summary"]] = ProcessResult(status: 124, stdout: "", stderr: "", timedOut: true)
        #expect(await bridge.run(name: "Daily Summary") == .timedOut)
    }

    @Test func aFailedListSurfacesAsAnErrorAndRunReportsNotFound() async {
        let runner = FakeProcessRunner()
        runner.results[["list"]] = ProcessResult(status: 1, stdout: "", stderr: "denied", timedOut: false)
        let bridge = ShortcutsBridge(runner: runner)
        await #expect(throws: ShortcutsBridgeError.listFailed(status: 1, message: "denied")) { _ = try await bridge.list() }
        #expect(await bridge.run(name: "Anything") == .notFound)
    }

    @Test func theListIsReadOncePerBridgeUntilRefreshed() async throws {
        let (bridge, runner) = bridge()
        _ = try await bridge.list()
        _ = try await bridge.list()
        #expect(runner.recorded.count == 1)
        _ = try await bridge.list(refresh: true)
        #expect(runner.recorded.count == 2)
    }
}
