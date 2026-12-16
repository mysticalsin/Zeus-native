import Foundation
import Testing
import ZeusCore
@testable import Zeus

/// An executor that runs no script. It can block, to exercise the timeout.
final class FakeScriptExecutor: ScriptExecuting, @unchecked Sendable {
    private let lock = NSLock()
    private var runs: [String] = []
    var blockSeconds: TimeInterval = 0
    var result = "ok"
    var error: String?

    var executed: [String] { lock.lock(); defer { lock.unlock() }; return runs }

    func execute(source: String) throws -> String {
        lock.lock(); runs.append(source); lock.unlock()
        if blockSeconds > 0 { Thread.sleep(forTimeInterval: blockSeconds) }
        if let error { throw ScriptExecutionError(message: error) }
        return result
    }
}

final class RecordLog: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [ScriptRunRecord] = []
    func append(_ record: ScriptRunRecord) { lock.lock(); stored.append(record); lock.unlock() }
    var records: [ScriptRunRecord] { lock.lock(); defer { lock.unlock() }; return stored }
}

@Suite("Script runner")
struct ScriptRunnerAppTests {
    let source = "tell application \"Notes\" to activate"

    private func make(
        permission: FakeAutomationPermission = FakeAutomationPermission(fallback: .granted),
        timeout: TimeInterval = 5
    ) -> (runner: ScriptRunner, authority: ScriptApprovalAuthority, executor: FakeScriptExecutor, log: RecordLog) {
        let authority = ScriptApprovalAuthority(timeToLive: 120)
        let executor = FakeScriptExecutor()
        let log = RecordLog()
        let runner = ScriptRunner(
            authority: authority, executor: executor, permission: permission,
            bundleIDResolver: { target in
                switch target {
                case .bundleID(let id): return id
                case .named(let name): return ["Notes": "com.apple.Notes", "Finder": "com.apple.finder"][name]
                }
            },
            timeout: timeout, log: { log.append($0) }
        )
        return (runner, authority, executor, log)
    }

    @Test func withoutATokenItRefusesAndRunsNothing() async {
        let (runner, _, executor, log) = make()
        let outcome = await runner.run(source: source, token: nil)
        #expect(outcome == .refused(.missingToken))
        #expect(executor.executed.isEmpty)
        #expect(log.records.map(\.outcome) == [.refused])
    }

    @Test func aTokenForADifferentScriptHashRefuses() async throws {
        let (runner, authority, executor, _) = make()
        let token = try authority.issue(for: ScriptReviewRequest(summary: "Other", source: "return 1"))
        #expect(await runner.run(source: source, token: token) == .refused(.notIssuedForThisScript))
        #expect(executor.executed.isEmpty)
    }

    @Test func aValidTokenRunsTheScriptOnceAndLogsOnlyTheHash() async throws {
        let (runner, authority, executor, log) = make()
        let token = try authority.issue(for: ScriptReviewRequest(summary: "Open Notes", source: source))
        let outcome = await runner.run(source: source, token: token)
        #expect(outcome == .ran(output: "ok"))
        #expect(executor.executed == [source])
        let record = try #require(log.records.first)
        #expect(record.scriptHash == ScriptHash.sha256Hex(source))
        #expect(record.outcome == .ran)
        #expect("\(record)".contains("Notes") == false, "the journal holds the hash, not the source")
        #expect(await runner.run(source: source, token: token) == .refused(.alreadyUsed))
        #expect(executor.executed.count == 1)
    }

    @Test func aSourceThatChangedAfterApprovalRefuses() async throws {
        let (runner, authority, executor, _) = make()
        let token = try authority.issue(for: ScriptReviewRequest(summary: "Open Notes", source: source))
        #expect(await runner.run(source: source + " -- x", token: token) == .refused(.notIssuedForThisScript))
        #expect(executor.executed.isEmpty)
    }

    @Test func aBlockedCapabilityStaysBlockedUnlessTheApprovedRequestNamedIt() async throws {
        let (runner, authority, executor, _) = make()
        let shell = "do shell script \"ls\""
        let named = try authority.issue(for: ScriptReviewRequest(summary: "List files", source: shell, namedCapabilities: [.shellScript]))
        #expect(await runner.run(source: shell, token: named) == .ran(output: "ok"))
        #expect(executor.executed == [shell])
        // The same capability in a script whose approval did not name it can never get a token at all.
        #expect(throws: ScriptApprovalError.blockedCapabilities([.shellScript])) {
            try authority.issue(for: ScriptReviewRequest(summary: "Tidy", source: shell, namedCapabilities: []))
        }
    }

    @Test func aScriptThatTimesOutReturnsTimedOutPromptlyAndIsLogged() async throws {
        let (runner, authority, executor, log) = make(timeout: 0.15)
        executor.blockSeconds = 2
        let token = try authority.issue(for: ScriptReviewRequest(summary: "Slow", source: source))
        let started = ContinuousClock.now
        let outcome = await runner.run(source: source, token: token)
        let elapsed = ContinuousClock.now - started
        #expect(outcome == .timedOut)
        #expect(elapsed < .seconds(1))
        #expect(log.records.last?.outcome == .timedOut)
    }

    @Test func anExecutorErrorIsAFailureWithItsMessage() async throws {
        let (runner, authority, executor, log) = make()
        executor.error = "Notes got an error"
        let token = try authority.issue(for: ScriptReviewRequest(summary: "Open", source: source))
        #expect(await runner.run(source: source, token: token) == .failed(message: "Notes got an error"))
        #expect(log.records.last?.outcome == .failed)
    }

    @Test func aTargetWithoutAutomationPermissionIsReportedBeforeRunningAndKeepsTheTokenUsable() async throws {
        let permission = FakeAutomationPermission(["com.apple.Notes": .notDetermined])
        let (runner, authority, executor, _) = make(permission: permission)
        let token = try authority.issue(for: ScriptReviewRequest(summary: "Open", source: source))
        #expect(await runner.run(source: source, token: token) == .needsAutomationPermission(bundleID: "com.apple.Notes"))
        #expect(executor.executed.isEmpty)
        // Nothing consumed the approval, so it is still redeemable once the user grants access in System Settings.
        #expect(await runner.run(source: source, token: token) == .needsAutomationPermission(bundleID: "com.apple.Notes"), "the token was not consumed")
    }

    @Test func aTargetThatCannotBeResolvedToABundleIDIsRefusedNotRunBlind() async throws {
        let (runner, authority, executor, _) = make()
        let unknown = "tell application \"Mystery App\" to activate"
        let token = try authority.issue(for: ScriptReviewRequest(summary: "Open", source: unknown))
        #expect(await runner.run(source: unknown, token: token) == .refused(.unknownTarget(name: "Mystery App")))
        #expect(executor.executed.isEmpty)
    }

    @Test func aScriptWithNoTargetNeedsNoPermission() async throws {
        let permission = FakeAutomationPermission(fallback: .denied)
        let (runner, authority, _, _) = make(permission: permission)
        let pure = "set x to 1 + 2\nreturn x"
        let token = try authority.issue(for: ScriptReviewRequest(summary: "Math", source: pure))
        #expect(await runner.run(source: pure, token: token) == .ran(output: "ok"))
        #expect(permission.questions.isEmpty)
    }
}
