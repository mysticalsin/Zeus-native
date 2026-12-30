import Foundation
import Testing
import ZeusCore
@testable import Zeus

/// Hardening tests for AffordanceActuator, MenuIndexer and ShortcutsBridge (synthetic backends only).
@Suite("Affordance hardening (app)")
struct AffordanceHardeningAppTests {
    typealias Rig = AffordanceActuatorAppTests.Rig

    @MainActor @Test func unreadableLiveMenuStateRefusesInsteadOfFallingThroughToKeyShortcut() async {
        let rig = Rig()
        let planned = AffordanceResolver.resolve(
            intent: AffordanceIntent(name: "Save", menuPath: ["File", "Save"]),
            target: AffordanceActuatorAppTests.target,
            graph: rig.desk.affordanceGraph()
        )
        // Remove the menu item after indexing so `liveState` returns nil.
        rig.desk.menuBar.removeAll { $0.path == ["File", "Save"] }
        let result = await rig.approvedDispatch(planned)
        #expect(result.outcome == .refused(.menuItemChanged(path: ["File", "Save"])))
        #expect(rig.keys.chords.isEmpty, "must never post cmd+s blind when live menu state cannot be read")
    }

    @MainActor @Test func axActionIsRefusedWhileSecureInputIsActive() async {
        let rig = Rig()
        let actuator = LadderAffordanceActuator(
            backends: AffordanceBackends(ax: rig.ax, isSecureInputActive: { true }),
            approvals: rig.authority
        )
        let planned = AffordanceResolver.resolve(
            intent: AffordanceIntent(name: "Click", axElementID: "btn1", axAction: "AXPress"),
            target: AffordanceActuatorAppTests.target,
            graph: nil
        )
        let result = await actuator.dispatch(plan: planned, approval: rig.token(for: planned))
        #expect(result.outcome == .refused(.secureInput))
        #expect(rig.ax.performed.isEmpty)
    }

    @MainActor @Test func postToPidRefusesWhenStepPIDDoesNotMatchTargetPID() async {
        let rig = Rig()
        let forgedStep = AffordanceStep(
            tier: .postToPid,
            action: .postToPid(pid: 9999, chord: nil, text: "hello"),
            risk: AffordanceRisk(riskClass: .edit, reasons: ["types text"], cannotUndo: false)
        )
        let plan = AffordancePlan(target: AffordanceTarget(bundleID: "com.example.notes", pid: 4242), intentName: "Type", steps: [forgedStep])
        let result = await rig.approvedDispatch(plan)
        #expect(result.outcome == .refused(.invalid("target process mismatch")))
        #expect(rig.keys.pidPosts.isEmpty)
    }

    @Test func menuIndexerForgetAndMenuDidChangeDropHandlesAndInvalidateInFlightWalks() async {
        let gate = DispatchSemaphore(value: 0)
        let (enteredStream, enteredCont) = AsyncStream<Void>.makeStream()
        let indexer = MenuIndexer(walker: { pid in
            if pid == 10 {
                enteredCont.yield(())
                enteredCont.finish()
                _ = gate.wait(timeout: .now() + 2)
            }
            let item = MenuAffordance(id: "menu:Save", title: "Save", path: ["File", "Save"], enabled: true, shortcut: nil)
            return MenuWalkOutcome(
                snapshot: MenuIndexSnapshot(items: [item], lazySubmenus: [], truncated: false),
                handles: [item.id: FakeMenuSource.FakeHandle(enabled: true) as any MenuItemHandle]
            )
        }, isSecureInputActive: { false })

        let walkTask = Task.detached { await indexer.index(pid: 10, bundleID: "com.example.app", version: "1") }
        var iterator = enteredStream.makeAsyncIterator()
        #expect(await iterator.next() != nil)
        indexer.forget(pid: 10)
        gate.signal()
        let staleResult = await walkTask.value
        #expect(staleResult == nil, "an in-flight walk for a forgotten PID must never commit")
        #expect(indexer.cachedSnapshot(bundleID: "com.example.app", version: "1") == nil)
        #expect(indexer.isEnabled(pid: 10, itemID: "menu:Save") == nil)

        // Fresh walk for new PID succeeds, and menuDidChange clears handles as well as snapshot.
        let fresh = await indexer.index(pid: 11, bundleID: "com.example.app", version: "1")
        #expect(fresh != nil)
        #expect(indexer.isEnabled(pid: 11, itemID: "menu:Save") == true)
        indexer.menuDidChange(pid: 11)
        #expect(indexer.isEnabled(pid: 11, itemID: "menu:Save") == nil, "stale AX handles must be cleared on menuDidChange")
    }

    @Test(arguments: ["me.proton.pass", "com.strongboxsafe.strongbox", "com.authy.authy-mac", "com.yubico.yubioath", "com.roboform.mac"])
    func expandedPasswordAndAuthenticatorAppsAreExcludedFromMenuIndexing(_ bundleID: String) {
        #expect(MenuIndexer.isExcludedFromIndexing(bundleID: bundleID))
    }

    @MainActor @Test func systemFileOperatorRejectsRelativeAndEmptyPathsBeforeConstructingURLs() async {
        let op = SystemAffordanceFileOperator()
        let unsafeOps: [AffordanceFileOperation] = [
            .reveal(path: "relative/file.txt"),
            .open(path: ""),
            .trash(path: ""),
            .trash(path: "relative/file.txt"),
            .move(from: "relative/a", to: "/tmp/b"),
            .move(from: "/tmp/a", to: "relative/b"),
            .createFolder(path: "relative/dir"),
            .createFolder(path: "/tmp/../escape"),
        ]
        for fileOp in unsafeOps {
            await #expect(throws: AffordanceFileOps.Failure.invalidPath) {
                _ = try await op.perform(fileOp)
            }
        }
    }

    @Test func shortcutsRunnerStripsSecretsAndDyldVariablesFromChildEnvironment() {
        let dirty: [String: String] = [
            "PATH": "/usr/bin:/bin",
            "HOME": "/Users/test",
            "OPENAI_API_KEY": "synthetic-" + "openai-val",
            "ANTHROPIC_API_KEY": "synthetic-" + "anthropic-val",
            "AWS_SECRET_ACCESS_KEY": "synthetic-" + "aws-val",
            "DYLD_INSERT_LIBRARIES": "/tmp/evil.dylib",
            "JEV_API_KEY": "synthetic-" + "jev-val",
        ]
        let clean = SystemProcessRunner.sanitizedEnvironment(from: dirty)
        #expect(clean["PATH"] == "/usr/bin:/bin")
        #expect(clean["HOME"] == "/Users/test")
        #expect(clean["OPENAI_API_KEY"] == nil)
        #expect(clean["ANTHROPIC_API_KEY"] == nil)
        #expect(clean["AWS_SECRET_ACCESS_KEY"] == nil)
        #expect(clean["DYLD_INSERT_LIBRARIES"] == nil)
        #expect(clean["JEV_API_KEY"] == nil)
    }

    @Test func geminiTranscribeWithholdsSourceTextContainingSecrets() {
        let ledger = EgressLedger()
        #expect(GeminiTranscribeEngine.safeSourceText(nil, ledger: ledger) == nil)
        #expect(GeminiTranscribeEngine.safeSourceText("Draft email to Sam", ledger: ledger) == "Draft email to Sam")
        #expect(ledger.total == 0)

        let secret = "sk-ant-" + String(repeating: "z", count: 30)
        #expect(GeminiTranscribeEngine.safeSourceText("Use \(secret) here", ledger: ledger) == nil)
        #expect(ledger.total == 1)
    }
}
