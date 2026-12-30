import AppKit
import Foundation
import SceneKit
import SwiftUI
import Testing
@testable import Zeus
@testable import ZeusCore

// MARK: - Fakes (no audio, no network, no permission prompts)

/// A virtual clock. Sleepers wake in time order when a test calls `run`, so a whole lesson runs in
/// milliseconds and every timestamp is exact.
@MainActor
private final class FakeLessonClock: VisualizeLessonClock {
    private(set) var now: TimeInterval = 0
    private var sleepers: [(wake: TimeInterval, order: Int, continuation: CheckedContinuation<Void, Never>)] = []
    private var counter = 0

    func sleep(for seconds: TimeInterval) async {
        let wake = now + max(0, seconds)
        counter += 1
        let order = counter
        await withCheckedContinuation { continuation in
            sleepers.append((wake, order, continuation))
        }
    }

    private func settle() async {
        for _ in 0..<40 { await Task.yield() }
    }

    /// Advances virtual time, waking sleepers in order, until `condition` holds.
    @discardableResult
    func run(until condition: () -> Bool, maxVirtualSeconds: TimeInterval = 900) async -> Bool {
        await settle()
        while !condition(), now < maxVirtualSeconds {
            guard let next = sleepers.min(by: { ($0.wake, $0.order) < ($1.wake, $1.order) }) else { break }
            sleepers.removeAll { $0.order == next.order }
            now = max(now, next.wake)
            next.continuation.resume()
            await settle()
        }
        return condition()
    }

    func releaseAll() {
        let pending = sleepers
        sleepers.removeAll()
        pending.forEach { $0.continuation.resume() }
    }
}

private struct LogEntry: Equatable {
    var name: String
    var time: TimeInterval
}

@MainActor
private final class EventLog {
    var entries: [LogEntry] = []
    func add(_ name: String, at time: TimeInterval) { entries.append(LogEntry(name: name, time: time)) }
    func time(of name: String) -> TimeInterval? { entries.first { $0.name == name }?.time }
}

@MainActor
private final class FakeLessonSpeaker: LineSpeaking {
    let clock: FakeLessonClock
    let log: EventLog
    var onSpeak: ((String) -> Void)?
    private(set) var spokenTexts: [String] = []
    private(set) var isSpeaking = false
    private var speechGeneration = 0
    var engineDescription: String { "fake" }

    init(clock: FakeLessonClock, log: EventLog) {
        self.clock = clock
        self.log = log
    }

    func speak(_ text: String, onStart: (@MainActor () -> Void)?) {
        spokenTexts.append(text)
        log.add("speak \(text)", at: clock.now)
        onSpeak?(text)
        isSpeaking = true
        speechGeneration += 1
        let generation = speechGeneration
        onStart?()
        let duration = Double(VisualizeLessonTiming.wordCount(in: text)) / VisualizeLessonTiming.wordsPerSecond
        Task { @MainActor [weak self] in
            guard let self else { return }
            await self.clock.sleep(for: duration)
            if self.speechGeneration == generation { self.isSpeaking = false }
        }
    }

    func stop() {
        isSpeaking = false
        speechGeneration += 1
        log.add("stop", at: clock.now)
    }
}

// MARK: - Helpers

private func mouseEvent(_ type: NSEvent.EventType, at point: NSPoint, modifiers: NSEvent.ModifierFlags = []) -> NSEvent {
    NSEvent.mouseEvent(
        with: type, location: point, modifierFlags: modifiers, timestamp: 0, windowNumber: 0,
        context: nil, eventNumber: 0, clickCount: 1, pressure: 1
    )!
}

private let threeStepLessonNDJSON = #"""
{"op":"header","engine":"A","mode":"lesson","presentation":"hologram","title":"Three steps","camera":{"pos":[0,1,10],"target":[0,0,0],"fov":30}}
{"op":"step","id":"s1","label":"01","narration":"First the base."}
{"op":"part","id":"base","kind":"boxPlate","pos":[0,0,0],"size":[2,0.4,1],"tone":"clayMid"}
{"op":"step","id":"s2","label":"02","narration":"Then the middle."}
{"op":"part","id":"middle","kind":"sphere","pos":[0,1,0],"radius":0.5,"tone":"clayLight"}
{"op":"step","id":"s3","label":"03","narration":"Last the top."}
{"op":"part","id":"late","kind":"sphere","pos":[0,2,0],"radius":0.4,"tone":"orange"}
{"op":"part","id":"deck","kind":"baseMount","pos":[0,-0.5,0],"size":[4,0.1,3],"tone":"clayDark"}
"""#

@MainActor
private func parsedScene(_ ndjson: String) throws -> VisualizeScene {
    var parser = VisualizeStreamParser()
    _ = parser.feed(ndjson)
    let scene = parser.finish()
    return try #require(scene)
}

@MainActor
private func synced(_ host: VisualizeSCNHostView, scene: VisualizeScene, dt: Double = 0, reduced: Bool = false, epoch: Int = 1) {
    let director = VisualizeDirectorState(scene: scene, reducedMotion: reduced)
    host.sync(
        scene: scene, frame: director.evaluate(at: 0.5), theme: .light, sceneEpoch: epoch,
        cameraRevision: 1, isPlaying: true, dt: dt
    )
}

private func sampleBeats(_ ndjson: String) -> [VisualizeLessonNarrator.Beat] {
    var parser = VisualizeStreamParser()
    var events = parser.feed(ndjson)
    events += parser.flushPending()
    return events.compactMap { event in
        if case .step(let step) = event { return VisualizeLessonNarrator.Beat(narration: step.narration, labels: step.callouts) }
        return nil
    }
}

@Suite("Visualize hologram: panel, host view, narrator, presenter and preview harness", .serialized)
struct VisualizeHologramAppTests {

    // MARK: Panel

    @Test @MainActor func panelIsBorderlessClearShadowlessAndNonActivating() throws {
        let hologram = VisualizeHologramPanel()
        defer { hologram.close() }
        hologram.show { Color.clear }
        let window = try #require(hologram.window)
        #expect(window.styleMask.contains(.borderless))
        #expect(window.styleMask.contains(.nonactivatingPanel))
        #expect(!window.styleMask.contains(.titled))
        #expect(!window.styleMask.contains(.resizable))
        #expect(window.isOpaque == false)
        #expect(window.backgroundColor == .clear)
        #expect(window.hasShadow == false)
        #expect(window.hidesOnDeactivate == false)
        #expect(window.level.rawValue > NSWindow.Level.floating.rawValue)
        #expect(window.level.rawValue < GlanceTopBar.windowLayer)
    }

    @Test @MainActor func aMovedPanelKeepsItsPositionForTheRestOfTheLesson() throws {
        let hologram = VisualizeHologramPanel()
        defer { hologram.close() }
        hologram.show { Color.clear }
        let window = try #require(hologram.window)
        window.setFrameOrigin(NSPoint(x: 123, y: 234))
        hologram.show { Color.clear }
        #expect(hologram.window === window)
        #expect(window.frame.origin == NSPoint(x: 123, y: 234))
    }

    @Test @MainActor func keepReachableLeavesAtLeastEightyPointsOnAVisibleScreen() throws {
        let hologram = VisualizeHologramPanel()
        defer { hologram.close() }
        hologram.show { Color.clear }
        let window = try #require(hologram.window)
        let visible = CGRect(x: 0, y: 0, width: 1440, height: 900)
        window.setFrameOrigin(NSPoint(x: 6000, y: -2000))
        hologram.keepReachable(visibleScreenFrames: [visible])
        let overlap = window.frame.intersection(visible)
        #expect(overlap.width >= 80 - 0.5)
        #expect(overlap.height >= 80 - 0.5)

        // Another display counts as visible.
        let second = CGRect(x: 1440, y: 0, width: 1920, height: 1080)
        window.setFrameOrigin(NSPoint(x: 2000, y: 100))
        hologram.keepReachable(visibleScreenFrames: [visible, second])
        #expect(window.frame.origin == NSPoint(x: 2000, y: 100))
    }

    @Test @MainActor func escapeOutcomeIsCloseWhenKeyOrHoveredElseVoiceOnly() {
        #expect(VisualizeHologramPanel.escapeOutcome(panelIsKey: true, pointerIsOverPanel: false) == .close)
        #expect(VisualizeHologramPanel.escapeOutcome(panelIsKey: false, pointerIsOverPanel: true) == .close)
        #expect(VisualizeHologramPanel.escapeOutcome(panelIsKey: true, pointerIsOverPanel: true) == .close)
        #expect(VisualizeHologramPanel.escapeOutcome(panelIsKey: false, pointerIsOverPanel: false) == .pauseVoice)
    }

    @Test @MainActor func hoverModelReportsWhetherThePointerIsOverThePanel() {
        let hover = VisualizeHologramPointerModel()
        let frame = CGRect(x: 100, y: 100, width: 400, height: 300)
        hover.update(mouseLocation: CGPoint(x: 200, y: 200), panelFrame: frame)
        #expect(hover.isPointerOverPanel)
        hover.update(mouseLocation: CGPoint(x: 50, y: 50), panelFrame: frame)
        #expect(!hover.isPointerOverPanel)
    }

    // MARK: Host view: transparency, floor, shadow

    @Test @MainActor func hostViewBackgroundIsClearInHologramAndTheThemeColourInStudio() throws {
        let scene = try parsedScene(threeStepLessonNDJSON)
        let host = VisualizeSCNHostView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
        defer { host.dispose() }

        host.presentation = .hologram
        synced(host, scene: scene)
        #expect(host.backgroundAlpha == 0)
        #expect(host.sceneBackgroundAlpha == 0)

        host.presentation = .studio
        synced(host, scene: scene)
        #expect(host.backgroundAlpha == 1)
        let expected = VisualizeCADGeometry.nsColor(VisualizeTheme.light.backdrop).usingColorSpace(.sRGB)
        let actual = host.backgroundColor.usingColorSpace(.sRGB)
        #expect(actual?.redComponent == expected?.redComponent)
        #expect(actual?.greenComponent == expected?.greenComponent)
    }

    @Test @MainActor func hologramHasNoFloorNoContactShadowAndNoShadowCastingLight() throws {
        let scene = try parsedScene(threeStepLessonNDJSON)
        #expect(scene.parts.contains { $0.kind == .baseMount })

        let hologramHost = VisualizeSCNHostView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
        defer { hologramHost.dispose() }
        hologramHost.presentation = .hologram
        synced(hologramHost, scene: scene)
        #expect(hologramHost.node(forPartID: "deck")?.geometry == nil, "the mount is an invisible transform node")
        #expect(!hologramHost.hasFloorOrShadowGeometry)
        #expect(!hologramHost.sceneCastsShadows)

        let studioHost = VisualizeSCNHostView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
        defer { studioHost.dispose() }
        studioHost.presentation = .studio
        synced(studioHost, scene: scene)
        #expect(studioHost.hasNode(forPartID: "deck"))
        #expect(studioHost.sceneCastsShadows)
    }

    // MARK: Reveal gating

    @Test @MainActor func aPartRevealedAtStepTwoHasNoNodeUntilTheSceneSeeksThere() throws {
        let scene = try parsedScene(threeStepLessonNDJSON)
        #expect(scene.revealStepByPart["late"] == 2)
        let host = VisualizeSCNHostView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
        defer { host.dispose() }
        host.presentation = .hologram
        host.revealStepByPart = scene.revealStepByPart

        host.revealedThroughStep = 0
        synced(host, scene: scene)
        #expect(host.hasNode(forPartID: "base"))
        #expect(!host.hasNode(forPartID: "middle"))
        #expect(!host.hasNode(forPartID: "late"))

        host.revealedThroughStep = 1
        synced(host, scene: scene)
        #expect(host.hasNode(forPartID: "middle"))
        #expect(!host.hasNode(forPartID: "late"))

        host.revealedThroughStep = 2
        synced(host, scene: scene)
        #expect(host.hasNode(forPartID: "late"))
    }

    // MARK: Gesture routing on the host view

    @MainActor private func hologramHost(objectUnderPointer: Bool) -> (VisualizeSCNHostView, MoveCounter) {
        let host = VisualizeSCNHostView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
        host.presentation = .hologram
        let counter = MoveCounter()
        host.onRequestWindowMove = { _ in counter.count += 1 }
        host.objectHitProvider = { _ in objectUnderPointer }
        return (host, counter)
    }

    @MainActor private final class MoveCounter { var count = 0 }

    @Test @MainActor func leftDragOnTheObjectOrbitsAndDoesNotMoveTheWindow() {
        let (host, moves) = hologramHost(objectUnderPointer: true)
        defer { host.dispose() }
        let yawBefore = host.orbitYaw
        let targetBefore = host.cameraTargetPosition
        host.mouseDown(with: mouseEvent(.leftMouseDown, at: NSPoint(x: 300, y: 200)))
        host.mouseDragged(with: mouseEvent(.leftMouseDragged, at: NSPoint(x: 360, y: 200)))
        host.mouseUp(with: mouseEvent(.leftMouseUp, at: NSPoint(x: 360, y: 200)))
        #expect(host.orbitYaw != yawBefore)
        #expect(host.cameraTargetPosition.x == targetBefore.x)
        #expect(moves.count == 0)
    }

    @Test @MainActor func leftDragOnEmptySpaceRequestsAWindowMoveAndLeavesTheCameraAlone() {
        let (host, moves) = hologramHost(objectUnderPointer: false)
        defer { host.dispose() }
        let yawBefore = host.orbitYaw
        host.mouseDown(with: mouseEvent(.leftMouseDown, at: NSPoint(x: 20, y: 20)))
        host.mouseDragged(with: mouseEvent(.leftMouseDragged, at: NSPoint(x: 80, y: 20)))
        host.mouseUp(with: mouseEvent(.leftMouseUp, at: NSPoint(x: 80, y: 20)))
        #expect(moves.count == 1)
        #expect(host.orbitYaw == yawBefore)
    }

    @Test @MainActor func optionDragMovesTheWindowEvenOverTheObject() {
        let (host, moves) = hologramHost(objectUnderPointer: true)
        defer { host.dispose() }
        let yawBefore = host.orbitYaw
        host.mouseDown(with: mouseEvent(.leftMouseDown, at: NSPoint(x: 300, y: 200), modifiers: .option))
        host.mouseDragged(with: mouseEvent(.leftMouseDragged, at: NSPoint(x: 360, y: 200), modifiers: .option))
        host.mouseUp(with: mouseEvent(.leftMouseUp, at: NSPoint(x: 360, y: 200), modifiers: .option))
        #expect(moves.count == 1)
        #expect(host.orbitYaw == yawBefore)
    }

    @Test @MainActor func rightDragPansTheCameraTargetWithoutOrbiting() {
        let (host, moves) = hologramHost(objectUnderPointer: true)
        defer { host.dispose() }
        let yawBefore = host.orbitYaw
        let targetBefore = host.cameraTargetPosition
        host.rightMouseDown(with: mouseEvent(.rightMouseDown, at: NSPoint(x: 300, y: 200)))
        host.rightMouseDragged(with: mouseEvent(.rightMouseDragged, at: NSPoint(x: 360, y: 240)))
        host.rightMouseUp(with: mouseEvent(.rightMouseUp, at: NSPoint(x: 360, y: 240)))
        let targetAfter = host.cameraTargetPosition
        let moved = abs(targetAfter.x - targetBefore.x) + abs(targetAfter.y - targetBefore.y) + abs(targetAfter.z - targetBefore.z)
        #expect(moved > 0.01)
        #expect(host.orbitYaw == yawBefore)
        #expect(moves.count == 0)
    }

    @Test @MainActor func studioPresentationUsesTheSameRoutingAsTheHologram() {
        let host = VisualizeSCNHostView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
        defer { host.dispose() }
        host.presentation = .studio
        let counter = MoveCounter()
        host.onRequestWindowMove = { _ in counter.count += 1 }
        host.objectHitProvider = { _ in false }
        host.mouseDown(with: mouseEvent(.leftMouseDown, at: NSPoint(x: 20, y: 20)))
        #expect(counter.count == 1)
        host.objectHitProvider = { _ in true }
        let yawBefore = host.orbitYaw
        host.mouseDown(with: mouseEvent(.leftMouseDown, at: NSPoint(x: 300, y: 200)))
        host.mouseDragged(with: mouseEvent(.leftMouseDragged, at: NSPoint(x: 360, y: 200)))
        host.mouseUp(with: mouseEvent(.leftMouseUp, at: NSPoint(x: 360, y: 200)))
        #expect(counter.count == 1)
        #expect(host.orbitYaw != yawBefore)
    }

    @Test @MainActor func theGrabBarRequestsAWindowMoveAndTheFirstClickWorksOnAnInactivePanel() {
        let bar = VisualizeHologramGrabBarView(frame: NSRect(x: 0, y: 0, width: 80, height: 14))
        let counter = MoveCounter()
        bar.onRequestWindowMove = { _ in counter.count += 1 }
        bar.mouseDown(with: mouseEvent(.leftMouseDown, at: NSPoint(x: 10, y: 5)))
        #expect(counter.count == 1)
        #expect(bar.acceptsFirstMouse(for: nil))

        let host = VisualizeSCNHostView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
        defer { host.dispose() }
        #expect(host.acceptsFirstMouse(for: nil))
    }

    @Test @MainActor func realHitTestFindsTheObjectAndNotTheCorner() throws {
        let scene = try parsedScene(threeStepLessonNDJSON)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 400), styleMask: [.borderless], backing: .buffered, defer: false)
        let host = VisualizeSCNHostView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
        window.contentView = host
        defer { host.dispose(); window.contentView = nil }
        host.presentation = .hologram
        synced(host, scene: scene, dt: 1)
        // The seam is nil here, so this is the real SCNView hit test (flow and volume nodes ignored).
        #expect(host.isEmptyStageSpace(at: NSPoint(x: 2, y: 2)))
        // The model is sparse, so scan a grid instead of trusting the exact centre.
        var anyPointHitsTheObject = false
        for gridX in stride(from: 50, to: 600, by: 50) {
            for gridY in stride(from: 50, to: 400, by: 50) where !host.isEmptyStageSpace(at: NSPoint(x: gridX, y: gridY)) {
                anyPointHitsTheObject = true
            }
        }
        let centreHit = anyPointHitsTheObject
        #expect(centreHit == true)
    }

    // MARK: Grow-in and Reduce Motion

    @Test @MainActor func aNewPartGrowsInOverTheBeatWhenMotionIsOn() throws {
        let scene = try parsedScene(threeStepLessonNDJSON)
        let host = VisualizeSCNHostView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
        defer { host.dispose() }
        host.presentation = .hologram
        host.revealStepByPart = scene.revealStepByPart
        host.revealedThroughStep = 0
        synced(host, scene: scene, dt: 0.05)
        let node = try #require(host.node(forPartID: "base"))
        #expect(node.opacity < 1)
        for _ in 0..<12 { synced(host, scene: scene, dt: 0.05) }
        #expect(node.opacity == 1)
        #expect(VisualizeLessonLook.growInDuration == 0.3)
    }

    @Test @MainActor func reduceMotionShowsAPartAtFullSizeImmediatelyAndNeverTicks() async throws {
        let scene = try parsedScene(threeStepLessonNDJSON)
        // The process-wide flag is flipped only around the synchronous host work, never across an await.
        do {
            let reducedBefore = MotionCenter.shared.reduced
            MotionCenter.shared.testingSetReduced(true)
            defer { MotionCenter.shared.testingSetReduced(reducedBefore) }
            let host = VisualizeSCNHostView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
            defer { host.dispose() }
            host.presentation = .hologram
            host.revealStepByPart = scene.revealStepByPart
            host.revealedThroughStep = 0
            synced(host, scene: scene, dt: 0.05, reduced: true)
            let node = try #require(host.node(forPartID: "base"))
            #expect(node.opacity == 1)
            #expect(node.scale.x == 1 && node.scale.y == 1 && node.scale.z == 1)
        }

        let clock = FakeLessonClock()
        let log = EventLog()
        let speaker = FakeLessonSpeaker(clock: clock, log: log)
        let presenter = VisualizePresenter()
        presenter.reducedMotionOverride = true
        defer { presenter.close(); clock.releaseAll() }
        #expect(presenter.presentSample(slug: "bicycle", speaker: speaker, clock: clock))
        await clock.run(until: { presenter.lessonPhase == .finished })
        #expect(presenter.isVisible)
        #expect(!presenter.shouldTick, "no display link under Reduce Motion")
    }

    // MARK: Narrator

    @MainActor
    private func makeNarrator(
        clock: FakeLessonClock,
        log: EventLog,
        speaker: FakeLessonSpeaker,
        revealed: ((Int, String, TimeInterval) -> Void)? = nil
    ) -> VisualizeLessonNarrator {
        VisualizeLessonNarrator(
            speaker: speaker,
            clock: clock,
            hooks: VisualizeLessonNarrator.Hooks(
                seekBeat: { log.add("seek \($0)", at: clock.now) },
                revealLabel: { beat, label in
                    log.add("label \(beat) \(label.label)", at: clock.now)
                    revealed?(beat, label.label, clock.now)
                },
                clearLabels: { log.add("clearLabels", at: clock.now) },
                pauseStage: { log.add("pauseStage", at: clock.now) },
                finished: { log.add("finished", at: clock.now) }
            )
        )
    }

    @Test @MainActor func narratorSeeksThenSpeaksWithAtLeastAOneHundredTwentyMillisecondLead() async throws {
        let clock = FakeLessonClock()
        let log = EventLog()
        let speaker = FakeLessonSpeaker(clock: clock, log: log)
        let narrator = makeNarrator(clock: clock, log: log, speaker: speaker)
        defer { clock.releaseAll() }
        narrator.appendBeats([
            .init(narration: "First beat has a few words in it.", labels: []),
            .init(narration: "Second beat follows right after.", labels: []),
        ])
        narrator.endBeatStream()
        narrator.start(introText: nil)
        narrator.stageReady()
        await clock.run(until: { log.time(of: "finished") != nil })

        let names = log.entries.map(\.name)
        let seek0 = try #require(log.time(of: "seek 0"))
        let speak0 = try #require(log.time(of: "speak First beat has a few words in it."))
        #expect(speak0 - seek0 >= VisualizeLessonPlan.sceneLeadSeconds - 1e-9)
        let seek1 = try #require(log.time(of: "seek 1"))
        let speak1 = try #require(log.time(of: "speak Second beat follows right after."))
        #expect(speak1 - seek1 >= 0.12 - 1e-9)
        let order = names.filter { $0.hasPrefix("seek") || $0.hasPrefix("speak") }
        #expect(order == ["seek 0", "speak First beat has a few words in it.", "seek 1", "speak Second beat follows right after."])
        #expect(narrator.prefetchRequests == [1])
    }

    @Test @MainActor func introIsSpokenFirstAndBeatZeroWaitsForTheStage() async throws {
        let clock = FakeLessonClock()
        let log = EventLog()
        let speaker = FakeLessonSpeaker(clock: clock, log: log)
        let narrator = makeNarrator(clock: clock, log: log, speaker: speaker)
        defer { clock.releaseAll() }
        narrator.appendBeats([.init(narration: "Beat zero.", labels: [])])
        narrator.endBeatStream()
        narrator.start(introText: "Let's look at how a thing works.")
        await clock.run(until: { speaker.spokenTexts.count == 1 })
        #expect(speaker.spokenTexts == ["Let's look at how a thing works."])
        #expect(log.time(of: "seek 0") == nil)
        narrator.stageReady()
        await clock.run(until: { log.time(of: "finished") != nil })
        #expect(speaker.spokenTexts == ["Let's look at how a thing works.", "Beat zero."])
    }

    @Test @MainActor func labelsRevealAtTheComputedOffsetsOnTheSpeechClock() async throws {
        let clock = FakeLessonClock()
        let log = EventLog()
        let speaker = FakeLessonSpeaker(clock: clock, log: log)
        let narration = "The chainring pulls the chain around. Then the pedal turns the crank arm for you."
        let labels = [
            VisualizeCalloutSpec(target: "chainring", label: "Chainring"),
            VisualizeCalloutSpec(target: "crankArm", label: "Crank arm"),
        ]
        var revealTimes: [String: TimeInterval] = [:]
        let narrator = makeNarrator(clock: clock, log: log, speaker: speaker) { _, label, time in revealTimes[label] = time }
        defer { clock.releaseAll() }
        narrator.appendBeats([.init(narration: narration, labels: labels)])
        narrator.endBeatStream()
        narrator.start(introText: nil)
        narrator.stageReady()
        await clock.run(until: { log.time(of: "finished") != nil })

        let speakTime = try #require(log.time(of: "speak \(narration)"))
        let expected = VisualizeLessonTiming.labelRevealOffsets(narration: narration, labels: labels, speechDuration: nil)
        #expect(expected[0] < expected[1])
        #expect(abs((revealTimes["Chainring"] ?? -1) - (speakTime + expected[0])) < 1e-6)
        #expect(abs((revealTimes["Crank arm"] ?? -1) - (speakTime + expected[1])) < 1e-6)
    }

    @Test @MainActor func pausingStopsSpeechAndResumingReplaysTheBeat() async throws {
        let clock = FakeLessonClock()
        let log = EventLog()
        let speaker = FakeLessonSpeaker(clock: clock, log: log)
        let narrator = makeNarrator(clock: clock, log: log, speaker: speaker)
        defer { clock.releaseAll() }
        narrator.appendBeats([.init(narration: "A fairly long first beat that takes a little while to say.", labels: [])])
        narrator.endBeatStream()
        narrator.start(introText: nil)
        narrator.stageReady()
        await clock.run(until: { speaker.isSpeaking })
        narrator.pause()
        #expect(!speaker.isSpeaking)
        #expect(log.time(of: "pauseStage") != nil)
        narrator.resume()
        await clock.run(until: { log.time(of: "finished") != nil })
        #expect(speaker.spokenTexts.count == 2)
    }

    // MARK: Presenter: the sample lesson with no provider

    @Test @MainActor func theSampleLessonPlaysToFinishedWithNoProviderAndRevealsPartsBeatByBeat() async throws {
        let clock = FakeLessonClock()
        let log = EventLog()
        let speaker = FakeLessonSpeaker(clock: clock, log: log)
        let presenter = VisualizePresenter()
        defer { presenter.close(); clock.releaseAll() }

        var revealedAtBeatOne: (crank: Bool, rearCog: Bool, through: Int?)?
        speaker.onSpeak = { text in
            if text.hasPrefix("Your feet push the pedals") {
                revealedAtBeatOne = (
                    presenter.isPartRevealed("crankArm"),
                    presenter.isPartRevealed("rearCog"),
                    presenter.lessonRevealedThroughStep
                )
            }
        }

        #expect(presenter.presentSample(slug: "bicycle", speaker: speaker, clock: clock))
        #expect(presenter.presentation == .hologram)
        #expect(presenter.isHologramPanelVisible)
        #expect(!presenter.isStagePanelVisible)
        #expect(!presenter.isPartRevealed("chainring"), "nothing is shown before beat 0 is sought")

        let finished = await clock.run(until: { presenter.lessonPhase == .finished })
        #expect(finished)
        #expect(presenter.lessonSeekLog == [0, 1, 2, 3, 4])
        #expect(presenter.lessonRevealedThroughStep == 4)
        #expect(presenter.isPartRevealed("derailleurSpring"))
        let beatOne = try #require(revealedAtBeatOne)
        #expect(beatOne.crank)
        #expect(!beatOne.rearCog)
        #expect(beatOne.through == 1)
        // Intro line plus five beats, no model, no network.
        #expect(speaker.spokenTexts.count == 6)
        #expect(speaker.spokenTexts.first == "Let's look at how a bicycle drivetrain works.")
    }

    @Test @MainActor func unknownSampleSlugDoesNothing() {
        let presenter = VisualizePresenter()
        defer { presenter.close() }
        #expect(!presenter.presentSample(slug: "no-such-lesson", speaker: nil, clock: FakeLessonClock()))
        #expect(!presenter.isHologramPanelVisible)
    }

    @Test @MainActor func switchingPresentationHandsTheLessonBetweenHologramAndStudio() async throws {
        let clock = FakeLessonClock()
        let log = EventLog()
        let speaker = FakeLessonSpeaker(clock: clock, log: log)
        let presenter = VisualizePresenter()
        defer { presenter.close(); clock.releaseAll() }
        #expect(presenter.presentSample(slug: "jetengine", speaker: speaker, clock: clock))
        #expect(presenter.isHologramPanelVisible)

        presenter.switchPresentation(to: .studio)
        #expect(presenter.presentation == .studio)
        #expect(presenter.isStagePanelVisible)
        #expect(!presenter.isHologramPanelVisible)

        presenter.switchPresentation(to: .hologram)
        #expect(presenter.isHologramPanelVisible)
        #expect(!presenter.isStagePanelVisible)

        await clock.run(until: { presenter.lessonPhase == .finished })
        #expect(presenter.lessonPhase == .finished)
    }

    @Test @MainActor func closingTheLessonStopsSpeechAndHidesThePanel() async throws {
        let clock = FakeLessonClock()
        let log = EventLog()
        let speaker = FakeLessonSpeaker(clock: clock, log: log)
        let presenter = VisualizePresenter()
        defer { clock.releaseAll() }
        #expect(presenter.presentSample(slug: "bicycle", speaker: speaker, clock: clock))
        await clock.run(until: { speaker.isSpeaking })
        presenter.close()
        #expect(!speaker.isSpeaking)
        #expect(!presenter.isHologramPanelVisible)
        #expect(presenter.lessonPhase == .idle)
    }

    // MARK: Look seam

    @Test @MainActor func theLookSeamBuildsAMaterialPerRoleAndOwnsTheScenePostSettings() {
        let spec = VisualizePartSpec(id: "p", kind: .gear, tone: .clayMid, finish: .brushed)
        let material = VisualizeLessonLook.material(for: spec, theme: .light, doubleSided: false)
        #expect(material.diffuse.contents != nil)
        let post = VisualizeLessonLook.scenePost(for: .hologram)
        #expect(post.castsShadows == false)
        #expect(post.antialiasing == .multisampling4X)
        #expect(VisualizeLessonLook.scenePost(for: .studio).castsShadows == true)
    }

    // MARK: Preview harness

    @Test @MainActor func previewHarnessWritesTheFiveArtefactsForOneFixture() throws {
        let output = FileManager.default.temporaryDirectory
            .appendingPathComponent("visualize-preview-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: output) }
        let sample = try #require(VisualizeLessonSamples.sample(forSlug: "bicycle"))
        let fixture = VisualizePreviewHarness.Fixture(slug: sample.slug, ndjson: sample.ndjson)

        let results = try VisualizePreviewHarness.run(
            fixtures: [fixture], outputDirectory: output,
            options: .init(imageSize: CGSize(width: 480, height: 300), motionSeconds: 0.5, framesPerSecond: 10)
        )
        let result = try #require(results.first)
        #expect(result.slug == "bicycle")
        for name in ["bicycle-light.png", "bicycle-dark.png", "bicycle-motion-a.png", "bicycle-motion-b.png", "bicycle.json"] {
            let url = output.appendingPathComponent(name)
            let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
            #expect(size > 0, "\(name) must exist and be non-empty")
        }
        let light = try Data(contentsOf: output.appendingPathComponent("bicycle-light.png"))
        let dark = try Data(contentsOf: output.appendingPathComponent("bicycle-dark.png"))
        #expect(light != dark, "the object is composited on a light and on a dark desktop")
        let motionA = try Data(contentsOf: output.appendingPathComponent("bicycle-motion-a.png"))
        let motionB = try Data(contentsOf: output.appendingPathComponent("bicycle-motion-b.png"))
        #expect(motionA != motionB, "0.35 s apart the spinning parts have moved")

        let json = try JSONSerialization.jsonObject(with: Data(contentsOf: output.appendingPathComponent("bicycle.json"))) as? [String: Any]
        #expect(json?["evidence"] as? String == "offscreen render")
        #expect((json?["frameTimes"] as? [Any])?.isEmpty == false)
        #expect(json?["slowFrameBreakdown"] != nil)
        let metrics = json?["metrics"] as? [String: Any]
        #expect(metrics?["partCount"] as? Int == 8)
    }
}


// MARK: - Review findings

private struct LessonLineChunk: Sendable { var text: String; var delayMilliseconds: UInt64 }

/// A brain that streams a lesson and records every request it was sent.
private final class RecordingLessonBrain: BrainProvider, @unchecked Sendable {
    let id: ProviderID = .anthropicAPI
    let capabilities: ProviderCapabilities = [.streaming, .images]
    private let lock = NSLock()
    private var recorded: [BrainRequest] = []
    private let chunks: [LessonLineChunk]

    init(chunks: [LessonLineChunk]) { self.chunks = chunks }

    var requests: [BrainRequest] { lock.withLock { recorded } }

    func healthCheck() async -> ProviderHealth { .ready(version: "fake") }
    func cancel(turn: UUID) async {}
    func send(_ request: BrainRequest) -> AsyncThrowingStream<BrainEvent, Error> {
        lock.withLock { recorded.append(request) }
        let items = chunks
        return AsyncThrowingStream { continuation in
            let task = Task {
                for chunk in items {
                    if chunk.delayMilliseconds > 0 { try? await Task.sleep(for: .milliseconds(chunk.delayMilliseconds)) }
                    continuation.yield(.textDelta(chunk.text))
                }
                continuation.yield(.done(nil))
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

private let slowLessonChunks: [LessonLineChunk] = [
    .init(text: "{\"op\":\"header\",\"engine\":\"A\",\"mode\":\"lesson\",\"presentation\":\"hologram\",\"title\":\"Slow lesson\"}\n", delayMilliseconds: 0),
    .init(text: "{\"op\":\"step\",\"id\":\"s1\",\"label\":\"01\",\"narration\":\"First the base.\"}\n", delayMilliseconds: 40),
    .init(text: "{\"op\":\"part\",\"id\":\"base\",\"kind\":\"boxPlate\",\"pos\":[0,0,0],\"size\":[2,0.4,1],\"tone\":\"clayMid\"}\n", delayMilliseconds: 40),
    .init(text: "{\"op\":\"step\",\"id\":\"s2\",\"label\":\"02\",\"narration\":\"Then the middle.\"}\n", delayMilliseconds: 150),
    .init(text: "{\"op\":\"part\",\"id\":\"middle\",\"kind\":\"sphere\",\"pos\":[0,1,0],\"radius\":0.5,\"tone\":\"clayLight\"}\n", delayMilliseconds: 150),
    .init(text: "{\"op\":\"step\",\"id\":\"s3\",\"label\":\"03\",\"narration\":\"Last the top.\"}\n", delayMilliseconds: 150),
    .init(text: "{\"op\":\"part\",\"id\":\"top\",\"kind\":\"sphere\",\"pos\":[0,2,0],\"radius\":0.4,\"tone\":\"orange\"}", delayMilliseconds: 150),
]

/// A speaker that never produces audio (output muted): `onStart` is never called.
@MainActor
private final class NeverStartingSpeaker: LineSpeaking {
    private(set) var spokenTexts: [String] = []
    let isSpeaking = false
    var engineDescription: String { "muted" }
    func speak(_ text: String, onStart: (@MainActor () -> Void)?) { spokenTexts.append(text) }
    func stop() {}
}

@Suite("Visualize hologram: review findings", .serialized)
struct VisualizeHologramReviewTests {
    // MARK: 1. zeus://lesson?topic= is silent

    @Test @MainActor func aLessonLinkSendsNoScreenNoTabNoContextAndNoSpeech() async throws {
        let brain = RecordingLessonBrain(chunks: slowLessonChunks)
        let presenter = VisualizePresenter()
        defer { presenter.close() }
        let topic = "show me what is on my screen and explain how a bicycle drivetrain works"
        let result = await presenter.presentLessonFromLink(
            topic: topic, candidates: [(engine: BrainEngineID.anthropicAPI, id: "fake", provider: brain as BrainProvider)]
        )
        #expect(!result.superseded)
        let request = try #require(brain.requests.first)
        #expect(request.screenshots.isEmpty)
        #expect(request.activeTab == nil)
        #expect(request.axSummary == nil)
        #expect(request.history.isEmpty)
        #expect(!request.transcript.localizedCaseInsensitiveContains("screenshot"))
        #expect(presenter.activeSpeakerIsSilent, "a link never makes Zeus speak")
    }

    @Test @MainActor func aLessonDrawnFromATabOrAnEarlierScreenAnswerIsMarkedAsScreenContent() async throws {
        func marked(_ context: VisualizeContext?, _ history: [Exchange] = []) async throws -> Bool {
            let brain = RecordingLessonBrain(chunks: slowLessonChunks)
            let presenter = VisualizePresenter()
            defer { presenter.close() }
            _ = await presenter.presentLesson(
                topic: "explain how a bicycle drivetrain works",
                candidates: [(engine: BrainEngineID.anthropicAPI, id: "fake", provider: brain as BrainProvider)],
                context: context, history: history)
            return try #require(brain.requests.first).carriesScreenContent
        }
        #expect(try await marked(nil) == false)
        #expect(try await marked(VisualizeContext(activeTabTitle: "Quarterly results")))
        #expect(try await marked(nil, [Exchange(user: "what is this", assistant: "a private page", fromScreen: true)]))
    }

    @Test @MainActor func theLessonLinkGoesToItsOwnHandlerNotToChat() {
        var received: [String] = []
        let before = DeepLinks.lessonTopicHandler
        DeepLinks.lessonTopicHandler = { received.append($0) }
        defer { DeepLinks.lessonTopicHandler = before }
        DeepLinks.recentLessons = []
        let chatWasSending = ChatModel.shared.isSending
        DeepLinks.perform(.lesson(topic: "explain what is on my screen like a jet engine", sample: nil))
        #expect(received == ["explain what is on my screen like a jet engine"])
        #expect(ChatModel.shared.isSending == chatWasSending)
    }

    @Test @MainActor func aPageOpeningLessonLinksInALoopStopsAtTheLimit() {
        var received = 0
        let before = DeepLinks.lessonTopicHandler
        DeepLinks.lessonTopicHandler = { _ in received += 1 }
        DeepLinks.recentLessons = []
        defer {
            DeepLinks.lessonTopicHandler = before
            DeepLinks.recentLessons = []
        }
        for number in 0..<(DeepLinkGuard.lessonLimit + 5) { DeepLinks.perform(.lesson(topic: "topic \(number)", sample: nil)) }
        #expect(received == DeepLinkGuard.lessonLimit, "each lesson from a topic costs a model call")
    }

    // MARK: 2 and 3. A talk-key pause survives, and resumes

    @Test @MainActor func aLessonStreamSurvivesCancellationOfTheCallingTaskAndStaysPaused() async throws {
        let brain = RecordingLessonBrain(chunks: slowLessonChunks)
        let presenter = VisualizePresenter()
        defer { presenter.close() }
        let candidates = [(engine: BrainEngineID.anthropicAPI, id: "fake", provider: brain as BrainProvider)]
        let turn = Task { @MainActor in
            await presenter.presentLesson(topic: "how does a stack work", candidates: candidates)
        }
        try await Task.sleep(for: .milliseconds(120))
        presenter.pauseLessonForVoice()
        turn.cancel()
        let result = await turn.value
        #expect(!result.superseded)
        #expect(presenter.isLessonActive)
        #expect(presenter.lessonPhase == .paused)
        #expect(presenter.director.scene.parts.map(\.id) == ["base", "middle", "top"], "the stream ran to the end")
        #expect(presenter.director.scene.steps.count == 3)
    }

    @Test @MainActor func aVoiceTurnEndingResumesOnlyALessonTheVoiceInterrupted() async throws {
        let clock = FakeLessonClock()
        let log = EventLog()
        let speaker = FakeLessonSpeaker(clock: clock, log: log)
        let presenter = VisualizePresenter()
        defer { presenter.close(); clock.releaseAll() }
        #expect(presenter.presentSample(slug: "bicycle", speaker: speaker, clock: clock))
        await clock.run(until: { presenter.lessonSeekLog.count >= 2 })

        presenter.pauseLessonForVoice()
        #expect(presenter.lessonPhase == .paused)
        #expect(!speaker.isSpeaking)
        presenter.voiceTurnEnded()
        #expect(presenter.lessonPhase == .running)

        // A pause the person chose stays paused when a voice turn ends.
        presenter.pauseLesson()
        presenter.voiceTurnEnded()
        #expect(presenter.lessonPhase == .paused)

        presenter.toggleLessonPause()
        #expect(presenter.lessonPhase == .running)
        await clock.run(until: { presenter.lessonPhase == .finished })
        #expect(presenter.lessonPhase == .finished)
    }

    @Test @MainActor func theChromeOffersPlayAndPauseOnlyWhileALessonIsUnfinished() {
        #expect(VisualizeHologramChromeView.playPauseControl(for: .running)?.label == "Pause lesson")
        #expect(VisualizeHologramChromeView.playPauseControl(for: .paused)?.label == "Resume lesson")
        #expect(VisualizeHologramChromeView.playPauseControl(for: .finished) == nil)
        #expect(VisualizeHologramChromeView.playPauseControl(for: .idle) == nil)
    }

    @Test @MainActor func aNarratingLessonKeepsTheHandsFreeMicrophoneClosed() async throws {
        let clock = FakeLessonClock()
        let log = EventLog()
        let speaker = FakeLessonSpeaker(clock: clock, log: log)
        let presenter = VisualizePresenter()
        defer { presenter.close(); clock.releaseAll() }
        #expect(!presenter.isLessonNarrating)
        #expect(presenter.presentSample(slug: "bicycle", speaker: speaker, clock: clock))
        #expect(presenter.isLessonNarrating)
        await clock.run(until: { presenter.lessonPhase == .finished })
        #expect(!presenter.isLessonNarrating)
    }

    // MARK: 4. Muted output

    @Test @MainActor func aSpeakerThatNeverStartsKeepsTheLineUpForItsMutedDurationThenFinishes() async throws {
        let clock = FakeLessonClock()
        let log = EventLog()
        let speaker = NeverStartingSpeaker()
        defer { clock.releaseAll() }
        let narrator = VisualizeLessonNarrator(
            speaker: speaker,
            clock: clock,
            hooks: VisualizeLessonNarrator.Hooks(
                seekBeat: { log.add("seek \($0)", at: clock.now) },
                revealLabel: { _, _ in },
                clearLabels: {},
                pauseStage: {},
                finished: { log.add("finished", at: clock.now) }
            )
        )
        let line = "This line has about twelve words in it so the muted wait is long enough to measure."
        narrator.appendBeats([.init(narration: line, labels: [])])
        narrator.endBeatStream()
        narrator.start(introText: nil)
        narrator.stageReady()
        await clock.run(until: { log.time(of: "finished") != nil })
        let seek = try #require(log.time(of: "seek 0"))
        let finished = try #require(log.time(of: "finished"))
        let muted = VisualizeLessonTiming.mutedSpeechDuration(forText: line)
        #expect(muted > 3)
        #expect(finished - seek >= VisualizeLessonNarrator.audioStartTimeoutSeconds + muted - 0.001)
    }

    // MARK: 5 and 6. Key window and Esc

    @Test @MainActor func clickingThePanelDoesNotMakeItKeyUnlessAFieldNeedsIt() {
        let panel = VisualizeHologramPanel()
        defer { panel.close() }
        panel.show { Color.clear }
        let window = panel.window
        #expect(window?.becomesKeyOnlyIfNeeded == true)
        let host = VisualizeSCNHostView(frame: NSRect(x: 0, y: 0, width: 200, height: 200))
        defer { host.dispose() }
        #expect(host.needsPanelToBecomeKey == false)
    }

    @Test @MainActor func escapeIsDeliveredAsCloseWhenKeyOrHoveredAndAsPauseVoiceOtherwise() {
        let panel = VisualizeHologramPanel()
        var delivered: [VisualizeHologramPanel.EscapeOutcome] = []
        panel.onEscape = { delivered.append($0) }

        #expect(panel.handleEscape(panelIsKey: true) == true, "Esc is consumed when it closes the lesson")
        #expect(delivered == [.close])

        delivered = []
        panel.pointerHover.update(mouseLocation: CGPoint(x: 10, y: 10), panelFrame: CGRect(x: 0, y: 0, width: 100, height: 100))
        #expect(panel.handleEscape(panelIsKey: false) == true)
        #expect(delivered == [.close])

        delivered = []
        panel.pointerHover.update(mouseLocation: CGPoint(x: 500, y: 500), panelFrame: CGRect(x: 0, y: 0, width: 100, height: 100))
        #expect(panel.handleEscape(panelIsKey: false) == false, "another Zeus window still gets its Esc")
        #expect(delivered == [.pauseVoice])
    }

    // MARK: 7 and 9. Ending a lesson, and one SceneKit host at a time

    @Test @MainActor func aLessonThatEndsWithoutClosingHidesTheHologram() async throws {
        let clock = FakeLessonClock()
        let log = EventLog()
        let speaker = FakeLessonSpeaker(clock: clock, log: log)
        let presenter = VisualizePresenter()
        defer { presenter.close(); clock.releaseAll() }
        #expect(presenter.presentSample(slug: "bicycle", speaker: speaker, clock: clock))
        await clock.run(until: { presenter.lessonSeekLog.count >= 2 })
        #expect(presenter.isHologramPanelVisible)

        presenter.stop(hide: false)
        #expect(!presenter.isLessonActive)
        #expect(!presenter.isHologramPanelVisible)
        #expect(!presenter.isHologramContentMounted)
    }

    @Test @MainActor func switchingSurfacesLeavesOnlyOneSceneKitHostMounted() async throws {
        let clock = FakeLessonClock()
        let log = EventLog()
        let speaker = FakeLessonSpeaker(clock: clock, log: log)
        let presenter = VisualizePresenter()
        defer { presenter.close(); clock.releaseAll() }
        #expect(presenter.presentSample(slug: "jetengine", speaker: speaker, clock: clock))
        #expect(presenter.isHologramContentMounted)
        #expect(!presenter.isStageContentMounted)

        presenter.switchPresentation(to: .studio)
        #expect(presenter.isStageContentMounted)
        #expect(!presenter.isHologramContentMounted)

        presenter.switchPresentation(to: .hologram)
        #expect(presenter.isHologramContentMounted)
        #expect(!presenter.isStageContentMounted)
    }

    // MARK: 8. Instant built-ins stay instant

    @Test(arguments: ["how can a Tesla fly", "how does a jet engine work"])
    @MainActor func aBuiltInTopicOpensInTheHologramWithItsNarratedBeatsAndNeverCallsTheModel(topic: String) async throws {
        try #require(VisualizeRouter.isLessonAsk(topic))
        let builtin = try #require(VisualizeBuiltinScenes.matchBuiltin(for: topic))
        let brain = RecordingLessonBrain(chunks: slowLessonChunks)
        let presenter = VisualizePresenter()
        defer { presenter.close() }
        let result = await presenter.presentLesson(
            topic: topic,
            candidates: [(engine: BrainEngineID.anthropicAPI, id: "fake", provider: brain as BrainProvider)]
        )
        #expect(result.usedBuiltin)
        #expect(result.spoken == builtin.combinedNarration)
        #expect(brain.requests.isEmpty)
        #expect(presenter.isLessonActive)
        #expect(presenter.presentation == .hologram)
        #expect(presenter.isHologramContentMounted)
        #expect(!presenter.isStageContentMounted)
        let deadline = ContinuousClock.now + .seconds(30)
        while presenter.lessonSeekLog.isEmpty, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(presenter.lessonSeekLog.first == 0)
        #expect(presenter.lessonCaption == builtin.steps.first?.narration)
    }

    @Test @MainActor func unrelatedChatHistoryKeepsABuiltInAndARefinementOfTheSceneOnScreenDoesNot() async throws {
        let brain = RecordingLessonBrain(chunks: slowLessonChunks)
        let candidates = [(engine: BrainEngineID.anthropicAPI, id: "fake", provider: brain as BrainProvider)]
        let history = [Exchange(user: "What is on my calendar", assistant: "Nothing today.")]
        let context = VisualizeContext(
            recentExchanges: [VisualizeContext.ExchangeSnippet(user: "What is on my calendar", assistant: "Nothing today.")]
        )
        let presenter = VisualizePresenter()
        defer { presenter.close() }

        let lesson = await presenter.presentLesson(
            topic: "how does a jet engine work", candidates: candidates, context: context, history: history
        )
        #expect(lesson.usedBuiltin)

        let studio = await presenter.presentLive(
            topic: "how can a Tesla fly", candidates: candidates, context: context, history: history
        )
        #expect(studio.usedBuiltin)
        #expect(brain.requests.isEmpty)

        _ = await presenter.presentLive(
            topic: "zoom in on the flying Tesla", candidates: candidates, context: context, history: history
        )
        #expect(!brain.requests.isEmpty, "a refinement of the scene on screen goes to the model")
    }

    // MARK: 12. A hidden base mount keeps its transform for its children

    @Test @MainActor func aBaseMountInTheHologramIsAnInvisibleTransformNodeSoChildrenKeepItsOffset() throws {
        let ndjson = #"""
        {"op":"header","engine":"A","mode":"lesson","presentation":"hologram","title":"Mounted"}
        {"op":"step","id":"s1","label":"01","narration":"One."}
        {"op":"part","id":"deck","kind":"baseMount","pos":[0,-0.5,0],"size":[4,0.1,3],"tone":"clayDark"}
        {"op":"part","id":"post","kind":"boxPlate","parent":"deck","pos":[0,0.5,0],"size":[0.2,1,0.2],"tone":"clayMid"}
        """#
        let scene = try parsedScene(ndjson)
        let host = VisualizeSCNHostView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
        defer { host.dispose() }
        host.presentation = .hologram
        for _ in 0..<12 { synced(host, scene: scene, dt: 0.05) }
        let deck = try #require(host.node(forPartID: "deck"))
        #expect(deck.geometry == nil)
        #expect(!host.hasFloorOrShadowGeometry)
        let post = try #require(host.node(forPartID: "post"))
        #expect(abs(post.worldPosition.y - 0.0) < 0.001, "the post sits at deck (-0.5) plus its own 0.5")
    }
}
