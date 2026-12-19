import Foundation
import Testing
import ZeusCore
@testable import Zeus

/// The synthetic menu suite. Each step is one thing a user might ask of a notes-like app. The suite is ours
/// and synthetic: it says what the ladder resolves on this fixture, not on real apps. Not run in CI against
/// real apps; the live suite is a separate local task.
@MainActor
@Suite("Affordance bench")
struct AffordanceBenchAppTests {
    struct SuiteStep {
        let name: String
        let intent: AffordanceIntent
        var target = AffordanceTarget(bundleID: "com.example.notes", pid: 4242)
    }

    static func suite() -> [SuiteStep] {
        let finder = AffordanceTarget(bundleID: "com.apple.finder", pid: nil)
        let notes = AffordanceTarget(bundleID: "com.apple.Notes", pid: nil)
        return [
            SuiteStep(name: "save the note", intent: AffordanceIntent(name: "Save", menuPath: ["File", "Save"])),
            SuiteStep(name: "new note", intent: AffordanceIntent(name: "New Note", menuPath: ["File", "New Note"])),
            SuiteStep(name: "copy", intent: AffordanceIntent(name: "Copy", menuPath: ["Edit", "Copy"])),
            SuiteStep(name: "select all by title", intent: AffordanceIntent(name: "Select All")),
            SuiteStep(name: "show sidebar", intent: AffordanceIntent(name: "Show Sidebar", menuPath: ["View", "Show Sidebar"])),
            SuiteStep(name: "zoom in", intent: AffordanceIntent(name: "Zoom In", menuPath: ["View", "Zoom In"])),
            SuiteStep(name: "reveal a file", intent: AffordanceIntent(name: "Reveal", fileOperation: .reveal(path: "/tmp/synthetic.txt"))),
            SuiteStep(name: "open a web page", intent: AffordanceIntent(name: "Open", url: "https://example.com")),
            SuiteStep(name: "run the resize shortcut", intent: AffordanceIntent(name: "Resize", shortcutName: "Resize Images")),
            SuiteStep(
                name: "reveal in Finder by Apple Event",
                intent: AffordanceIntent(name: "Reveal", appleEvent: AppleEventRequest(bundleID: "com.apple.finder", verb: "reveal", parameters: ["path": "/tmp/synthetic.txt"])),
                target: finder
            ),
            SuiteStep(
                name: "create a note by Apple Event",
                intent: AffordanceIntent(name: "Note", appleEvent: AppleEventRequest(bundleID: "com.apple.Notes", verb: "create_note", parameters: ["name": "Hi", "body": "Body"])),
                target: notes
            ),
            SuiteStep(name: "press Share by AX id", intent: AffordanceIntent(name: "Share", axElementID: "share", axAction: "AXPress")),
            SuiteStep(name: "click an unlabeled logo", intent: AffordanceIntent(name: "Click logo", hidDescription: "click (88, 40)")),
            SuiteStep(name: "drag the divider", intent: AffordanceIntent(name: "Drag divider", hidDescription: "drag (700,300) to (500,300)")),
        ]
    }

    @Test func theSyntheticSuiteResolvesAtLeastSeventyPercentOfStepsWithZeroFrames() async {
        let rig = AffordanceActuatorAppTests.Rig()
        let sharedDesk = rig.desk
        sharedDesk.menuBar.append(contentsOf: [
            .init(title: "Select All", path: ["Edit", "Select All"], shortcut: "cmd+a", enabled: true),
            .init(title: "Show Sidebar", path: ["View", "Show Sidebar"], shortcut: "ctrl+cmd+s", enabled: true),
            .init(title: "Zoom In", path: ["View", "Zoom In"], shortcut: "cmd+plus", enabled: true),
        ])
        let graph = sharedDesk.affordanceGraph()
        let steps = Self.suite()

        var zeroFrameSteps = 0
        var report: [String] = []
        for step in steps {
            let capturesBefore = sharedDesk.captureCount
            let plan = AffordanceResolver.resolve(intent: step.intent, target: step.target, graph: step.target.bundleID == graph.bundleID ? graph : nil)
            let result = await rig.approvedDispatch(plan)
            let zeroFrame = result.outcome == .done && sharedDesk.captureCount == capturesBefore && !(result.tier?.needsFrame ?? true)
            if zeroFrame { zeroFrameSteps += 1 }
            report.append("\(zeroFrame ? "zero-frame" : "needs-frame") | \(step.name) | tier \(result.tier.map { String($0.rawValue) } ?? "-") | \(result.outcome)")
        }
        let share = Double(zeroFrameSteps) / Double(steps.count)
        print("affordance bench: \(zeroFrameSteps)/\(steps.count) steps resolved with zero frames = \(Int(share * 100))% (synthetic suite)")
        for line in report { print("  \(line)") }
        #expect(share >= 0.70)
        #expect(sharedDesk.captureCount == 0, "no screenshot was taken for any step the ladder resolved")
        #expect(sharedDesk.jpegEncodeCount == 0)
    }

    /// Timing is report-only: a wall-clock bound on a shared build machine is a flake. What is asserted is the
    /// work done (counted), which is what makes the path fast: one live read and one press per dispatch, no
    /// capture, no posted event, no second tier.
    @Test func aMenuCommandDispatchDoesCountedWorkAndReportsItsTime() async {
        let rig = AffordanceActuatorAppTests.Rig()
        let graph = rig.desk.affordanceGraph()
        let intent = AffordanceIntent(name: "Save", menuPath: ["File", "Save"])
        let target = AffordanceTarget(bundleID: "com.example.notes", pid: 4242)
        let iterations = 200
        let clock = ContinuousClock()
        var tiers = Set<AffordanceTier>()
        let elapsed = await clock.measure {
            for _ in 0..<iterations {
                let plan = AffordanceResolver.resolve(intent: intent, target: target, graph: graph)
                if let tier = await rig.approvedDispatch(plan).tier { tiers.insert(tier) }
            }
        }
        let milliseconds = (Double(elapsed.components.attoseconds) / 1e15 + Double(elapsed.components.seconds) * 1000) / Double(iterations)
        print("affordance bench (report only): resolve + dispatch of a menu command = \(milliseconds) ms each (synthetic backend, so no Accessibility latency)")
        #expect(rig.menu.pressedPaths.count == iterations)
        #expect(rig.menu.enabledReads == iterations, "exactly one live read per dispatch")
        #expect(tiers == [.menuCommand])
        #expect(rig.keys.chords.isEmpty && rig.keys.pidPosts.isEmpty)
        #expect(rig.desk.captureCount == 0 && rig.desk.postedEvents.isEmpty)
    }
}
