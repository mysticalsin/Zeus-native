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

@Suite("Visualize Studio native macOS SceneKit CAD & Presenter")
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

    @Test @MainActor func presenterStreamsNDJSONFromFakeProviderAndHandlesInstantBuiltins() async {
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
}
