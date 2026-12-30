import Foundation
import SceneKit
import Testing
@testable import Zeus
@testable import ZeusCore

private struct FakeNDJSONBrain: BrainProvider {
    let id: ProviderID = .anthropicAPI
    let capabilities: ProviderCapabilities = [.streaming]
    let chunks: [String]

    func healthCheck() async -> ProviderHealth { .ready(version: "fake") }
    func cancel(turn: UUID) async {}
    func send(_ request: BrainRequest) -> AsyncThrowingStream<BrainEvent, Error> {
        let items = chunks
        return AsyncThrowingStream { cont in
            for c in items { cont.yield(.textDelta(c)) }
            cont.yield(.done(nil))
            cont.finish()
        }
    }
}

private final class CapturingNDJSONBrain: BrainProvider, @unchecked Sendable {
    let id: ProviderID = .anthropicAPI
    let capabilities: ProviderCapabilities = [.streaming, .images]
    private let lock = NSLock()
    private var responses: [[String]]
    private var requests: [BrainRequest] = []

    init(responses: [[String]]) {
        self.responses = responses
    }

    func healthCheck() async -> ProviderHealth { .ready(version: "capture") }
    func cancel(turn: UUID) async {}
    func send(_ request: BrainRequest) -> AsyncThrowingStream<BrainEvent, Error> {
        let chunks: [String] = lock.withLock {
            requests.append(request)
            return responses.isEmpty ? [] : responses.removeFirst()
        }
        return AsyncThrowingStream { cont in
            for c in chunks { cont.yield(.textDelta(c)) }
            cont.yield(.done(nil))
            cont.finish()
        }
    }

    func capturedRequests() -> [BrainRequest] {
        lock.withLock { requests }
    }
}

@Suite("Visualize Studio native macOS SceneKit CAD & Presenter", .serialized)
struct VisualizeStageAppTests {

    @Test @MainActor func all32EngineAPrimitivesAndAllFinishesBuildValidSceneKitNodes() {
        let softLight = VisualizeCADGeometry.studioSoftboxEnvironment(theme: .light)
        let softDark = VisualizeCADGeometry.studioSoftboxEnvironment(theme: .dark)
        #expect(softLight.width == 256 && softLight.height == 128)
        #expect(softDark.width == 256 && softDark.height == 128)

        for finish in VisualizeFinish.allCases {
            let mat = VisualizeCADGeometry.makeMaterial(tone: .clayMid, finish: finish, opacity: 1.0, theme: .light)
            #expect(mat.diffuse.contents != nil)
        }

        #expect(VisualizePartKind.allCases.count == 32)
        for kind in VisualizePartKind.allCases {
            let spec = VisualizePartSpec(
                id: "test_\(kind.rawValue)",
                kind: kind,
                position: VisualizeVec3(x: 0, y: 0.5, z: 0),
                size: VisualizeVec3(x: 1.6, y: 0.8, z: 1.0),
                radius: 0.4,
                innerRadius: 0.2,
                length: 1.2,
                count: 8,
                // Include consecutive duplicate points to verify NaN-safe tube sweeping
                profile: [
                    VisualizeVec3(x: 0, y: 0, z: 0),
                    VisualizeVec3(x: 0, y: 0, z: 0),
                    VisualizeVec3(x: 1, y: 0.4, z: 0),
                ],
                tone: kind.isVolumetric ? .teal : .clayLight,
                finish: kind.isVolumetric ? .emissive : .brushed
            )
            let node = VisualizeCADGeometry.buildNode(for: spec, theme: .light)
            #expect(node.name == spec.id)
            #expect(!node.childNodes.isEmpty || node.geometry != nil)
            if kind == .loftedShell {
                #expect(node.childNode(withName: "canopy", recursively: true) == nil)
            } else if kind == .carBody {
                #expect(node.childNode(withName: "canopy", recursively: true) != nil)
            }
            if kind.isVolumetric || kind == .combustorRing {
                VisualizeCADGeometry.updateVolumetric(
                    node: node,
                    kind: kind,
                    time: 1.25,
                    intensity: 0.85,
                    fill: 0.7,
                    reducedMotion: false
                )
            }
        }
    }

    @Test @MainActor func scnHostViewMountsFlagshipSceneAndDisposesCleanly() {
        let host = VisualizeSCNHostView(frame: NSRect(x: 0, y: 0, width: 800, height: 520))
        #expect(host.mouseDownCanMoveWindow == false)

        let tesla = VisualizeBuiltinScenes.teslaRoadsterFlight()
        var director = VisualizeDirectorState(scene: tesla, reducedMotion: false)
        let frame = director.evaluate(at: 0.6)

        host.sync(scene: tesla, frame: frame, theme: .light, sceneEpoch: 1, cameraRevision: 1, isPlaying: true, dt: 1.0 / 60.0)
        #expect(host.mountedPartCount == tesla.parts.count)

        // Switching theme and variant reconciles cleanly without leaking stale nodes
        director.selectVariant("suction", byUser: true)
        let suctionFrame = director.evaluate(at: 1.2)
        host.sync(scene: tesla, frame: suctionFrame, theme: .dark, sceneEpoch: 1, cameraRevision: 2, isPlaying: false, dt: 1.0 / 60.0)
        #expect(host.mountedPartCount == tesla.parts.count)

        // Malformed cyclic parent references from LLM JSON must never crash SceneKit
        let cyclic = VisualizeScene(
            header: VisualizeHeader(engine: .engineA, title: "Cyclic Guard"),
            parts: [
                VisualizePartSpec(id: "selfRef", kind: .boxPlate, parent: "selfRef"),
                VisualizePartSpec(id: "cycleA", kind: .boxPlate, parent: "cycleB"),
                VisualizePartSpec(id: "cycleB", kind: .boxPlate, parent: "cycleA"),
            ]
        )
        let cycDirector = VisualizeDirectorState(scene: cyclic)
        host.sync(scene: cyclic, frame: cycDirector.evaluate(at: 0), theme: .light, sceneEpoch: 2, cameraRevision: 0, isPlaying: true, dt: 0)
        #expect(host.mountedPartCount == 3)

        host.dispose()
        #expect(host.mountedPartCount == 0)
        #expect(host.scene == nil)
    }

    /// CI runners report Reduce Motion, where ticks are frozen and a timer advances the steps instead.
    @Test @MainActor func presenterAdvancesStepsOnATimerUnderReduceMotion() async throws {
        let reducedMotionBeforeTest = MotionCenter.shared.reduced
        MotionCenter.shared.testingSetReduced(true)
        defer { MotionCenter.shared.testingSetReduced(reducedMotionBeforeTest) }
        let presenter = VisualizePresenter()
        defer { presenter.close() }

        let instant = await presenter.presentLive(
            topic: "how is a Tesla car able to fly", candidates: [], speaker: nil, speak: false
        )
        #expect(instant.usedBuiltin)
        #expect(presenter.director.stepIndex == 0)

        // Frame ticks must not move anything under Reduce Motion.
        var t = Date(timeIntervalSinceReferenceDate: 1000)
        for _ in 0..<200 {
            presenter.commitTick(at: t)
            t = t.addingTimeInterval(0.05)
        }
        #expect(presenter.director.stepIndex == 0)

        // The discrete timer does, after the step's own duration.
        let deadline = ContinuousClock.now + .seconds(30)
        while presenter.director.stepIndex == 0, ContinuousClock.now < deadline {
            MotionCenter.shared.testingSetReduced(true)
            try await Task.sleep(for: .milliseconds(200))
        }
        #expect(presenter.director.stepIndex == 1)
    }

    @Test @MainActor func presenterStreamsNDJSONFromFakeProviderAndHandlesInstantBuiltins() async {
        // commitTick freezes (dt = 0) when Reduce Motion is on, as on some CI runners, so pin it off.
        let reducedMotionBeforeTest = MotionCenter.shared.reduced
        MotionCenter.shared.testingSetReduced(false)
        defer { MotionCenter.shared.testingSetReduced(reducedMotionBeforeTest) }
        let presenter = VisualizePresenter()
        defer { presenter.close() }

        // 1. Instant flagship builtin resolves immediately even with zero providers
        let instant = await presenter.presentLive(
            topic: "how is a Tesla car able to fly",
            candidates: [],
            speaker: nil,
            speak: false
        )
        #expect(instant.usedBuiltin)
        #expect(instant.engine == .engineA)
        #expect(instant.stepCount == 5)
        #expect(!instant.spoken.isEmpty)
        let epochAfterTesla = presenter.sceneEpoch

        // Verify commitTick advances Step 0 -> Step 1 right on schedule (~6.5 s, not clamped at 0.25 s)
        // Re-pinned after the await above: no suspension between here and the last tick.
        MotionCenter.shared.testingSetReduced(false)
        var t = Date(timeIntervalSinceReferenceDate: 1000)
        presenter.commitTick(at: t)
        for _ in 0..<140 {
            t = t.addingTimeInterval(0.05)
            presenter.commitTick(at: t)
        }
        #expect(presenter.director.stepIndex == 1)

        // 2. Live streaming NDJSON including a final step line WITHOUT trailing newline
        let fake = FakeNDJSONBrain(chunks: [
            #"{"op":"header","engine":"C","title":"Raft Election","subtitle":"Leader heartbeat vs timeout"}"# + "\n",
            #"{"op":"element","id":"n1","kind":"stageNode","label":"Follower","x":100,"y":200,"width":180,"height":90,"badge":"TERM 1"}"# + "\n",
            #"{"op":"element","id":"n2","kind":"stageNode","label":"Leader","x":460,"y":200,"width":180,"height":90,"badge":"VOTE"}"# + "\n",
            #"{"op":"step","id":"s1","label":"01 Split Vote","narration":"When heartbeats stop, a follower increments its term and requests votes."}"# + "\n",
            #"{"op":"step","id":"s2","label":"02 Majority","narration":"A majority quorum elects the new leader cleanly."}"#,
        ])
        let streamed = await presenter.presentLive(
            topic: "explain how Raft consensus election works",
            candidates: [(engine: .anthropicAPI, id: "fake-anthropic", provider: fake)],
            speaker: nil,
            speak: false
        )
        #expect(!streamed.usedBuiltin)
        #expect(streamed.engine == .engineC)
        #expect(streamed.title == "Raft Election")
        #expect(streamed.stepCount == 2)
        #expect(streamed.spoken.contains("quorum"))
        #expect(presenter.sceneEpoch > epochAfterTesla)

        // 3. Screen-share policy and clean stop/close do not throw or retain streaming state
        presenter.applyScreenSharePolicy(visibleInShare: false)
        presenter.stop(hide: true)
        #expect(!presenter.isStreaming)
        #expect(!presenter.isVisible)
    }

    @Test @MainActor func aVisualRequestIsMarkedOnlyForARealScreenOrTabAndARefinementKeepsTheMark() async throws {
        let scene = [
            #"{"op":"header","engine":"C","title":"Sundial","subtitle":"Shadow"}"# + "\n",
            #"{"op":"step","id":"s1","label":"01","narration":"The shadow moves."}"# + "\n",
        ]
        let brain = CapturingNDJSONBrain(responses: [scene, scene, scene])
        let presenter = VisualizePresenter()
        defer { presenter.close() }
        for context in [VisualizeContext(appName: "Xcode", recentExchanges: [.init(user: "u", assistant: "a")]),
                        VisualizeContext(activeTabTitle: "A page")] {
            _ = await presenter.presentLive(
                topic: "how does a sundial tell the hour here",
                candidates: [(engine: .anthropicAPI, id: "capture-anthropic", provider: brain)],
                speaker: nil, speak: false, context: context)
        }
        _ = await presenter.refine(prompt: "now at noon")
        #expect(brain.capturedRequests().map(\.carriesScreenContent) == [false, true, true])
    }

    @Test @MainActor func presenterForwardsContextBypassesBuiltinInspectsPartsAndRefinesActiveScene() async throws {
        let brain = CapturingNDJSONBrain(responses: [
            [
                #"{"op":"header","engine":"C","title":"Swift ArtworkStore LRU","subtitle":"Adapted for Xcode image decoding cache"}"# + "\n",
                #"{"op":"step","id":"s1","label":"01 Lookup","narration":"ArtworkStore checks its hash dictionary before decoding a cover image."}"# + "\n",
                #"{"op":"element","id":"dict","kind":"strip","label":"NSCache Dictionary","detail":"Maps track IDs to decoded CGImage entries in O(1).","x":90,"y":130,"width":380,"height":110,"items":["T1","T2","T3"]}"# + "\n",
            ],
            [
                #"{"op":"header","engine":"C","title":"Swift ArtworkStore Eviction","subtitle":"Memory pressure drop-off"}"# + "\n",
                #"{"op":"step","id":"s1","label":"01 Memory Pressure","narration":"Under memory pressure the tail slot evicts cold artwork immediately."}"# + "\n",
                #"{"op":"element","id":"track","kind":"track","label":"Recency Queue","detail":"Drops tail entries first when RAM ceiling hits.","x":90,"y":300,"width":760,"height":120,"items":["T3","T2","T1"],"evictedLabel":"T0"}"# + "\n",
            ],
        ])

        let presenter = VisualizePresenter()
        defer { presenter.close() }

        // 1. Contextualized signature topic bypasses static LRU builtin and forwards [LIVE CONTEXT] + history + maxTokens 4096
        let ctx = VisualizeContext(
            appName: "Xcode",
            activeTabTitle: "ArtworkStore.swift",
            recentExchanges: [
                VisualizeContext.ExchangeSnippet(user: "Inspect ArtworkStore caching", assistant: "It bounds decoded album art.")
            ],
            screenReferenced: true
        )
        let first = await presenter.presentLive(
            topic: "explain how an LRU cache works",
            candidates: [(engine: .anthropicAPI, id: "capture-anthropic", provider: brain)],
            speaker: nil,
            speak: false,
            context: ctx,
            history: [Exchange(user: "Inspect ArtworkStore caching", assistant: "It bounds decoded album art.")]
        )
        #expect(!first.usedBuiltin)
        #expect(first.title == "Swift ArtworkStore LRU")
        #expect(presenter.contextBadge == "Adapted to tab")

        let req1 = try #require(brain.capturedRequests().first)
        #expect(req1.maxTokens == 4096)
        #expect(req1.transcript.contains("[LIVE CONTEXT]"))
        #expect(req1.transcript.contains("Xcode"))
        #expect(req1.transcript.contains("ArtworkStore.swift"))
        #expect(req1.history.count == 1)
        #expect(presenter.director.scene.elements.first(where: { $0.id == "dict" })?.detail?.contains("O(1)") == true)

        // 2. Inline refinement preserves active scene summary and engine while updating badge to "Refined live"
        let refined = await presenter.refine(prompt: "now show what happens under memory pressure")
        let refinedResult = try #require(refined)
        #expect(!refinedResult.usedBuiltin)
        #expect(refinedResult.engine == .engineC)
        #expect(refinedResult.title == "Swift ArtworkStore Eviction")
        #expect(presenter.contextBadge == "Refined live")

        let req2 = try #require(brain.capturedRequests().dropFirst().first)
        #expect(req2.transcript.contains("FOLLOW-UP REFINEMENT OF ACTIVE VISUALIZATION:"))
        #expect(req2.transcript.contains("Swift ArtworkStore LRU"))
        #expect(req2.transcript.contains("dict (NSCache Dictionary, strip)"))

        // 3. Part selection toggle, close() cleanup, and 3D hitTest child-node + solid-over-volumetric resolution
        presenter.selectPart("copvLeft")
        #expect(presenter.selectedPartID == "copvLeft")
        presenter.selectPart("copvLeft")
        #expect(presenter.selectedPartID == nil)

        presenter.selectPart("copvLeft")
        presenter.showRefineBar = true
        presenter.showTuneDrawer = true
        presenter.close()
        #expect(presenter.selectedPartID == nil)
        #expect(!presenter.showRefineBar)
        #expect(!presenter.showTuneDrawer)
        #expect(presenter.contextBadge == nil)

        let host = VisualizeSCNHostView(frame: NSRect(x: 0, y: 0, width: 640, height: 420))
        defer { host.dispose() }
        let turbofan = VisualizeBuiltinScenes.highBypassTurbofan()
        let dir = VisualizeDirectorState(scene: turbofan)
        host.sync(scene: turbofan, frame: dir.evaluate(at: 0.2), theme: .light, sceneEpoch: 1, cameraRevision: 1, isPlaying: false, dt: 0, selectedPartID: "fan")
        let bypassNode = try #require(host.scene?.rootNode.childNode(withName: "bypassAir", recursively: true))
        let fanRoot = try #require(host.scene?.rootNode.childNode(withName: "fan", recursively: true))
        let nestedFanChild = fanRoot.childNodes.first ?? fanRoot
        #expect(host.partID(forHitNode: nestedFanChild) == "fan")
        #expect(host.partID(forHitNode: host.scene?.rootNode) == nil)
        // Translucent volumetric airEnvelope listed first must not block clicking the solid titanium fan inside it
        #expect(host.preferredPartID(forHitNodes: [bypassNode, nestedFanChild]) == "fan")
        // Volumetric envelope remains selectable when nothing solid lies behind it
        #expect(host.preferredPartID(forHitNodes: [bypassNode]) == "bypassAir")
    }

    @Test @MainActor func emptySpaceAroundTheModelIsDraggableAndTheModelIsNot() {
        let host = VisualizeSCNHostView(frame: NSRect(x: 0, y: 0, width: 640, height: 420))
        defer { host.dispose() }
        let turbofan = VisualizeBuiltinScenes.highBypassTurbofan()
        let director = VisualizeDirectorState(scene: turbofan)
        host.sync(scene: turbofan, frame: director.evaluate(at: 0.2), theme: .light, sceneEpoch: 1, cameraRevision: 1, isPlaying: false, dt: 0)
        // A corner of the stage is background: a left drag there moves the window.
        #expect(host.isEmptyStageSpace(at: NSPoint(x: 4, y: 4)))
        #expect(host.leftDragAction(at: NSPoint(x: 4, y: 4), modifiers: []) == .moveWindow)
        // The centre of the stage is the engine: a left drag there orbits.
        #expect(!host.isEmptyStageSpace(at: NSPoint(x: 320, y: 210)))
        #expect(host.leftDragAction(at: NSPoint(x: 320, y: 210), modifiers: []) == .orbit)
        // Option-drag moves the window even over the model.
        #expect(host.leftDragAction(at: NSPoint(x: 320, y: 210), modifiers: [.option]) == .moveWindow)
        // AppKit's background dragging stays off; the view decides per click.
        #expect(host.mouseDownCanMoveWindow == false)
    }
}
