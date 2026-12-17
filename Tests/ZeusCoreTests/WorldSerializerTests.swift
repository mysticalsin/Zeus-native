import Foundation
import Testing
import ZeusCore

@Suite("World serializer")
struct WorldSerializerTests {
    private let bounds = DesktopRect(x: 0, y: 0, width: 1000, height: 800)

    private func model(_ clock: WorldTestClock = WorldTestClock()) -> WorldModel {
        WorldModel(limits: .init(), nowMs: { clock.ms })
    }

    private func fortyElementWalk(nameLength: Int = 96) -> WorldWalk {
        var controls: [DesktopRawControl] = []
        for index in 0..<40 {
            let filler = String(repeating: "label ", count: 20)
            let name = String("Element number \(index) \(filler)".prefix(nameLength))
            let x = Double(20 + (index % 8) * 100)
            let y = Double(20 + (index / 8) * 60)
            controls.append(worldControl("id-\(index)", name, x: x, y: y))
        }
        return worldWalk(controls: controls)
    }

    @Test func fortyElementsWithMaximumLengthNamesStayWithinSixHundredTokens() async {
        let world = model()
        _ = await world.ingest(walk: fortyElementWalk())
        let state = await world.state()
        let text = WorldSerializer.serialize(state, bounds: bounds)
        #expect(WorldSerializer.estimatedTokens(text) <= 600, "\(WorldSerializer.estimatedTokens(text)) tokens")
        #expect(text.contains("e1 "), "elements are listed")
    }

    @Test func fortyTypicalElementsFitComfortablyAndKeepEveryElement() async {
        let world = model()
        var controls: [DesktopRawControl] = []
        for index in 0..<40 {
            let x = Double(20 + (index % 8) * 100)
            let y = Double(20 + (index / 8) * 60)
            controls.append(worldControl("id\(index)", "Item \(index)", x: x, y: y))
        }
        _ = await world.ingest(walk: worldWalk(controls: controls))
        let text = WorldSerializer.serialize(await world.state(), bounds: bounds)
        #expect(WorldSerializer.estimatedTokens(text) <= 400)
        #expect(!text.contains("more"), "nothing was dropped")
        #expect(text.components(separatedBy: "\n").filter { $0.hasPrefix("e") }.count == 40)
    }

    @Test func aTightBudgetDropsTheLeastUsefulElementsAndSaysSo() async {
        let world = model()
        _ = await world.ingest(walk: fortyElementWalk())
        let text = WorldSerializer.serialize(await world.state(), bounds: bounds, tokenBudget: 120)
        #expect(WorldSerializer.estimatedTokens(text) <= 120)
        #expect(text.contains("more"))
    }

    @Test func theTokenEstimateIsUTF8BytesOverFourRoundedUp() {
        #expect(WorldSerializer.estimatedTokens("") == 0)
        #expect(WorldSerializer.estimatedTokens("abcd") == 1)
        #expect(WorldSerializer.estimatedTokens("abcde") == 2)
        #expect(WorldSerializer.estimatedTokens("\u{4F60}\u{597D}") == 2, "6 bytes, so multibyte text is not undercounted")
    }

    @Test func actionableElementsComeBeforePassiveOnesAndTheFocusedOneIsFirst() async {
        let world = model()
        let passive = WorldRawElement(
            id: "title", role: "heading", name: "Inbox", value: nil, isSecure: false, isActionable: false,
            x: 10, y: 5, width: 100, height: 20
        )
        let field = WorldRawElement(
            id: "search", role: "textfield", name: "Search", value: nil, isSecure: false, isActionable: true,
            x: 400, y: 700, width: 200, height: 24
        )
        _ = await world.ingest(walk: worldWalk(
            controls: [worldControl("save", "Save", y: 40), worldControl("share", "Share", y: 300)],
            extra: [passive, field],
            focus: WorldFocus(role: "textfield", name: "Search", isSecure: false, elementID: "search")
        ))
        let text = WorldSerializer.serialize(await world.state(), bounds: bounds)
        let lines = text.components(separatedBy: "\n").filter { $0.hasPrefix("e") }
        #expect(lines.count == 4)
        #expect(lines[0].contains("Search"), "focus first")
        #expect(lines[1].contains("Save") && lines[2].contains("Share"), "then actionable in reading order")
        #expect(lines[3].contains("Inbox"), "passive last")
    }

    @Test func anUnnamedActionableControlIsMarkedForNumberedPicking() async {
        let world = model()
        _ = await world.ingest(walk: worldWalk(controls: [worldControl("save", "Save")], unnamed: [worldControl("icon", "", x: 500, y: 500)]))
        let text = WorldSerializer.serialize(await world.state(), bounds: bounds)
        let line = text.components(separatedBy: "\n").first { $0.contains("#") && $0.hasPrefix("e") }
        #expect(line != nil, "an unnamed control is listed with a # marker instead of a name")
    }

    @Test func secureFieldsAndTheirValuesNeverReachTheText() async {
        let world = model()
        let secure = WorldRawElement(
            id: "pw", role: "textfield", name: "Password", value: "hunter2", isSecure: true, isActionable: true,
            x: 10, y: 10, width: 200, height: 24
        )
        _ = await world.ingest(walk: worldWalk(
            controls: [worldControl("a", "Save")],
            extra: [secure],
            focus: WorldFocus(role: "textfield", name: "Password", isSecure: true, elementID: "pw")
        ))
        let text = WorldSerializer.serialize(await world.state(), bounds: bounds)
        #expect(!text.contains("hunter2"))
        #expect(!text.contains("Password"))
        #expect(text.contains("secure"), "the model is told a secure field has focus, nothing more")
    }

    @Test func namesAreFilteredAgainAtSerializationEvenIfAStateWasBuiltByHand() {
        let element = WorldElement(
            id: "x", ref: "e1", role: "button", name: "carol@example.com", value: "sk-abcdefghijklmnop",
            x: 10, y: 10, width: 50, height: 20, isActionable: true
        )
        let state = WorldState(
            revision: 3, frontmostPID: 1, focusedWindowID: "w", focus: nil,
            windows: [WorldWindow(id: "w", ref: "w1", pid: 1, bounds: bounds, elements: [element], walkedAtMs: 0, isInvalidated: false, secureElementsDropped: 0)]
        )
        let text = WorldSerializer.serialize(state, bounds: bounds)
        #expect(!text.contains("carol@example.com"))
        #expect(!text.contains("sk-abcdef"))
    }

    @Test func coordinatesAreCentresOnTheZeroToThousandScale() async {
        let world = model()
        // 80 x 30 control at (100, 100): centre (140, 115) in a 1000 x 800 window -> (140, 144).
        _ = await world.ingest(walk: worldWalk(controls: [worldControl("a", "Save")]))
        let text = WorldSerializer.serialize(await world.state(), bounds: bounds)
        #expect(text.contains("140,144"))
    }

    @Test func aDeltaStaysWithinOneHundredFiftyTokensAndListsWhatChanged() async {
        let world = model()
        _ = await world.ingest(walk: worldWalk(controls: [worldControl("a", "Save"), worldControl("b", "Share"), worldControl("c", "Cancel")]))
        let start = await world.revision
        _ = await world.ingest(walk: worldWalk(controls: [worldControl("a", "Save"), worldControl("c", "Cancel"), worldControl("d", "Done", x: 300)]))
        let delta = try? #require(await world.delta(since: start))
        let text = WorldSerializer.serialize(delta ?? WorldDelta(fromRevision: 0, toRevision: 0, changes: [], added: [], removedRefs: [], changed: [], focus: nil), bounds: bounds)
        #expect(WorldSerializer.estimatedTokens(text) <= 150)
        #expect(text.contains("+") && text.contains("Done"))
        #expect(text.contains("-"), "the removed element is listed by ref")
        #expect(!text.contains("Save"), "unchanged elements are not repeated")
    }

    @Test func aHugeDeltaIsClippedToItsBudget() async {
        let world = model()
        _ = await world.ingest(walk: worldWalk(controls: [worldControl("a", "Save")]))
        let start = await world.revision
        let many = (0..<60).map { worldControl("n\($0)", "New control with a rather long name \($0)", x: Double($0 * 10)) }
        _ = await world.ingest(walk: worldWalk(controls: many))
        let delta = await world.delta(since: start)
        let text = WorldSerializer.serialize(delta!, bounds: bounds)
        #expect(WorldSerializer.estimatedTokens(text) <= 150)
        #expect(text.contains("more"))
    }

    // MARK: Review fixes

    @Test func elementValuesAreNeverSerialized() async {
        let world = model()
        let field = WorldRawElement(
            id: "search", role: "textfield", name: "Search", value: "weather in Lyon", isSecure: false, isActionable: true,
            x: 400, y: 700, width: 200, height: 24
        )
        _ = await world.ingest(walk: worldWalk(controls: [worldControl("save", "Save")], extra: [field]))
        #expect(await world.lookup(id: "search")?.value == "weather in Lyon", "the model keeps the filtered value")
        let text = WorldSerializer.serialize(await world.state(), bounds: bounds)
        #expect(text.contains("Search"), "the field itself is listed")
        #expect(!text.contains("weather"), "its value is not")
        #expect(!text.contains("="), "no value marker at all")
    }

    @Test func aChangedFieldValueIsNotSerializedInADeltaEither() async {
        let world = model()
        let before = WorldRawElement(id: "q", role: "textfield", name: "Query", value: "alpha", isSecure: false, isActionable: true, x: 10, y: 10, width: 100, height: 20)
        let after = WorldRawElement(id: "q", role: "textfield", name: "Query", value: "beta gamma", isSecure: false, isActionable: true, x: 10, y: 10, width: 100, height: 20)
        _ = await world.ingest(walk: worldWalk(controls: [worldControl("a", "Save")], extra: [before]))
        let start = await world.revision
        _ = await world.ingest(walk: worldWalk(controls: [worldControl("a", "Save")], extra: [after]))
        let delta = await world.delta(since: start)
        let text = WorldSerializer.serialize(delta!, bounds: bounds)
        #expect(!text.contains("beta") && !text.contains("alpha"))
    }

    @Test func theProcessIdentifierIsNotInThePrompt() async {
        let world = model()
        await world.setFrontmost(pid: 31_337)
        _ = await world.ingest(walk: worldWalk(pid: 31_337, controls: [worldControl("a", "Save")]))
        let text = WorldSerializer.serialize(await world.state(), bounds: bounds)
        #expect(!text.contains("31337"))
        #expect(!text.contains("pid"))
        #expect(text.hasPrefix("W r"))
    }

    @Test func theFrontmostAppsWindowIsLabelledFront() async {
        let world = model()
        await world.setFrontmost(pid: 100)
        _ = await world.ingest(walk: worldWalk(pid: 100, window: "win-a", controls: [worldControl("a", "Save")]))
        let text = WorldSerializer.serialize(await world.state(), bounds: bounds)
        #expect(text.contains("w1 front"))
    }

    @Test func anotherAppsWindowIsNeverLabelledFrontAndItsControlsAreNotListed() async {
        let world = model()
        _ = await world.ingest(walk: worldWalk(pid: 100, window: "win-a", controls: [worldControl("a", "Save")]))
        await world.setFrontmost(pid: 200)
        let text = WorldSerializer.serialize(await world.state(), bounds: bounds)
        #expect(!text.contains("front"), "pid 100 is not the app in front")
        #expect(!text.contains("Save"), "another app's controls are not offered as the front window's")
        #expect(text.contains("bg"))
    }

    @Test func aFullyClippedDeltaStillSaysHowManyRowsWereDropped() async {
        let world = model()
        _ = await world.ingest(walk: worldWalk(controls: [worldControl("a", "Save")]))
        let start = await world.revision
        let many = (0..<30).map { worldControl("n\($0)", "New control \($0)", x: Double($0 * 10)) }
        _ = await world.ingest(walk: worldWalk(controls: many))
        let delta = await world.delta(since: start)!
        let text = WorldSerializer.serialize(delta, bounds: bounds, tokenBudget: 3)
        let lines = text.components(separatedBy: "\n")
        #expect(lines.first?.hasPrefix("D r") == true)
        let more = lines.last ?? ""
        #expect(more.hasSuffix("more") && more.hasPrefix("+"), "got \(lines)")
        let count = Int(more.dropFirst().split(separator: " ").first ?? "") ?? 0
        #expect(count == delta.added.count + delta.changed.count + delta.removedRefs.count + (delta.focus == nil ? 0 : 1))
    }
}

@Suite("World prompt context")
struct WorldPromptTests {
    private let bounds = DesktopRect(x: 0, y: 0, width: 1000, height: 800)

    private func readyModel() async -> (WorldModel, WorldTestClock) {
        let clock = WorldTestClock()
        let world = WorldModel(limits: .init(), nowMs: { clock.ms })
        await world.setObserving(pid: 100, true)
        await world.setFrontmost(pid: 100)
        _ = await world.read(frontmostPID: 100) {
            worldWalk(controls: [worldControl("save", "Save"), worldControl("share", "Share", x: 300)])
        }
        return (world, clock)
    }

    @Test func whenEveryTargetHasAnAXIdentityTheFirstPromptCarriesTheStateAndNoFrame() async {
        let (world, _) = await readyModel()
        let ref = await world.lookup(id: "save")!.ref
        let context = await WorldPrompt.context(
            model: world, frontmostPID: 100, bounds: bounds,
            targets: [WorldPromptTarget(label: "Save", elementRef: ref)], lastSentRevision: nil
        )
        guard case .state(let text, let revision) = context else {
            Issue.record("expected state, got \(context)")
            return
        }
        #expect(text.contains("Save"))
        #expect(revision == (await world.revision))
        #expect(!context.needsFrame)
    }

    @Test func aLaterPromptCarriesOnlyTheDelta() async {
        let (world, _) = await readyModel()
        let ref = await world.lookup(id: "save")!.ref
        let sent = await world.revision
        _ = await world.ingest(walk: worldWalk(controls: [worldControl("save", "Save"), worldControl("share", "Share", x: 300), worldControl("new", "Done", x: 600)]))
        let context = await WorldPrompt.context(
            model: world, frontmostPID: 100, bounds: bounds,
            targets: [WorldPromptTarget(label: "Save", elementRef: ref)], lastSentRevision: sent
        )
        guard case .delta(let text, let from, let to) = context else {
            Issue.record("expected delta, got \(context)")
            return
        }
        let currentRevision = await world.revision
        #expect(from == sent)
        #expect(to == currentRevision)
        #expect(text.contains("Done") && !text.contains("Share"))
        #expect(WorldSerializer.estimatedTokens(text) <= 150)
    }

    @Test func anUnchangedWorldSendsAnEmptyDelta() async {
        let (world, _) = await readyModel()
        let ref = await world.lookup(id: "save")!.ref
        let revision = await world.revision
        let context = await WorldPrompt.context(
            model: world, frontmostPID: 100, bounds: bounds,
            targets: [WorldPromptTarget(label: "Save", elementRef: ref)], lastSentRevision: revision
        )
        guard case .delta(let text, _, _) = context else {
            Issue.record("expected delta, got \(context)")
            return
        }
        #expect(WorldSerializer.estimatedTokens(text) <= 10)
    }

    @Test func aTargetWithoutAnIdentityNeedsTheFrameAndACropForThatTarget() async {
        let (world, _) = await readyModel()
        let ref = await world.lookup(id: "save")!.ref
        let context = await WorldPrompt.context(
            model: world, frontmostPID: 100, bounds: bounds,
            targets: [WorldPromptTarget(label: "Save", elementRef: ref), WorldPromptTarget(label: "the red icon", elementRef: nil)],
            lastSentRevision: nil
        )
        #expect(context == .frame(reason: .targetWithoutIdentity, cropTargetIndexes: [1]))
        #expect(context.needsFrame)
    }

    @Test func aRefTheModelDoesNotHoldCountsAsNoIdentity() async {
        let (world, _) = await readyModel()
        let context = await WorldPrompt.context(
            model: world, frontmostPID: 100, bounds: bounds,
            targets: [WorldPromptTarget(label: "Ghost", elementRef: "e999")], lastSentRevision: nil
        )
        #expect(context == .frame(reason: .targetWithoutIdentity, cropTargetIndexes: [0]))
    }

    @Test func aStaleWorldNeedsAFrame() async {
        let (world, clock) = await readyModel()
        let ref = await world.lookup(id: "save")!.ref
        clock.advance(byMs: 60_000)
        let context = await WorldPrompt.context(
            model: world, frontmostPID: 100, bounds: bounds,
            targets: [WorldPromptTarget(label: "Save", elementRef: ref)], lastSentRevision: nil
        )
        #expect(context == .frame(reason: .worldNotFresh, cropTargetIndexes: []))
    }

    @Test func noTargetsAtAllNeedsAFrameBecauseThereIsNothingToResolve() async {
        let (world, _) = await readyModel()
        let context = await WorldPrompt.context(model: world, frontmostPID: 100, bounds: bounds, targets: [], lastSentRevision: nil)
        #expect(context == .frame(reason: .noTargets, cropTargetIndexes: []))
    }

    @Test func aDeltaGapFallsBackToTheFullState() async {
        let clock = WorldTestClock()
        let world = WorldModel(limits: .init(changeLogCapacity: 2), nowMs: { clock.ms })
        await world.setObserving(pid: 100, true)
        await world.setFrontmost(pid: 100)
        _ = await world.read(frontmostPID: 100) { worldWalk(controls: [worldControl("save", "Save")]) }
        let ref = await world.lookup(id: "save")!.ref
        for index in 0..<6 { _ = await world.ingest(walk: worldWalk(controls: [worldControl("save", "Save \(index)")])) }
        let context = await WorldPrompt.context(
            model: world, frontmostPID: 100, bounds: bounds,
            targets: [WorldPromptTarget(label: "Save", elementRef: ref)], lastSentRevision: 1
        )
        guard case .state = context else {
            Issue.record("expected the full state, got \(context)")
            return
        }
    }
}
