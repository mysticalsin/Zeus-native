import AppKit
import Foundation
import Testing
import ZeusCore
@testable import Zeus

/// Native own-process proof suite for HeyClicky on-screen drawing, guided walkthroughs,
/// confirmation cards, stale window moves, password field refusal, barge-in freeze,
/// Screen Recording denial/revocation, microphone PTT level wiring, and single finish chime.
/// Uses synthetic captures, AX probes, speech, and playback; zero real OS consent or hardware.
@MainActor
@Suite("HeyClicky and voice finish proofs", .serialized)
struct HeyClickyProofTests {
    @MainActor
    private final class SyntheticMedia: ExplanationMediaPlaying {
        let duration: Double
        var currentTime = 0.0
        var rate: Float = 1
        var isPlaying = false
        var onFinish: ((Bool) -> Void)?
        var stops = 0

        init(duration: Double = 0.2) {
            self.duration = duration
        }

        func play() -> Bool {
            isPlaying = true
            return true
        }

        func pause() {
            isPlaying = false
        }

        func stop() {
            isPlaying = false
            stops += 1
        }
    }

    @MainActor
    private final class SyntheticSpeech: SpeechOutputProvider {
        let duration: Double
        private(set) var renderedTexts: [String] = []

        init(duration: Double = 0.2) {
            self.duration = duration
        }

        func render(_ request: ExplanationSpeechRequest) async throws -> ExplanationPreparedAudio {
            renderedTexts.append(request.speech.text)
            let pcm = Data(count: Int(24_000 * duration) * 2)
            return try await PointingPCM.prepare(request, pcm16: pcm, sampleRate: 24_000)
        }
    }

    @MainActor
    private final class CustomPointingProvider: ExplanationModelProviding {
        var requests: [ExplanationModelRequest] = []
        var scriptBuilder: (@MainActor (ExplanationModelRequest, PointingContext) -> String)?

        func respond(_ request: ExplanationModelRequest,
                     receive: @escaping @MainActor (ExplanationEvent) async throws -> Void) async throws {
            requests.append(request)
            guard let context = request.pointing else { throw ExplanationProviderError.invalidRequest }
            var stream = try ExplanationEventStream(
                sessionID: request.scene.sessionID,
                turnID: request.turnID,
                sceneID: request.scene.sceneID,
                baseRevision: request.scene.revision,
                profile: .v2(candidateIDs: context.candidateIDs)
            )
            let payload: String
            if let scriptBuilder {
                payload = scriptBuilder(request, context)
            } else {
                let ids = "\"sessionID\":\"\(request.scene.sessionID)\",\"turnID\":\"\(request.turnID)\",\"sceneID\":\"\(request.scene.sceneID)\""
                let rev = request.scene.revision
                payload = "{\"version\":2,\(ids),\"sequence\":0,\"baseRevision\":\(rev),\"revision\":\(rev + 1),\"beatID\":\"b0\",\"speech\":{\"chunkID\":\"c0\",\"text\":\"That is the Export button.\"},\"cues\":[],\"isFinal\":true}\n"
            }
            let events = try stream.append(Data(payload.utf8))
            for event in events {
                try await receive(event)
            }
            try stream.finish()
        }
    }

    @MainActor
    private final class SyntheticMicPermissions: ExplanationInputPermissions {
        func microphone() async -> Bool { true }
        func speechRecognition() async -> Bool { true }
    }

    @MainActor
    private final class SyntheticMicCapture: ExplanationInputCapturing {
        var onPartial: ((UInt64, String) -> Void)?
        var onLevel: ((UInt64, Double) -> Void)?
        var onFailure: ((UInt64, SpeechInput.CaptureFailure) -> Void)?
        private(set) var lastGeneration: UInt64 = 0
        var transcript = "what is this"

        func start(generation: UInt64, appleRecognition: Bool, deviceUID: String?, locale: String?, hints: [String]) throws {
            lastGeneration = generation
        }

        func stop() async -> String { transcript }
        func takeSamples() -> [Float] { [] }
        func cancel() {}
    }

    @MainActor
    private final class SilentLineSpeaker: LineSpeaking {
        var isSpeaking = false
        var engineDescription: String { "synthetic" }
        func stop() {}
        func speak(_ text: String, onStart: (@MainActor () -> Void)?) { onStart?() }
    }

    @MainActor
    private final class SilentVisualPresenter: TalkVisualPresenting {
        func begin(_ draw: TalkDraw, shot: ScreenShot, token: UUID) -> Bool { true }
        func reveal(sentence: Int, token: UUID) {}
        func answerFinished(token: UUID) {}
        func clear() {}
    }

    private static let mainDisplay = PointingDisplay(
        id: 1,
        frame: CGRect(x: 0, y: 0, width: 1440, height: 900),
        scale: 2
    )

    private func makeScreenContext(
        permission: @escaping () -> Bool,
        display: PointingDisplay = HeyClickyProofTests.mainDisplay,
        monotonicNow: @escaping () -> TimeInterval = { 10 }
    ) -> ExplanationScreenContext {
        let identity = ExplanationScreenIdentity(
            displayID: display.id,
            frame: display.frame,
            backingScale: display.scale,
            nativePixels: CGSize(width: display.frame.width * display.scale, height: display.frame.height * display.scale),
            foregroundPID: 4242,
            windows: []
        )
        return ExplanationScreenContext(services: ExplanationScreenServices(
            hasPermission: permission,
            identity: { id in
                guard id == display.id else { throw ExplanationScreenContextFailure.unavailable }
                return identity
            },
            capture: { _ in
                ExplanationScreenServices.Image(
                    jpeg: Data([0xFF, 0xD8, 0xFF, 0xD9]),
                    width: Int(display.frame.width),
                    height: Int(display.frame.height)
                )
            },
            monotonicNow: monotonicNow,
            observeChanges: { _ in ExplanationScreenObservation {} },
            observeTime: { _ in ExplanationScreenObservation {} }
        ))
    }

    private func drain(_ seconds: TimeInterval = 0.05) {
        RunLoop.current.run(until: Date(timeIntervalSinceNow: seconds))
    }

    private func settle(_ condition: () -> Bool) async {
        drain()
        for _ in 0..<240 where !condition() {
            try? await Task.sleep(for: .milliseconds(5))
            drain(0.002)
        }
    }

    @Test func allSevenCaptureShapesRenderOnNonKeyPassThroughOverlayAndReduceMotionKeepsArrowsStatic() throws {
        let display = try ExplanationDisplayContext(
            displayID: 1,
            frame: .init(x: 0, y: 0, width: 1440, height: 900),
            backingScale: 2
        )
        let geometry = try ExplanationCaptureGeometry(
            display: display,
            fullImageSize: .init(width: 2880, height: 1800),
            crop: .init(x: 0, y: 0, width: 2880, height: 1800),
            imageSize: .init(width: 1440, height: 900)
        )
        let capture = ExplanationCaptureContext(geometry: geometry, currentDisplay: display)
        let captureID = geometry.captureID

        let objects: [ExplanationObject] = [
            ExplanationObject(
                id: "s-ring", space: .capture, captureID: captureID,
                geometry: .init(kind: .ring, radius: 28),
                transform: .init(position: .init(x: 200, y: 140)),
                style: .init(fill: .clear, stroke: .orange, lineWidth: 3),
                accessibleDescription: "Orange ring"
            ),
            ExplanationObject(
                id: "s-label", space: .capture, captureID: captureID,
                geometry: .init(kind: .label),
                transform: .init(position: .init(x: 260, y: 140)),
                text: "Share",
                accessibleDescription: "Share label"
            ),
            ExplanationObject(
                id: "s-badge", space: .capture, captureID: captureID,
                geometry: .init(kind: .badge, radius: 14),
                transform: .init(position: .init(x: 160, y: 100)),
                text: "1",
                accessibleDescription: "Step one badge"
            ),
            ExplanationObject(
                id: "s-arrow", space: .capture, captureID: captureID,
                geometry: .init(kind: .arrow, points: [.init(x: 120, y: 200), .init(x: 260, y: 240)]),
                style: .init(fill: .clear, stroke: .orange, lineWidth: 3, dashed: true),
                accessibleDescription: "Flow arrow",
                reveal: 0.4
            ),
            ExplanationObject(
                id: "s-underline", space: .capture, captureID: captureID,
                geometry: .init(kind: .underline, points: [.init(x: 320, y: 220), .init(x: 440, y: 220)]),
                style: .init(fill: .clear, stroke: .blue, lineWidth: 3),
                accessibleDescription: "Export underline"
            ),
            ExplanationObject(
                id: "s-highlight", space: .capture, captureID: captureID,
                geometry: .init(kind: .highlight, size: .init(x: 160, y: 36)),
                transform: .init(position: .init(x: 320, y: 260)),
                style: .init(fill: .orange, stroke: .orange, lineWidth: 1, opacity: 0.35),
                accessibleDescription: "Export highlight"
            ),
            ExplanationObject(
                id: "s-card", space: .capture, captureID: captureID,
                geometry: .init(kind: .card, size: .init(x: 200, y: 64)),
                transform: .init(position: .init(x: 540, y: 160)),
                text: "Send as PDF",
                accessibleDescription: "Instruction card"
            ),
        ]
        let scene = ExplanationScene(
            sessionID: UUID(),
            sceneID: UUID(),
            canvasSize: .init(width: 1440, height: 900),
            captureID: captureID,
            objects: Dictionary(uniqueKeysWithValues: objects.map { ($0.id, $0) })
        )
        try ExplanationSceneReducer.validate(scene, registry: .empty)

        let liveLayout = ExplanationCanvasLayout(
            scene: scene,
            size: CGSize(width: 1440, height: 900),
            captureContext: capture,
            reduceMotion: false
        )
        let reducedLayout = ExplanationCanvasLayout(
            scene: scene,
            size: CGSize(width: 1440, height: 900),
            captureContext: capture,
            reduceMotion: true
        )
        #expect(liveLayout.isValid)
        #expect(liveLayout.items.count == 7)
        #expect(!liveLayout.reduceMotion)
        #expect(reducedLayout.isValid)
        #expect(reducedLayout.items.count == 7)
        #expect(reducedLayout.reduceMotion)

        let overlay = ExplanationOverlay()
        defer { overlay.hide() }
        let presented = overlay.present(scene: scene, capture: capture, reduceMotion: true)
        #expect(presented)
        #expect(!overlay.ownedWindows.isEmpty)
        for window in overlay.ownedWindows {
            #expect(!window.canBecomeKey && !window.canBecomeMain)
            #expect(window.ignoresMouseEvents)
            #expect(window.sharingType == .none)
        }
    }

    @Test func finderShareWhatIsThisDrawsOrangeRingWithinTwoPointsAndSpeaks() async throws {
        let provider = CustomPointingProvider()
        provider.scriptBuilder = { request, context in
            let ids = "\"sessionID\":\"\(request.scene.sessionID)\",\"turnID\":\"\(request.turnID)\",\"sceneID\":\"\(request.scene.sceneID)\""
            let rev = request.scene.revision
            let capture = context.captureID?.uuidString ?? ""
            let target = context.candidates.first(where: { $0.label == "Share" })?.id ?? "t0"
            let ring = "{\"op\":\"create\",\"object\":{\"id\":\"ring-share\",\"space\":\"capture\",\"captureID\":\"\(capture)\",\"targetID\":\"\(target)\",\"geometry\":{\"kind\":\"ring\",\"radius\":24},\"style\":{\"fill\":\"clear\",\"stroke\":\"orange\",\"lineWidth\":3,\"opacity\":1,\"dashed\":false,\"material\":\"matte\"},\"accessibleDescription\":\"Orange ring on Finder Share\"}}"
            let label = "{\"op\":\"create\",\"object\":{\"id\":\"label-share\",\"space\":\"capture\",\"captureID\":\"\(capture)\",\"targetID\":\"\(target)\",\"geometry\":{\"kind\":\"label\"},\"text\":\"Share\",\"accessibleDescription\":\"Share label\"}}"
            return "{\"version\":2,\(ids),\"sequence\":0,\"baseRevision\":\(rev),\"revision\":\(rev + 1),\"beatID\":\"b0\",\"speech\":{\"chunkID\":\"b0-s\",\"text\":\"That is the Share button.\"},\"cues\":[{\"id\":\"c0\",\"anchor\":{\"kind\":\"start\"},\"operations\":[\(ring),\(label)]}],\"isFinal\":true}\n"
        }

        let speech = SyntheticSpeech()
        var mediaList: [SyntheticMedia] = []
        let player = ExplanationAudioPlayer(factory: { _ in
            let media = SyntheticMedia(duration: 0.2)
            mediaList.append(media)
            return media
        })
        let screenContext = makeScreenContext(permission: { true })
        let explanation = ExplanationController(
            provider: provider,
            speechProvider: speech,
            player: player,
            microphone: ExplanationMicrophone(acquire: {}, release: {}),
            screenContext: screenContext,
            acquireAudio: {},
            releaseAudio: {}
        )

        // Finder Share control in Quartz top-left coordinates: center (342, 134) -> AppKit (342, 766).
        let shareAX = CGRect(x: 320, y: 120, width: 44, height: 28)
        let shareAppKitCenter = CGPoint(x: 342, y: 900 - 134)
        var services = PointingController.Services()
        services.now = { 10 }
        services.mouseLocation = { shareAppKitCenter }
        services.displays = { [HeyClickyProofTests.mainDisplay] }
        services.hasScreenPermission = { true }
        services.frontmostBundleID = { "com.apple.finder" }
        services.probe = { _ in
            PointingRawTarget(role: "AXButton", subrole: nil, label: "Share", axFrame: shareAX, isSecure: false)
        }
        services.focusedInput = { nil }
        services.enabled = { true }
        services.sendScreenshot = { true }
        services.drawWhileHeld = { false }
        services.log = { _ in }

        var flights: [(point: CGPoint, label: String)] = []
        let marker = PointingController.Marker(
            listen: {},
            think: {},
            idle: {},
            flight: { point, label in
                flights.append((point, label))
                return true
            }
        )
        let controller = PointingController(
            explanation: explanation,
            services: services,
            marker: marker,
            prepare: { [.zeusSetup] }
        )
        defer { controller.stop() }

        controller.submitText("what is this")
        await settle { !flights.isEmpty && !speech.renderedTexts.isEmpty }

        let flight = try #require(flights.first)
        let ring = try #require(explanation.scene?.objects["ring-share"])
        #expect(ring.style.stroke == .orange)
        let dx = abs(flight.point.x - shareAppKitCenter.x)
        let dy = abs(flight.point.y - shareAppKitCenter.y)
        #expect(hypot(dx, dy) <= 2.0, "ring landed \(hypot(dx, dy)) pt from Finder Share")
        #expect(speech.renderedTexts.first?.contains("Share") == true)

        mediaList.forEach { $0.onFinish?(true) }
        controller.stop()
        drain()
        #expect(controller.leaks.isEmpty)
    }

    @Test func previewSendAsPdfMultiBeatGuideAdvancesOnlyOnTargetClickAndDecliningCardLeavesClipboardUnchanged() async throws {
        let provider = CustomPointingProvider()
        let screenContext = makeScreenContext(permission: { true })
        let explanation = ExplanationController(
            provider: provider,
            speechProvider: SyntheticSpeech(),
            player: ExplanationAudioPlayer(factory: { _ in SyntheticMedia() }),
            microphone: ExplanationMicrophone(acquire: {}, release: {}),
            screenContext: screenContext,
            acquireAudio: {},
            releaseAudio: {}
        )

        var services = PointingController.Services()
        services.now = { 10 }
        services.mouseLocation = { CGPoint(x: 200, y: 780) }
        services.displays = { [HeyClickyProofTests.mainDisplay] }
        services.hasScreenPermission = { true }
        services.frontmostBundleID = { "com.apple.Preview" }
        services.probe = { _ in nil }
        services.focusedInput = { nil }
        services.enabled = { true }
        services.sendScreenshot = { false }
        services.drawWhileHeld = { false }
        services.log = { _ in }

        var flights: [(CGPoint, String)] = []
        let inputs = PointingController.Inputs(begin: { UUID() }, finish: { _ in }, cancel: { _ in })
        let marker = PointingController.Marker(
            listen: {},
            think: {},
            idle: {},
            flight: { point, label in
                flights.append((point, label))
                return true
            }
        )
        let controller = PointingController(
            explanation: explanation,
            services: services,
            inputs: inputs,
            marker: marker,
            prepare: { [.zeusSetup] }
        )
        defer { controller.stop() }

        // Drive a hold-and-release so PointingController captures and reaches .processing before revealing beats.
        controller.handle(.began)
        controller.handle(.ended)
        await settle {
            controller.state == .processing
                && controller.metrics.turns == 1
                && screenContext.annotationContext != nil
                && !screenContext.isCapturing
        }
        let capture = try #require(screenContext.annotationContext)
        let captureID = capture.geometry.captureID

        // Beat 0: ring Share at image (200, 120) -> AppKit (200, 780).
        let shareRing = ExplanationObject(
            id: "a-ring-share", space: .capture, captureID: captureID,
            geometry: .init(kind: .ring, radius: 24),
            transform: .init(position: .init(x: 200, y: 120)),
            style: .init(fill: .clear, stroke: .orange, lineWidth: 3),
            text: "Share",
            accessibleDescription: "Ring on Share"
        )
        let beat0 = ExplanationScene(
            sessionID: UUID(), sceneID: UUID(),
            canvasSize: .init(width: 1440, height: 900), captureID: captureID,
            objects: [shareRing.id: shareRing]
        )
        controller.revealSceneForTest(beat0)
        #expect(controller.state == .guiding)
        #expect(controller.activeGuidePlanForTest?.steps.count == 1)

        // Beat 1: dashed ring + badge "1" on File at image (60, 20) -> AppKit (60, 880).
        let fileRing = ExplanationObject(
            id: "b-ring-file", space: .capture, captureID: captureID,
            geometry: .init(kind: .ring, radius: 24),
            transform: .init(position: .init(x: 60, y: 20)),
            style: .init(fill: .clear, stroke: .orange, lineWidth: 3, dashed: true),
            text: "File",
            accessibleDescription: "Dashed ring on File"
        )
        let fileBadge = ExplanationObject(
            id: "c-badge-1", space: .capture, captureID: captureID,
            geometry: .init(kind: .badge, radius: 12),
            transform: .init(position: .init(x: 84, y: 20)),
            text: "1",
            accessibleDescription: "Step 1 badge"
        )
        let beat1 = ExplanationScene(
            sessionID: beat0.sessionID, sceneID: beat0.sceneID,
            canvasSize: .init(width: 1440, height: 900), captureID: captureID,
            objects: [shareRing.id: shareRing, fileRing.id: fileRing, fileBadge.id: fileBadge]
        )
        controller.revealSceneForTest(beat1)
        #expect(controller.activeGuidePlanForTest?.steps.count == 2)

        // Returning the bolt home must keep multi-step guiding alive.
        controller.guideReturnedHome()
        #expect(controller.state == .guiding)

        // Clicking elsewhere does nothing.
        let missHandled = controller.guideClick(at: CGPoint(x: 900, y: 500))
        #expect(missHandled)
        #expect(controller.activeGuidePlanForTest?.index == 0)

        // Clicking Share advances one beat to File.
        let step0Handled = controller.guideClick(at: CGPoint(x: 200, y: 780))
        #expect(step0Handled)
        #expect(controller.activeGuidePlanForTest?.index == 1)
        #expect(flights.last?.1 == "File")

        // Clicking File finishes the guide.
        let step1Handled = controller.guideClick(at: CGPoint(x: 60, y: 880))
        #expect(step1Handled)
        #expect(controller.state == .idle)

        // Clipboard confirmation card declined leaves NSPasteboard unchanged.
        let pasteboard = NSPasteboard.general
        let priorClipboard = pasteboard.string(forType: .string)
        let sentinel = "zeus-clipboard-sentinel-\(UUID().uuidString)"
        pasteboard.clearContents()
        pasteboard.setString(sentinel, forType: .string)
        defer {
            pasteboard.clearContents()
            if let priorClipboard { pasteboard.setString(priorClipboard, forType: .string) }
        }

        controller.handleLiveProposalsForTest([
            PointingProposalDraft(
                id: "copy-pdf-step",
                kind: "action",
                tool: "clipboardWrite",
                targetID: nil,
                arguments: ["text": "Export as PDF should not be copied on decline"],
                summary: "Copy PDF export steps to clipboard"
            ),
        ])
        #expect(controller.confirmationCard.activeCardID == "copy-pdf-step")
        for window in controller.confirmationCard.ownedWindows {
            #expect(!window.canBecomeKey && !window.canBecomeMain)
            #expect(window.sharingType == .none)
        }
        controller.declineConfirmationForTest("copy-pdf-step")
        controller.confirmationCard.hide()
        #expect(pasteboard.string(forType: .string) == sentinel)
    }

    @Test func movingWindowHidesMarksAndSaysWindowMoved() async throws {
        #expect(PointingStaleTarget.Event.observedNotifications.contains("AXWindowMoved"))
        #expect(PointingStaleTarget.Event.observedNotifications.contains("AXWindowResized"))

        let screenContext = makeScreenContext(permission: { true })
        let explanation = ExplanationController(
            provider: CustomPointingProvider(),
            speechProvider: SyntheticSpeech(),
            player: ExplanationAudioPlayer(factory: { _ in SyntheticMedia() }),
            microphone: ExplanationMicrophone(acquire: {}, release: {}),
            screenContext: screenContext,
            acquireAudio: {},
            releaseAudio: {}
        )

        var services = PointingController.Services()
        services.now = { 10 }
        services.displays = { [HeyClickyProofTests.mainDisplay] }
        services.hasScreenPermission = { true }
        services.probe = { _ in
            PointingRawTarget(role: "AXButton", subrole: nil, label: "Share", axFrame: CGRect(x: 360, y: 150, width: 80, height: 32), isSecure: false)
        }
        services.log = { _ in }

        let controller = PointingController(
            explanation: explanation,
            services: services,
            marker: .init(listen: {}, think: {}, idle: {}, flight: { _, _ in true }),
            prepare: { [.zeusSetup] }
        )
        defer { controller.stop() }

        var spoken: [String] = []
        controller.say = { spoken.append($0) }

        _ = try await screenContext.captureSelectedDisplay(Self.mainDisplay.id, lease: .renewing(max: 120))
        #expect(screenContext.annotationContext != nil)

        controller.armStaleTargetForTest(
            axFrame: CGRect(x: 200, y: 150, width: 80, height: 32),
            quartzPoint: CGPoint(x: 240, y: 166)
        )
        let movedEvent = try #require(PointingStaleTarget.Event(axNotification: "AXWindowMoved"))
        controller.targetEvent(movedEvent)

        #expect(screenContext.annotationContext == nil)
        await settle { !spoken.isEmpty }
        #expect(spoken.first == "The window moved. Hold the keys and ask again.")
    }

    @Test func passwordFieldRefusedOutLoudWithoutDrawingOrSending() async {
        let provider = CustomPointingProvider()
        let screenContext = makeScreenContext(permission: { true })
        let explanation = ExplanationController(
            provider: provider,
            speechProvider: SyntheticSpeech(),
            player: ExplanationAudioPlayer(factory: { _ in SyntheticMedia() }),
            microphone: ExplanationMicrophone(acquire: {}, release: {}),
            screenContext: screenContext,
            acquireAudio: {},
            releaseAudio: {}
        )

        var services = PointingController.Services()
        services.now = { 10 }
        services.mouseLocation = { CGPoint(x: 340, y: 500) }
        services.displays = { [HeyClickyProofTests.mainDisplay] }
        services.hasScreenPermission = { true }
        services.probe = { _ in
            PointingRawTarget(
                role: "AXTextField",
                subrole: "AXSecureTextField",
                label: nil,
                axFrame: CGRect(x: 300, y: 380, width: 220, height: 28),
                isSecure: true
            )
        }
        services.focusedInput = { nil }
        services.enabled = { true }
        services.sendScreenshot = { true }
        services.drawWhileHeld = { false }
        services.log = { _ in }

        let controller = PointingController(
            explanation: explanation,
            services: services,
            marker: .init(listen: {}, think: {}, idle: {}, flight: { _, _ in true }),
            prepare: { [.zeusSetup] }
        )
        defer { controller.stop() }

        var spoken: [String] = []
        controller.say = { spoken.append($0) }

        controller.submitText("what is this")
        await settle { !spoken.isEmpty }

        #expect(provider.requests.isEmpty)
        #expect(spoken.first?.lowercased().contains("password") == true)
        #expect(!explanation.overlayVisible)
        #expect(controller.state == .idle)
        #expect(controller.leaks.isEmpty)
    }

    @Test func bargeInDuringSpeechStopsSpeechAndFreezesDrawingOnThatFrame() async throws {
        let provider = CustomPointingProvider()
        provider.scriptBuilder = { request, context in
            let ids = "\"sessionID\":\"\(request.scene.sessionID)\",\"turnID\":\"\(request.turnID)\",\"sceneID\":\"\(request.scene.sceneID)\""
            let rev = request.scene.revision
            let capture = context.captureID?.uuidString ?? ""
            let target = context.candidates.first?.id ?? "t0"
            let ring = "{\"op\":\"create\",\"object\":{\"id\":\"ring-barge\",\"space\":\"capture\",\"captureID\":\"\(capture)\",\"targetID\":\"\(target)\",\"geometry\":{\"kind\":\"ring\",\"radius\":24},\"style\":{\"fill\":\"clear\",\"stroke\":\"orange\",\"lineWidth\":3,\"opacity\":1,\"dashed\":false,\"material\":\"matte\"},\"accessibleDescription\":\"Frozen ring\"}}"
            return "{\"version\":2,\(ids),\"sequence\":0,\"baseRevision\":\(rev),\"revision\":\(rev + 1),\"beatID\":\"b0\",\"speech\":{\"chunkID\":\"b0-s\",\"text\":\"Hold still while I explain this button.\"},\"cues\":[{\"id\":\"c0\",\"anchor\":{\"kind\":\"start\"},\"operations\":[\(ring)]}],\"isFinal\":true}\n"
        }

        var mediaList: [SyntheticMedia] = []
        let player = ExplanationAudioPlayer(factory: { _ in
            let media = SyntheticMedia(duration: 2.0)
            mediaList.append(media)
            return media
        })
        let screenContext = makeScreenContext(permission: { true })
        let explanation = ExplanationController(
            provider: provider,
            speechProvider: SyntheticSpeech(duration: 2.0),
            player: player,
            microphone: ExplanationMicrophone(acquire: {}, release: {}),
            screenContext: screenContext,
            acquireAudio: {},
            releaseAudio: {}
        )

        var services = PointingController.Services()
        services.now = { 10 }
        services.mouseLocation = { CGPoint(x: 342, y: 766) }
        services.displays = { [HeyClickyProofTests.mainDisplay] }
        services.hasScreenPermission = { true }
        services.probe = { _ in
            PointingRawTarget(role: "AXButton", subrole: nil, label: "Share", axFrame: CGRect(x: 320, y: 120, width: 44, height: 28), isSecure: false)
        }
        services.focusedInput = { nil }
        services.enabled = { true }
        services.sendScreenshot = { true }
        services.drawWhileHeld = { false }
        services.log = { _ in }

        let inputs = PointingController.Inputs(begin: { UUID() }, finish: { _ in }, cancel: { _ in })
        let controller = PointingController(
            explanation: explanation,
            services: services,
            inputs: inputs,
            marker: .init(listen: {}, think: {}, idle: {}, flight: { _, _ in true }),
            prepare: { [.zeusSetup] }
        )
        defer { controller.stop() }

        controller.submitText("what is this")
        await settle { explanation.phase == .speaking && explanation.scene?.objects["ring-barge"] != nil }

        #expect(explanation.phase == .speaking)
        #expect(explanation.overlayVisible)
        let activeMedia = try #require(mediaList.first)

        // Pressing the pointing keys again during speech stops speech and freezes the drawing on that frame.
        controller.handle(.began)
        #expect(controller.state == .listening)
        await settle { explanation.phase == .idle && activeMedia.stops >= 1 }

        // While the hold settles, the 30 Hz pointer sampler may record the first ink point and
        // advance `.listening` to `.drawing`; either state confirms the barge-in hold stays active.
        #expect(controller.state == .listening || controller.state == .drawing)
        #expect(explanation.phase == .idle)
        #expect(activeMedia.stops >= 1)
        #expect(explanation.scene?.objects["ring-barge"] != nil)
        #expect(explanation.overlayVisible)

        controller.stop()
        drain()
        #expect(!explanation.overlayVisible)
    }

    @Test func screenRecordingDeniedContinuesFromAXTreeWithNoticeAndRevocationHidesMarks() async throws {
        let provider = CustomPointingProvider()
        var granted = false
        var now: TimeInterval = 10
        let screenContext = makeScreenContext(permission: { granted }, monotonicNow: { now })
        let explanation = ExplanationController(
            provider: provider,
            speechProvider: SyntheticSpeech(),
            player: ExplanationAudioPlayer(factory: { _ in SyntheticMedia() }),
            microphone: ExplanationMicrophone(acquire: {}, release: {}),
            screenContext: screenContext,
            acquireAudio: {},
            releaseAudio: {}
        )

        var services = PointingController.Services()
        services.now = { now }
        services.mouseLocation = { CGPoint(x: 340, y: 760) }
        services.displays = { [HeyClickyProofTests.mainDisplay] }
        services.hasScreenPermission = { granted }
        services.probe = { _ in
            PointingRawTarget(role: "AXButton", subrole: nil, label: "Export", axFrame: CGRect(x: 300, y: 120, width: 80, height: 28), isSecure: false)
        }
        services.focusedInput = { nil }
        services.enabled = { true }
        services.sendScreenshot = { true }
        services.drawWhileHeld = { false }
        services.log = { _ in }

        let controller = PointingController(
            explanation: explanation,
            services: services,
            marker: .init(listen: {}, think: {}, idle: {}, flight: { _, _ in true }),
            prepare: { [.zeusSetup] }
        )
        defer { controller.stop() }

        var notices: [PointingNotice] = []
        controller.onNotice = { notices.append($0) }

        controller.submitText("what is this")
        await settle { !provider.requests.isEmpty }

        let req = try #require(provider.requests.first)
        #expect(req.snapshot == nil)
        #expect(req.pointing?.candidates.contains(where: { $0.label == "Export" }) == true)
        #expect(notices.contains(where: {
            if case .permission(_, let pane) = $0 { return pane == "Privacy_ScreenCapture" }
            return false
        }))

        // Mid-session Screen Recording revocation drops the capture lease and hides marks.
        granted = true
        _ = try await screenContext.captureSelectedDisplay(Self.mainDisplay.id, lease: .renewing(max: 120))
        #expect(screenContext.annotationContext != nil)
        granted = false
        now += 0.5
        screenContext.recheckLease()
        #expect(screenContext.annotationContext == nil)
        #expect(screenContext.invalidation == .permissionLost)
    }

    @Test func microphonePublishesLevelsForPTTIndicatorAndReduceMotionKeepsPointerMarkerStatic() async throws {
        #expect(PointingKeyGesture.maxHold == 95)
        let capture = SyntheticMicCapture()
        let mic = ExplanationMicrophone(
            permissions: SyntheticMicPermissions(),
            capture: capture,
            acquire: {},
            release: {}
        )
        var levels: [Double] = []
        mic.onLevelChanged = { levels.append($0) }

        try await mic.start(selection: .appleOnDevice)
        capture.onLevel?(capture.lastGeneration, 0.72)
        capture.onLevel?(capture.lastGeneration, 1.8)
        #expect(levels == [0.72, 1.0])
        mic.cancel()
        #expect(levels.last == 0.0)

        var ptt = PTTIndicatorModel()
        _ = ptt.advance(PTTIndicatorInput(held: true, listening: true, level: 0.65, failed: false), now: 1.0, reduceMotion: false)
        let activeFrame = ptt.frame(at: 1.08, reduceMotion: false)
        #expect(activeFrame.barOpacity > 0 && activeFrame.orbOpacity > 0)
        #expect(!ptt.needsClock(at: 1.08, reduceMotion: true))

        let reducedVariant = PointingInkVariant.resolve(reduceMotion: true, reduceTransparency: false)
        let liveVariant = PointingInkVariant.resolve(reduceMotion: false, reduceTransparency: false)
        #expect(reducedVariant.marker.motion == .still)
        #expect(liveVariant.marker.motion != .still)
    }

    @Test func voiceTurnFinishChimePlaysOnceAndStaysSilentOnDuplicateCancelOrStaleReply() {
        let turn = VoiceTurnController(
            buddy: BuddyController(),
            notch: NotchController(),
            brain: ClaudeCLIProvider(),
            speaker: SilentLineSpeaker(),
            presenter: SilentVisualPresenter(),
            drawConsent: { false },
            seeScreen: { false },
            screenPermission: { false }
        )
        turn.seams = .silent()
        var chimes = 0
        turn.onFinishChimePlayed = { chimes += 1 }

        let replyA = UUID()
        turn.beginFinishChimeForTest(replyA)
        turn.scheduleFinishChimeForTest(for: replyA, speak: false)
        turn.scheduleFinishChimeForTest(for: replyA, speak: false)
        #expect(chimes == 1)

        let replyB = UUID()
        turn.beginFinishChimeForTest(replyB)
        turn.cancelFinishChimeForTest()
        turn.scheduleFinishChimeForTest(for: replyB, speak: false)
        #expect(chimes == 1)

        let replyC = UUID()
        let replyD = UUID()
        turn.beginFinishChimeForTest(replyC)
        turn.beginFinishChimeForTest(replyD)
        turn.scheduleFinishChimeForTest(for: replyC, speak: false)
        #expect(chimes == 1)
        turn.scheduleFinishChimeForTest(for: replyD, speak: false)
        #expect(chimes == 2)
    }
}
