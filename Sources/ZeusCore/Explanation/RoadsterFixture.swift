import Foundation

/// Golden fixture A: how a Tesla Roadster could appear to fly.
///
/// The spoken beats separate a ramp jump (a ballistic arc) from a hypothetical hover
/// (downward air, upward reaction). Shapes are illustrative. No vehicle specification is stated,
/// and nothing here claims an ordinary Roadster has a verified hover capability.
///
/// Timing uses `FixturePlaybackClock`. Phrase chunks are the master boundaries. Two beats also
/// carry fixture word marks. That is not a live provider alignment.
public enum RoadsterFixture {
    public static let prompt = "How could a Tesla Roadster appear to fly?"
    public static let canvasWidth = 1280.0
    public static let canvasHeight = 720.0
    public static let sessionID = UUID(uuidString: "10000000-0000-4000-8000-0000000000a1")!
    public static let sceneID = UUID(uuidString: "20000000-0000-4000-8000-0000000000a1")!
    public static let buildTurnID = UUID(uuidString: "30000000-0000-4000-8000-0000000000a1")!
    public static let followTurnID = UUID(uuidString: "30000000-0000-4000-8000-0000000000a2")!
    public static let thrustScale = 1.75
    public static let climbsMark = (start: 0.30, end: 0.60)
    public static let leavesMark = (start: 1.00, end: 1.30)
    public static let arcMark = (start: 1.70, end: 2.00)
    public static let landsMark = (start: 2.40, end: 2.70)
    public static let labelMark = (start: 3.20, end: 3.50)
    public static let upwardMark = (start: 1.20, end: 1.55)
    public static let revealDuration = 0.50
    public static let moveDuration = 0.40

    public static let groundSpeech = "A car sits on the ground in this sketch. These shapes are illustrative, not a measured Roadster."
    public static let rampSpeech = "A ramp jump starts when the car climbs a slope. The line drawn now is that slope."
    public static let jumpSpeech = "The car climbs the ramp then leaves the ramp then follows the arc then lands now. The label says ramp jump."
    public static let hoverSpeech = "The next diagram is separate and is labeled hypothetical hover. It does not say this car has a hover capability."
    public static let airSpeech = "Downward arrows show air directed downward. This is a principle, not a vehicle test."
    public static let thrustSpeech = "Air pushed down produces an upward reaction force. The upward arrow is that force."
    public static let distinctionSpeech = "The ramp jump is a ballistic arc. Sustained hover stays hypothetical. Both diagrams remain."
    public static let followSpeech = "Make the upward arrow larger."
    public static let alignmentReport = RoadsterAlignmentReport(
        fixedAudio: "phrase chunks with fixture word marks",
        liveProvider: "not run",
        liveProviderReason: "No speech provider is configured in this harness. The fixed-audio run is the one that was measured.")

    public static let phrases: [PhraseSpan] = [
        .init(beatID: "ground", duration: 2),
        .init(beatID: "ramp", duration: 1.8),
        .init(beatID: "jump", duration: 4),
        .init(beatID: "hover", duration: 2),
        .init(beatID: "air", duration: 2.2),
        .init(beatID: "thrust", duration: 2.8),
        .init(beatID: "distinction", duration: 2),
    ]

    public static let carStart = pt(120, 472)
    public static let carClimbs = pt(300, 416)
    public static let carLeaves = pt(390, 336)
    public static let carApex = pt(550, 226)
    public static let carLands = pt(690, 472)
    public static let thrustCenter = pt(920, 350)

    public static func phraseStart(_ beatID: String) -> Double {
        var time = 0.0
        for phrase in phrases {
            if phrase.beatID == beatID { return time }
            time += phrase.duration
        }
        return time
    }

    public static var buildEvents: [ExplanationEvent] {
        [
            event(0, "ground", groundSpeech, [cue("ground-show", .start, groundOps)]),
            event(1, "ramp", rampSpeech, [cue("ramp-draw", .start, [
                shown("ramp", .init(kind: .path, points: [pt(280, 520), pt(460, 360)]), reveal: 0,
                      description: "Slope for the ramp jump."),
                reveal("ramp"),
            ])]),
            event(2, "jump", jumpSpeech, [
                cue("jump-climbs", .word(tokenIndex(jumpSpeech, "climbs")), [move("car", carClimbs)]),
                cue("jump-leaves", .word(tokenIndex(jumpSpeech, "leaves")), [move("car", carLeaves)]),
                cue("jump-arc", .word(tokenIndex(jumpSpeech, "arc")), [
                    shown("arc", .init(kind: .path, points: [pt(460, 360), pt(620, 250), pt(760, 496)]), reveal: 0,
                          description: "Ballistic arc after the car leaves the ramp."),
                    reveal("arc"),
                    move("car", carApex),
                ]),
                cue("jump-lands", .word(tokenIndex(jumpSpeech, "lands")), [move("car", carLands)]),
                cue("jump-label", .word(tokenIndex(jumpSpeech, "ramp", occurrence: 2)), [
                    card("ramp-card", pt(360, 70), .init(x: 220, y: 64, z: 0), "ramp jump",
                         "Label for the ramp jump."),
                ]),
            ]),
            event(3, "hover", hoverSpeech, [cue("hover-show", .start, [
                card("hover-card", pt(800, 70), .init(x: 300, y: 72, z: 0), "hypothetical hover",
                     "Separate diagram labeled hypothetical hover.",
                     scale: .init(x: 0.92, y: 0.92, z: 1)),
                .animate(id: "hover-card", animation: .init(property: .scale, to: .one, duration: 0.4, curve: .easeInOut)),
            ])]),
            event(4, "air", airSpeech, [cue("air-draw", .start, airflow)]),
            event(5, "thrust", thrustSpeech, [cue("thrust-up", .word(tokenIndex(thrustSpeech, "upward")), [
                shown("thrust", .init(kind: .arrow, points: [pt(0, 70), pt(0, -70)]),
                      at: thrustCenter, reveal: 0,
                      style: .init(fill: .orange, stroke: .orange, lineWidth: 3),
                      description: "Upward reaction force. Not a verified vehicle feature."),
                reveal("thrust"),
                shown("thrust-label", .init(kind: .label), at: pt(948, 260), text: "reaction force",
                      style: .init(opacity: 0),
                      description: "Label for the upward reaction force."),
                .animate(id: "thrust-label", animation: .init(property: .opacity, to: .init(x: 1, y: 0, z: 0),
                                                            duration: 0.4, curve: .linear)),
            ])]),
            event(6, "distinction", distinctionSpeech, [], final: true),
        ]
    }

    public static var alignment: [String: [ExplanationAlignmentMark]] {
        [
            "jump-speech": [
                mark(jumpSpeech, "climbs", climbsMark),
                mark(jumpSpeech, "leaves", leavesMark),
                mark(jumpSpeech, "arc", arcMark),
                mark(jumpSpeech, "lands", landsMark),
                mark(jumpSpeech, "ramp", labelMark, occurrence: 2),
            ],
            "thrust-speech": [mark(thrustSpeech, "upward", upwardMark)],
        ]
    }

    public static func audioChunks() -> [ExplanationAudioChunk] {
        phrases.map { phrase in
            let chunkID = "\(phrase.beatID)-speech"
            return ExplanationAudioChunk(id: audioID(phrase.beatID), sessionID: sessionID, turnID: buildTurnID,
                                         sceneID: sceneID, beatID: phrase.beatID, chunkID: chunkID,
                                         duration: phrase.duration, sampleRate: 24_000,
                                         alignment: alignment[chunkID] ?? [])
        }
    }

    public static func followUp(baseRevision: Int) -> ExplanationEvent {
        let larger = ExplanationTransform(position: thrustCenter, scale: .init(x: thrustScale, y: thrustScale, z: 1))
        return ExplanationEvent(sessionID: sessionID, turnID: followTurnID, sceneID: sceneID, sequence: 0,
                               baseRevision: baseRevision, revision: baseRevision + 1, beatID: "larger-arrow",
                               speech: .init(chunkID: "larger-arrow-speech", text: followSpeech),
                               cues: [.init(id: "larger", operations: [
                                .update(id: "thrust", patch: .init(transform: larger)),
                               ])], isFinal: true)
    }

    public static func tokenIndex(_ speech: String, _ word: String, occurrence: Int = 0) -> Int {
        var seen = 0
        for (index, token) in speech.split(separator: " ").map(String.init).enumerated() where token == word {
            if seen == occurrence { return index }
            seen += 1
        }
        preconditionFailure("missing \(word)")
    }

    private static func mark(_ speech: String, _ word: String, _ span: (start: Double, end: Double),
                             occurrence: Int = 0) -> ExplanationAlignmentMark {
        .init(wordIndex: tokenIndex(speech, word, occurrence: occurrence), start: span.start, end: span.end)
    }

    private static func audioID(_ beat: String) -> UUID {
        let suffix = ["ground": "01", "ramp": "02", "jump": "03", "hover": "04", "air": "05", "thrust": "06", "distinction": "07"]
        return UUID(uuidString: "40000000-0000-4000-8000-0000000000\(suffix[beat] ?? "00")")!
    }

    private static func event(_ sequence: Int, _ beat: String, _ speech: String, _ cues: [ExplanationCue],
                              final: Bool = false) -> ExplanationEvent {
        ExplanationEvent(sessionID: sessionID, turnID: buildTurnID, sceneID: sceneID, sequence: sequence,
                         baseRevision: sequence, revision: sequence + 1, beatID: beat,
                         speech: .init(chunkID: "\(beat)-speech", text: speech), cues: cues, isFinal: final)
    }

    private static func cue(_ id: String, _ anchor: ExplanationAnchor, _ ops: [ExplanationOperation]) -> ExplanationCue {
        .init(id: id, anchor: anchor, operations: ops)
    }

    private static var groundOps: [ExplanationOperation] {
        [
            .camera(.init(position: .init(x: 0, y: 3, z: 8), target: .zero, fieldOfView: 45)),
            .model(.settings(.init(caption: "Illustrative shapes, not a measured Roadster."))),
            .model(.part(.init(id: "ground", kind: .box, size: .init(x: 8, y: 0.12, z: 4),
                               transform: .init(position: .init(x: 0, y: -0.06, z: 0)),
                               accessibleDescription: "Flat ground under the illustrative car."))),
            .model(.part(.init(id: "roadster", kind: .recipe, recipe: .carShell,
                               accessibleDescription: "Illustrative car body. Not a measured Roadster."))),
            .model(.callout(.init(id: "car-label", text: "illustrative car", partID: "roadster",
                                  anchor: .init(x: 0, y: 1.5, z: 0)))),
            shown("ground-line", .init(kind: .underline, points: [pt(40, 520), pt(1180, 520)]),
                  description: "Ground line."),
            shown("car", .init(kind: .roundedRectangle, size: .init(x: 140, y: 48, z: 0), radius: 10),
                  at: carStart, description: "Illustrative car body on the ground."),
            shown("launch", .init(kind: .highlight, size: .init(x: 156, y: 64, z: 0), radius: 12),
                  at: pt(112, 464), description: "Highlight around the car at the start of the ramp jump."),
            shown("sketch-pill", .init(kind: .badge, radius: 18), at: pt(88, 430), text: "sketch",
                  description: "Pill labeling the sketch."),
        ]
    }

    private static var airflow: [ExplanationOperation] {
        [860.0, 920.0, 980.0].enumerated().flatMap { index, x -> [ExplanationOperation] in
            let id = "air-\(index + 1)"
            return [
                shown(id, .init(kind: .arrow, points: [pt(0, -60), pt(0, 60)]),
                      at: pt(x, 240), reveal: 0,
                      style: .init(fill: .blue, stroke: .blue, lineWidth: 3),
                      description: "Downward airflow."),
                reveal(id),
            ]
        }
    }

    private static func shown(_ id: String, _ geometry: ExplanationGeometry, at: ExplanationVector3 = .zero,
                              text: String? = nil, reveal: Double = 1, style: ExplanationStyle = .init(),
                              scale: ExplanationVector3 = .one, description: String) -> ExplanationOperation {
        .create(ExplanationObject(id: id, geometry: geometry, transform: .init(position: at, scale: scale), style: style,
                                 text: text, accessibleDescription: description, reveal: reveal))
    }

    private static func card(_ id: String, _ at: ExplanationVector3, _ size: ExplanationVector3,
                             _ text: String, _ description: String, scale: ExplanationVector3 = .one) -> ExplanationOperation {
        shown(id, .init(kind: .card, size: size, radius: 12), at: at, text: text, scale: scale, description: description)
    }

    private static func reveal(_ id: String) -> ExplanationOperation {
        .animate(id: id, animation: .init(property: .strokeReveal, to: .init(x: 1, y: 0, z: 0),
                                         duration: revealDuration, curve: .easeInOut))
    }

    private static func move(_ id: String, _ to: ExplanationVector3) -> ExplanationOperation {
        .animate(id: id, animation: .init(property: .position, to: to, duration: moveDuration, curve: .linear))
    }

    private static func pt(_ x: Double, _ y: Double) -> ExplanationVector3 { .init(x: x, y: y, z: 0) }
}

/// Admits fixture cues on `FixturePlaybackClock` and samples the draw list.
public struct RoadsterPlayer: Equatable, Sendable {
    public var clock: FixturePlaybackClock
    public var reduceMotion: Bool
    public var staticFallback: Bool
    /// Future cues after this media time stay cancelled. Nil until `interrupt()`.
    public private(set) var interruptedAt: Double?

    public init(clock: FixturePlaybackClock = .init(), reduceMotion: Bool = false, staticFallback: Bool = false) {
        self.clock = clock
        self.reduceMotion = reduceMotion
        self.staticFallback = staticFallback
    }

    public mutating func interrupt() {
        if interruptedAt == nil { interruptedAt = clock.sample.presentationTime }
    }

    private func audibleSample() -> PlaybackClockSample {
        var sample = clock.sample
        if let interruptedAt { sample.presentationTime = min(sample.presentationTime, interruptedAt) }
        return sample
    }

    public func schedule() throws -> [CueScheduleEntry] {
        try CueScheduler.schedule(events: RoadsterFixture.buildEvents, phrases: RoadsterFixture.phrases,
                                 alignment: RoadsterFixture.alignment, staticFallback: staticFallback)
    }

    public func admittedScene() throws -> ExplanationScene {
        let schedule = try schedule()
        let admitted = CueScheduler.admitted(schedule, at: audibleSample())
        let admittedIDs = Set(admitted.map(\.cueID))
        var scene = ExplanationScene(sessionID: RoadsterFixture.sessionID, sceneID: RoadsterFixture.sceneID,
                                     canvasSize: .init(width: RoadsterFixture.canvasWidth, height: RoadsterFixture.canvasHeight))
        var blends: [Blend] = []
        for event in RoadsterFixture.buildEvents {
            for cue in event.cues where admittedIDs.contains(cue.id) {
                guard let entry = admitted.first(where: { $0.cueID == cue.id }) else { continue }
                for operation in cue.operations {
                    if case .animate(let id, let animation) = operation, let object = scene.objects[id] {
                        blends.append(Blend(id: id, property: animation.property, fromPosition: object.transform.position,
                                            fromReveal: object.reveal, fromOpacity: object.style.opacity,
                                            fromScale: object.transform.scale, to: animation.to, duration: animation.duration,
                                            curve: animation.curve, onset: entry.onset))
                    }
                    scene = try ExplanationSceneReducer.applyingOperations([operation], to: scene,
                                                                          resultingRevision: scene.revision + 1)
                }
            }
        }
        let time = audibleSample().presentationTime
        var latest: [String: Blend] = [:]
        for blend in blends { latest["\(blend.id).\(blend.property.rawValue)"] = blend }
        for blend in latest.values {
            let elapsed = time - blend.onset
            let unit = reduceMotion ? 1.0 : ExplanationMotionBlend.unit(elapsed: elapsed, duration: blend.duration, curve: blend.curve)
            guard unit < 1, var object = scene.objects[blend.id] else { continue }
            switch blend.property {
            case .position:
                object.transform.position = ExplanationMotionBlend.vector(blend.fromPosition, blend.to, unit: unit)
            case .strokeReveal:
                object.reveal = blend.fromReveal + (blend.to.x - blend.fromReveal) * unit
            case .opacity:
                object.style.opacity = blend.fromOpacity + (blend.to.x - blend.fromOpacity) * unit
            case .scale:
                object.transform.scale = ExplanationMotionBlend.vector(blend.fromScale, blend.to, unit: unit)
            case .rotation:
                break
            }
            scene.objects[blend.id] = object
        }
        return scene
    }

    public func frame() throws -> VisualDrawFrame {
        let scene = try admittedScene()
        var frame = VisualPrimitiveRenderer.render(scene, reduceMotion: reduceMotion)
        frame = VisualDrawFrame(marks: frame.marks,
                               admitted: CueScheduler.admitted(try schedule(), at: audibleSample()),
                               heldForBuffering: clock.sample.buffering)
        return frame
    }

    private struct Blend: Equatable, Sendable {
        var id: String
        var property: ExplanationAnimation.Property
        var fromPosition: ExplanationVector3
        var fromReveal: Double
        var fromOpacity: Double
        var fromScale: ExplanationVector3
        var to: ExplanationVector3
        var duration: Double
        var curve: ExplanationAnimation.Curve
        var onset: Double
    }
}
