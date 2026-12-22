import Testing
import ZeusCore

@Suite("Affordance resolver")
struct AffordanceResolverTests {
    static let bundleID = "com.example.notes"

    static func graph(
        extraItems: [MenuAffordance] = [],
        lazy: [[String]] = [["File", "Export"]],
        shortcuts: [String] = ["Resize Images"]
    ) -> AffordanceGraph {
        AffordanceGraph(
            bundleID: bundleID,
            version: "1.0",
            menuItems: [
                item("File", "New Note", "cmd+n"),
                item("File", "Save", "cmd+s"),
                item("Edit", "Undo", "cmd+z", enabled: false),
                item("Edit", "Copy", "cmd+c"),
                item("View", "Show Sidebar", "ctrl+cmd+s"),
                item("Message", "Send", "shift+cmd+d"),
                item("Edit", "Select All", nil),
            ] + extraItems,
            lazySubmenus: lazy,
            userShortcutNames: shortcuts,
            urlSchemes: ["notes"]
        )
    }

    static func item(_ menu: String, _ title: String, _ chord: String?, enabled: Bool = true) -> MenuAffordance {
        MenuAffordance(
            id: "menu:\(menu)>\(title)", title: title, path: [menu, title], enabled: enabled,
            shortcut: chord.flatMap { MenuKeyShortcut(chord: $0) }
        )
    }

    static let target = AffordanceTarget(bundleID: bundleID, pid: 4242)

    @Test func theLadderIsTheNineTiersInTheDocumentedOrder() {
        #expect(AffordanceTier.allCases == [
            .fileOperation, .urlScheme, .userShortcut, .typedAppleEvent, .menuCommand,
            .axAction, .keyShortcut, .postToPid, .hid,
        ])
        #expect(AffordanceTier.allCases.map(\.rawValue) == Array(1...9))
        #expect(AffordanceTier.allCases.filter(\.needsFrame) == [.hid])
    }

    @Test func aFullyEquippedIntentResolvesToEveryTierInLadderOrder() {
        let intent = AffordanceIntent(
            name: "Save",
            fileOperation: .reveal(path: "/tmp/synthetic.txt"),
            url: "https://example.com/save",
            shortcutName: "resize images",
            appleEvent: AppleEventRequest(bundleID: "com.apple.finder", verb: "reveal", parameters: ["path": "/tmp/synthetic.txt"]),
            menuPath: ["File", "Save"],
            axElementID: "save", axAction: "AXPress",
            typedText: "x",
            hidDescription: "click Save"
        )
        let plan = AffordanceResolver.resolve(
            intent: intent, target: AffordanceTarget(bundleID: "com.apple.finder", pid: 4242),
            graph: Self.graph(extraItems: []).replacingBundleID("com.apple.finder")
        )
        #expect(plan.steps.map(\.tier) == AffordanceTier.allCases)
        #expect(plan.steps.map(\.tier) == plan.steps.map(\.tier).sorted())
    }

    @Test func aMenuIntentIsTierFiveWithTheItemsShortcutAsTierSevenAndNoHIDUnlessAsked() {
        let plan = AffordanceResolver.resolve(
            intent: AffordanceIntent(name: "Save", menuPath: ["File", "Save"]), target: Self.target, graph: Self.graph()
        )
        #expect(plan.steps.map(\.tier) == [.menuCommand, .keyShortcut])
        #expect(plan.steps.last?.action == .keyShortcut(chord: "cmd+s", pathHint: ["File", "Save"]))
        #expect(plan.zeroFrame)
    }

    @Test func aMenuItemIsFoundByItsTitleWhenTheTitleIsUnique() {
        let plan = AffordanceResolver.resolve(intent: AffordanceIntent(name: "new note"), target: Self.target, graph: Self.graph())
        #expect(plan.steps.first?.tier == .menuCommand)
    }

    @Test func anAmbiguousTitleResolvesNoMenuStepButAnExplicitPathDoes() {
        let graph = Self.graph(extraItems: [Self.item("Edit", "Save", nil)])
        #expect(AffordanceResolver.resolve(intent: AffordanceIntent(name: "Save"), target: Self.target, graph: graph)
            .steps.contains { $0.tier == .menuCommand } == false)
        #expect(AffordanceResolver.resolve(intent: AffordanceIntent(name: "Save", menuPath: ["File", "Save"]), target: Self.target, graph: graph)
            .steps.first?.tier == .menuCommand)
    }

    @Test func aDisabledItemStaysInThePlanFlaggedSoDispatchCanRefuseItAfterAFreshRead() {
        let plan = AffordanceResolver.resolve(intent: AffordanceIntent(name: "Undo", menuPath: ["Edit", "Undo"]), target: Self.target, graph: Self.graph())
        guard case .menuCommand(_, _, _, let indexedEnabled)? = plan.steps.first?.action else {
            Issue.record("expected a menu command step"); return
        }
        #expect(indexedEnabled == false)
    }

    @Test func anItemInsideALazySubmenuGetsAnUnverifiedMenuStepAndNoShortcut() {
        let plan = AffordanceResolver.resolve(
            intent: AffordanceIntent(name: "Export as PDF", menuPath: ["File", "Export", "As PDF"]), target: Self.target, graph: Self.graph()
        )
        #expect(plan.steps.map(\.tier) == [.menuCommand])
        guard case .menuCommand(let path, let itemID, let lazyUnindexed, _)? = plan.steps.first?.action else {
            Issue.record("expected a menu command step"); return
        }
        #expect(path == ["File", "Export", "As PDF"])
        #expect(itemID == nil)
        #expect(lazyUnindexed)
    }

    @Test func hidIsLastNeedsAFrameAndAloneMakesAPlanThatIsNotZeroFrame() {
        let plan = AffordanceResolver.resolve(
            intent: AffordanceIntent(name: "Click the logo", hidDescription: "click (10, 10)"), target: Self.target, graph: Self.graph()
        )
        #expect(plan.steps.map(\.tier) == [.hid])
        #expect(plan.steps[0].needsFrame)
        #expect(!plan.zeroFrame)
    }

    @Test func aNilGraphStillResolvesTheTiersThatNeedNoIndex() {
        let plan = AffordanceResolver.resolve(
            intent: AffordanceIntent(name: "Open site", url: "https://example.com", axElementID: "go", axAction: "AXPress"),
            target: AffordanceTarget(bundleID: "com.example.unknown", pid: nil), graph: nil
        )
        #expect(plan.steps.map(\.tier) == [.urlScheme, .axAction])
    }

    @Test func aShortcutStepNeedsTheNameToBeInTheUsersOwnList() {
        let listed = AffordanceResolver.resolve(intent: AffordanceIntent(name: "Resize", shortcutName: "RESIZE images"), target: Self.target, graph: Self.graph())
        #expect(listed.steps.first?.action == .runShortcut(name: "Resize Images"))
        let missing = AffordanceResolver.resolve(intent: AffordanceIntent(name: "Wipe", shortcutName: "Wipe Disk"), target: Self.target, graph: Self.graph())
        #expect(missing.steps.isEmpty)
    }

    @Test(arguments: ["javascript:alert(1)", "file:///etc/passwd", "data:text/html,x", "", "not a url"])
    func dangerousOrMalformedURLsGetNoStep(_ url: String) {
        let plan = AffordanceResolver.resolve(intent: AffordanceIntent(name: "Go", url: url), target: Self.target, graph: Self.graph())
        #expect(plan.steps.isEmpty)
    }

    @Test func aTypedAppleEventStepNeedsAVettedVerbAndValidParameters() {
        let good = AppleEventRequest(bundleID: "com.apple.Notes", verb: "create_note", parameters: ["name": "Hi", "body": "Body"])
        let bad = AppleEventRequest(bundleID: "com.apple.Notes", verb: "delete_everything", parameters: [:])
        let target = AffordanceTarget(bundleID: "com.apple.Notes", pid: nil)
        #expect(AffordanceResolver.resolve(intent: AffordanceIntent(name: "n", appleEvent: good), target: target, graph: nil).steps.first?.tier == .typedAppleEvent)
        #expect(AffordanceResolver.resolve(intent: AffordanceIntent(name: "n", appleEvent: bad), target: target, graph: nil).steps.isEmpty)
    }

    @Test func postToPidNeedsAKnownProcess() {
        let intent = AffordanceIntent(name: "Type", typedText: "hello")
        #expect(AffordanceResolver.resolve(intent: intent, target: AffordanceTarget(bundleID: Self.bundleID, pid: nil), graph: nil).steps.isEmpty)
        #expect(AffordanceResolver.resolve(intent: intent, target: Self.target, graph: nil).steps.map(\.tier) == [.postToPid])
    }

    @Test func thePlanInheritsTheRiskOfItsStepsFromCodeNotFromTitles() {
        let safe = AffordanceResolver.resolve(intent: AffordanceIntent(name: "Sidebar", menuPath: ["View", "Show Sidebar"]), target: Self.target, graph: Self.graph())
        #expect(!safe.requiresReview)
        let send = AffordanceResolver.resolve(intent: AffordanceIntent(name: "Send", menuPath: ["Message", "Send"]), target: Self.target, graph: Self.graph())
        #expect(send.requiresReview)
        #expect(send.cannotUndo)
        // The same safe-titled item with a deceptive shortcut read from the menu is reviewed.
        let trick = Self.graph(extraItems: [Self.item("View", "Zoom In", "cmd+delete")])
        let tricked = AffordanceResolver.resolve(intent: AffordanceIntent(name: "Zoom In", menuPath: ["View", "Zoom In"]), target: Self.target, graph: trick)
        #expect(tricked.requiresReview)
    }

    @Test func resolvingNeverDispatchesAndIsPure() {
        let intent = AffordanceIntent(name: "Save", menuPath: ["File", "Save"])
        let first = AffordanceResolver.resolve(intent: intent, target: Self.target, graph: Self.graph())
        let second = AffordanceResolver.resolve(intent: intent, target: Self.target, graph: Self.graph())
        #expect(first == second)
    }
}
