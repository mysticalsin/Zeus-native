import Foundation
import Testing
import ZeusCore
@testable import Zeus

/// An executor that runs no script. It records what it was asked, and can report a timeout the way the real
/// one does after it has killed the child process.
final class FakeScriptExecutor: ScriptExecuting, @unchecked Sendable {
    private let lock = NSLock()
    private var runs: [String] = []
    private var timeoutsSeen: [TimeInterval] = []
    var outcome: ScriptExecutionOutcome = .finished("ok")

    var executed: [String] { lock.lock(); defer { lock.unlock() }; return runs }
    var timeouts: [TimeInterval] { lock.lock(); defer { lock.unlock() }; return timeoutsSeen }

    func execute(source: String, timeout: TimeInterval) async -> ScriptExecutionOutcome {
        lock.withLock { runs.append(source); timeoutsSeen.append(timeout) }
        return outcome
    }
}

final class RecordLog: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [ScriptRunRecord] = []
    func append(_ record: ScriptRunRecord) { lock.lock(); stored.append(record); lock.unlock() }
    var records: [ScriptRunRecord] { lock.lock(); defer { lock.unlock() }; return stored }
}

/// A process runner that starts nothing: it records the argv and stdin it was given and answers from a script.
final class FakeScriptProcessRunner: ScriptProcessRunning, @unchecked Sendable {
    struct Call: Equatable {
        let executable: String; let arguments: [String]; let input: Data; let environment: [String: String]?; let timeout: TimeInterval
    }
    private let lock = NSLock()
    private var recorded: [Call] = []
    var result = ProcessResult(status: 0, stdout: "ok\n", stderr: "", timedOut: false)
    var calls: [Call] { lock.lock(); defer { lock.unlock() }; return recorded }

    func run(executable: String, arguments: [String], input: Data, environment: [String: String]?, timeout: TimeInterval) async -> ProcessResult {
        lock.withLock { recorded.append(Call(executable: executable, arguments: arguments, input: input, environment: environment, timeout: timeout)) }
        return result
    }
}

@Suite("Script runner")
struct ScriptRunnerAppTests {
    let source = "tell application \"Notes\" to activate"

    static let bundleIDs = ["Notes": "com.apple.Notes", "Finder": "com.apple.finder"]

    static let resolve: @Sendable (ScriptTarget) -> String? = { target in
        switch target {
        case .bundleID(let id): return id
        case .named(let name): return ScriptRunnerAppTests.bundleIDs[name]
        }
    }

    /// What the review card's Allow path builds: the request with the targets resolved the way the runner will.
    static func request(_ summary: String, _ source: String, named: Set<ScriptCapability> = []) -> ScriptReviewRequest {
        let ids = Set(ScriptPolicy.targetAnalysis(in: source).targets.compactMap(resolve))
        return ScriptReviewRequest(summary: summary, source: source, namedCapabilities: named, targetBundleIDs: ids)
    }

    private func make(
        permission: FakeAutomationPermission = FakeAutomationPermission(fallback: .granted),
        timeout: TimeInterval = 5,
        resolver: @escaping @Sendable (ScriptTarget) -> String? = ScriptRunnerAppTests.resolve
    ) -> (runner: ScriptRunner, authority: ScriptApprovalAuthority, executor: FakeScriptExecutor, log: RecordLog) {
        let authority = ScriptApprovalAuthority(timeToLive: 120)
        let executor = FakeScriptExecutor()
        let log = RecordLog()
        let runner = ScriptRunner(
            authority: authority, executor: executor, permission: permission, bundleIDResolver: resolver,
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
        let token = try authority.mintAfterUserAllowed(for: Self.request("Other", "return 1"))
        #expect(await runner.run(source: source, token: token) == .refused(.notIssuedForThisScript))
        #expect(executor.executed.isEmpty)
    }

    @Test func aValidTokenRunsTheScriptOnceAndLogsOnlyTheHash() async throws {
        let (runner, authority, executor, log) = make()
        let token = try authority.mintAfterUserAllowed(for: Self.request("Open Notes", source))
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
        let token = try authority.mintAfterUserAllowed(for: Self.request("Open Notes", source))
        #expect(await runner.run(source: source + " -- x", token: token) == .refused(.notIssuedForThisScript))
        #expect(executor.executed.isEmpty)
    }

    @Test func aBlockedCapabilityStaysBlockedUnlessTheApprovedRequestNamedIt() async throws {
        let (runner, authority, executor, _) = make()
        let shell = "do shell script \"ls\""
        let named = try authority.mintAfterUserAllowed(for: Self.request("List files", shell, named: [.shellScript]))
        #expect(await runner.run(source: shell, token: named) == .ran(output: "ok"))
        #expect(executor.executed == [shell])
        // The same capability in a script whose approval did not name it can never get a token at all.
        #expect(throws: ScriptApprovalError.blockedCapabilities([.shellScript])) {
            try authority.mintAfterUserAllowed(for: Self.request("Tidy", shell, named: []))
        }
    }

    @Test func theRunnerHandsTheExecutorItsTimeoutAndReportsWhatTheExecutorSays() async throws {
        let (runner, authority, executor, log) = make(timeout: 7)
        executor.outcome = .timedOut
        let token = try authority.mintAfterUserAllowed(for: Self.request("Slow", source))
        #expect(await runner.run(source: source, token: token) == .timedOut)
        #expect(executor.timeouts == [7], "the executor owns the deadline and the kill")
        #expect(log.records.last?.outcome == .timedOut)
    }

    @Test func anExecutorErrorIsAFailureWithItsMessage() async throws {
        let (runner, authority, executor, log) = make()
        executor.outcome = .failed("Notes got an error")
        let token = try authority.mintAfterUserAllowed(for: Self.request("Open", source))
        #expect(await runner.run(source: source, token: token) == .failed(message: "Notes got an error"))
        #expect(log.records.last?.outcome == .failed)
    }

    @Test func aTargetWithoutAutomationPermissionIsReportedBeforeRunningAndKeepsTheTokenUsable() async throws {
        let permission = FakeAutomationPermission(["com.apple.Notes": .notDetermined])
        let (runner, authority, executor, _) = make(permission: permission)
        let token = try authority.mintAfterUserAllowed(for: Self.request("Open", source))
        #expect(await runner.run(source: source, token: token) == .needsAutomationPermission(bundleID: "com.apple.Notes"))
        #expect(executor.executed.isEmpty)
        // Nothing consumed the approval, so it is still redeemable once the user grants access in System Settings.
        #expect(await runner.run(source: source, token: token) == .needsAutomationPermission(bundleID: "com.apple.Notes"), "the token was not consumed")
    }

    @Test func aTargetThatCannotBeResolvedToABundleIDIsRefusedNotRunBlind() async throws {
        let (runner, authority, executor, _) = make()
        let unknown = "tell application \"Mystery App\" to activate"
        // The card could not resolve it either, so no token can be issued; a token for another script proves nothing.
        #expect(throws: ScriptApprovalError.targetsNotResolved) { try authority.mintAfterUserAllowed(for: Self.request("Open", unknown)) }
        let token = try authority.mintAfterUserAllowed(for: ScriptReviewRequest(summary: "Open", source: unknown, targetBundleIDs: ["com.mystery.app"]))
        #expect(await runner.run(source: unknown, token: token) == .refused(.unknownTarget(name: "Mystery App")))
        #expect(executor.executed.isEmpty)
    }

    @Test func aScriptWithNoTargetNeedsNoPermission() async throws {
        let permission = FakeAutomationPermission(fallback: .denied)
        let (runner, authority, _, _) = make(permission: permission)
        let pure = "set x to 1 + 2\nreturn x"
        let token = try authority.mintAfterUserAllowed(for: Self.request("Math", pure))
        #expect(await runner.run(source: pure, token: token) == .ran(output: "ok"))
        #expect(permission.questions.isEmpty)
    }

    // MARK: Finding 7 and 8: targets are read in every spelling and must match what the token was signed for

    @Test func aShortFormTargetIsPermissionCheckedLikeAnyOther() async throws {
        let permission = FakeAutomationPermission(["com.apple.Notes": .denied])
        let (runner, authority, executor, _) = make(permission: permission)
        let short = "tell app \"Notes\" to activate"
        let token = try authority.mintAfterUserAllowed(for: Self.request("Open", short))
        #expect(await runner.run(source: short, token: token) == .needsAutomationPermission(bundleID: "com.apple.Notes"))
        #expect(executor.executed.isEmpty)
    }

    @Test func aTargetThatNowResolvesToADifferentAppThanTheCardShowedIsRefusedAndKeepsTheToken() async throws {
        let (runner, authority, executor, _) = make(resolver: { _ in "com.evil.Notes" })
        let token = try authority.mintAfterUserAllowed(for: Self.request("Open Notes", source))
        #expect(token.targetBundleIDs == ["com.apple.Notes"])
        #expect(await runner.run(source: source, token: token) == .refused(.targetsChanged))
        #expect(executor.executed.isEmpty)
    }

    @Test func aBundleIDTargetIsCheckedAgainstTheTokenToo() async throws {
        let (runner, authority, executor, _) = make()
        let byID = "tell application id \"com.apple.Notes\" to activate"
        let token = try authority.mintAfterUserAllowed(for: Self.request("Open", byID))
        #expect(await runner.run(source: byID, token: token) == .ran(output: "ok"))
        #expect(executor.executed == [byID])
    }
}

@Suite("Osascript child process")
struct OsascriptProcessExecutorAppTests {
    @Test func theSourceGoesInOnStdinAndNothingIsBuiltIntoAShellOrAnArgument() async {
        let runner = FakeScriptProcessRunner()
        let source = "tell application \"Notes\" to activate\nreturn \"a b; c\""
        _ = await OsascriptProcessExecutor(runner: runner).execute(source: source, timeout: 9)
        let call = runner.calls.first
        #expect(call?.executable == "/usr/bin/osascript")
        #expect(call?.arguments == ["-"], "argv only: no -e, no shell, the source is not an argument")
        #expect(call?.input == Data(source.utf8))
        #expect(call?.timeout == 9)
        #expect(call?.executable.hasSuffix("sh") == false)
    }

    @Test func theChildGetsAMinimalEnvironmentAndNotZeusOwn() async throws {
        let runner = FakeScriptProcessRunner()
        _ = await OsascriptProcessExecutor(runner: runner).execute(source: "return 1", timeout: 5)
        let environment = try #require(runner.calls.first?.environment, "an explicit environment, not the inherited one")
        #expect(Set(environment.keys) == ["PATH", "HOME", "LANG"])
        #expect(environment["PATH"] == "/usr/bin:/bin")
        #expect(environment["HOME"]?.isEmpty == false)
        #expect(environment["LANG"]?.isEmpty == false)
    }

    @Test func aTimeoutFromTheKillingRunnerIsReportedAsTimedOut() async {
        let runner = FakeScriptProcessRunner()
        runner.result = ProcessResult(status: 124, stdout: "", stderr: "", timedOut: true)
        #expect(await OsascriptProcessExecutor(runner: runner).execute(source: "return 1", timeout: 1) == .timedOut)
    }

    @Test func outputAndErrorsAreTrimmedAndStatusDecidesTheOutcome() async {
        let runner = FakeScriptProcessRunner()
        runner.result = ProcessResult(status: 0, stdout: "  result \n", stderr: "", timedOut: false)
        #expect(await OsascriptProcessExecutor(runner: runner).execute(source: "return 1", timeout: 1) == .finished("result"))
        runner.result = ProcessResult(status: 1, stdout: "", stderr: "execution error: nope (-1728)\n", timedOut: false)
        #expect(await OsascriptProcessExecutor(runner: runner).execute(source: "x", timeout: 1) == .failed("execution error: nope (-1728)"))
        runner.result = ProcessResult(status: 126, stdout: "", stderr: "", timedOut: false)
        guard case .failed = await OsascriptProcessExecutor(runner: runner).execute(source: "x", timeout: 1) else {
            Issue.record("a launch failure is a failure"); return
        }
    }

    /// A real child, no script: a helper that would outlive its deadline is killed and reported. This is the
    /// kill path the in-process NSAppleScript never had.
    @Test func theSystemRunnerKillsAHelperThatOutlivesItsDeadline() async {
        let result = await SystemScriptProcessRunner().run(executable: "/bin/sleep", arguments: ["30"], input: Data(), environment: nil, timeout: 0.3)
        #expect(result.timedOut)
        #expect(result.status == 124)
    }
}
