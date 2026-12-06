import Foundation

/// One explanation the player can admit. The Roadster fixture is one plan. Other requests build
/// their own plans through `ExplainSceneBuilder` and use the same player.
public struct ExplainScenePlan: Equatable, Sendable {
    public var request: String
    public var sessionID: UUID
    public var turnID: UUID
    public var sceneID: UUID
    public var canvas: ExplanationSize2
    public var events: [ExplanationEvent]
    public var phrases: [PhraseSpan]
    public var alignment: [String: [ExplanationAlignmentMark]]
    public var subject: String
    public var asked: String

    public init(request: String, sessionID: UUID, turnID: UUID, sceneID: UUID, canvas: ExplanationSize2,
                events: [ExplanationEvent], phrases: [PhraseSpan],
                alignment: [String: [ExplanationAlignmentMark]] = [:], subject: String, asked: String) {
        self.request = request
        self.sessionID = sessionID
        self.turnID = turnID
        self.sceneID = sceneID
        self.canvas = canvas
        self.events = events
        self.phrases = phrases
        self.alignment = alignment
        self.subject = subject
        self.asked = asked
    }
}

/// Turns an explanation request into path, arrow, card, and highlight marks.
///
/// This is a local sketch, not a model call and not the Roadster golden script. The golden
/// `RoadsterFixture` events stay the regression for that one story. A different request gets a
/// different subject and does not reuse the ramp-jump copy.
public enum ExplainSceneBuilder {
    public static let canvas = ExplanationSize2(width: 1280, height: 720)
    public static let sessionID = UUID(uuidString: "10000000-0000-4000-8000-0000000000c1")!
    public static let turnID = UUID(uuidString: "30000000-0000-4000-8000-0000000000c1")!
    public static let sceneID = UUID(uuidString: "20000000-0000-4000-8000-0000000000c1")!
    public static let followTurnID = UUID(uuidString: "30000000-0000-4000-8000-0000000000c2")!
    public static let arrowScale = 1.5

    /// Nil when the words are not an explanation: a command, a bare "explain", or no subject.
    /// `words` are OCR boxes the caller already read. Only a granted box can move the subject
    /// highlight onto that word. An empty list keeps the sketch where it was.
    public static func plan(for request: String, sessionID: UUID = sessionID, turnID: UUID = turnID,
                            sceneID: UUID = sceneID, words: [OCRWordBox] = []) -> ExplainScenePlan? {
        guard let parsed = parse(request) else { return nil }
        let landing = OCRWordPlacement.explainLanding(query: parsed.subject, words: words,
                                                     canvasWidth: canvas.width, canvasHeight: canvas.height)
        let built = beats(subject: parsed.subject, asked: parsed.asked, contrast: parsed.contrast, landing: landing)
        let events = built.beats.enumerated().map { index, beat in
            ExplanationEvent(sessionID: sessionID, turnID: turnID, sceneID: sceneID, sequence: index,
                             baseRevision: index, revision: index + 1, beatID: beat.id,
                             speech: .init(chunkID: "\(beat.id)-speech", text: beat.speech),
                             cues: beat.cues.map { cue in
                                 ExplanationCue(id: cue.id, anchor: cue.anchor, operations: cue.operations)
                             },
                             isFinal: index == built.beats.count - 1)
        }
        let phrases = built.beats.map { PhraseSpan(beatID: $0.id, duration: 2) }
        return ExplainScenePlan(request: request, sessionID: sessionID, turnID: turnID, sceneID: sceneID,
                                canvas: canvas, events: events, phrases: phrases,
                                alignment: built.alignment, subject: parsed.subject, asked: parsed.asked)
    }

    /// Patches one named mark. A larger arrow scales that arrow. Hide and recolor work on any named
    /// mark. A tie or a missing name returns nil and does not rebuild the other marks.
    public static func followUp(_ request: String, on scene: ExplanationScene, turnID: UUID = followTurnID,
                                baseRevision: Int) -> ExplanationEvent? {
        let key = normalize(request)
        let operation: ExplanationOperation
        let beat: String
        let speech: String
        if key.contains("larger"), key.contains("arrow") {
            guard let arrow = namedArrow(in: scene, request: key) else { return nil }
            var transform = arrow.transform
            transform.scale = .init(x: transform.scale.x * arrowScale, y: transform.scale.y * arrowScale, z: 1)
            operation = .update(id: arrow.id, patch: .init(transform: transform))
            beat = "larger-arrow"
            speech = "Make the arrow larger."
        } else if key.contains("hide") {
            guard let object = namedObject(in: scene, request: key, kind: kindHint(key)) else { return nil }
            var style = object.style
            style.opacity = 0
            operation = .update(id: object.id, patch: .init(style: style))
            beat = "hide-mark"
            speech = "Hide that mark."
        } else if let color = color(in: key) {
            guard let object = namedObject(in: scene, request: key, kind: kindHint(key)) else { return nil }
            operation = .recolor(id: object.id, color: color)
            beat = "recolor-mark"
            speech = "Recolor that mark."
        } else {
            return nil
        }
        return ExplanationEvent(sessionID: scene.sessionID, turnID: turnID, sceneID: scene.sceneID, sequence: 0,
                               baseRevision: baseRevision, revision: baseRevision + 1, beatID: beat,
                               speech: .init(chunkID: "\(beat)-speech", text: speech),
                               cues: [.init(id: "edit", operations: [operation])], isFinal: true)
    }

    private struct Parsed {
        var subject: String
        var asked: String
        var contrast: (String, String)?
    }

    private struct CueDraft {
        var id: String
        var anchor: ExplanationAnchor
        var operations: [ExplanationOperation]
    }

    private struct Beat {
        var id: String
        var speech: String
        var cues: [CueDraft]
    }

    private static let leads = [
        "explain how ", "explain why ", "how could ", "how does ", "how do ", "how would ",
        "why does ", "why do ", "what is ", "what are ", "describe ", "explain ",
    ]

    private static func parse(_ request: String) -> Parsed? {
        let key = normalize(request)
        guard key.count <= 240, let lead = leads.first(where: { key.hasPrefix($0) }) else { return nil }
        var rest = String(key.dropFirst(lead.count))
        guard !rest.isEmpty else { return nil }
        var contrast: (String, String)?
        for separator in [" versus ", " vs ", " rather than "] {
            let parts = rest.components(separatedBy: separator)
            if parts.count == 2, let left = clip(stripArticle(parts[0])), let right = clip(stripArticle(parts[1])) {
                contrast = (left, right)
                rest = parts[0]
                break
            }
        }
        var asked = lastWord(rest)
        if let range = rest.range(of: " appear to ") {
            let before = String(rest[..<range.lowerBound])
            asked = clip(String(rest[range.upperBound...]), limit: 24) ?? asked
            rest = before
        }
        guard let subject = clip(stripArticle(rest)) else { return nil }
        return Parsed(subject: subject, asked: asked ?? subject, contrast: contrast)
    }

    private static func beats(subject: String, asked: String, contrast: (String, String)?,
                              landing: OCRExplainLanding?) -> (beats: [Beat], alignment: [String: [ExplanationAlignmentMark]]) {
        let steps = steps(subject: subject, asked: asked)
        let line = pathPoints(steps.count)
        let spokenSteps = steps.joined(separator: " then ")
        let pathSpeech = "The steps are \(spokenSteps)."
        let subjectSpeech = "This sketch is about \(subject). The shapes are an illustration, not a measurement."
        let arrowSpeech = "The arrow marks the direction of the question. The drawing does not prove that the end happens."
        let closeSpeech: String
        let closeOps: [ExplanationOperation]
        if let contrast {
            closeSpeech = "Two cards name \(contrast.0) and \(contrast.1). Neither card is proof."
            let y = closeY(landing)
            closeOps = [
                card("contrast-left", 80, y, contrast.0, "Left side of the contrast."),
                card("contrast-right", 440, y, contrast.1, "Right side of the contrast."),
            ]
        } else {
            closeSpeech = "The card names the question. It is not evidence about a measured result."
            closeOps = [card("closing-card", 80, closeY(landing), "sketch", "Closing card. The sketch is not a measurement.")]
        }
        let start = line[0]
        let end = line[line.count - 1]
        let bodyX = landing?.highlight.x ?? 80
        let bodyY = landing?.highlight.y ?? 140
        let bodyW = landing?.highlight.width ?? 320
        let bodyH = landing?.highlight.height ?? 72
        let cardX = landing?.card.x ?? 80
        let cardY = landing?.card.y ?? 36
        let subjectLine = landing == nil
            ? subjectSpeech
            : subjectSpeech + " The highlight sits on the word read from the screen."
        var pathCues = [
            CueDraft(id: "path-show", anchor: .start, operations: [
                path("mechanism-path", line, "Path for \(subject)."),
                reveal("mechanism-path"),
            ]),
        ]
        var marks: [ExplanationAlignmentMark] = []
        for (index, step) in steps.enumerated() where index < line.count {
            let wordIndex = 3 + index * 2
            let onset = 0.15 + Double(index) * 0.4
            marks.append(ExplanationAlignmentMark(wordIndex: wordIndex, start: onset, end: onset + 0.25))
            let point = line[index]
            pathCues.append(CueDraft(id: "step-\(index + 1)-show", anchor: .word(wordIndex), operations: [
                card("step-\(index + 1)", point.x, point.y + 28, step, "Step \(step).", width: 120, height: 36),
            ]))
        }
        let beats = [
            Beat(id: "subject", speech: subjectLine, cues: [
                CueDraft(id: "subject-show", anchor: .start, operations: [
                    box("subject-body", bodyX, bodyY, bodyW, bodyH, "Subject \(subject)."),
                    highlight("subject-highlight", bodyX, bodyY, bodyW, bodyH, "Highlight around \(subject)."),
                    card("subject-card", cardX, cardY, clip(subject, limit: 28) ?? subject, "Card naming \(subject)."),
                ]),
            ]),
            Beat(id: "path", speech: pathSpeech, cues: pathCues),
            Beat(id: "arrow", speech: arrowSpeech, cues: [
                CueDraft(id: "arrow-show", anchor: .start, operations: [
                    arrow("direction-arrow", pt(start.x, start.y + 70), pt(end.x, start.y + 70), "Arrow for \(subject)."),
                    reveal("direction-arrow"),
                    label("direction-label", end.x + 16, start.y + 48, asked, "Label for the asked end."),
                ]),
            ]),
            Beat(id: "close", speech: closeSpeech, cues: [
                CueDraft(id: "close-show", anchor: .start, operations: closeOps),
            ]),
        ]
        return (beats, ["path-speech": marks])
    }

    /// Closing cards stay at y = 600 unless a granted word now occupies that band.
    private static func closeY(_ landing: OCRExplainLanding?) -> Double {
        guard let landing else { return 600 }
        let band = OCRRect(x: 80, y: 600, width: 720, height: 64)
        if !OCRWordPlacement.intersects(band, landing.highlight), !OCRWordPlacement.intersects(band, landing.card) {
            return 600
        }
        if landing.highlight.y >= 160 { return max(0, landing.highlight.y - 72) }
        return min(canvas.height - 64, landing.highlight.y + landing.highlight.height + 8)
    }

    /// Content words of the subject and the asked end, at most four. One word still yields a path.
    private static func steps(subject: String, asked: String) -> [String] {
        let stop: Set<String> = ["a", "an", "the", "to", "of", "and", "or", "for"]
        var unique: [String] = []
        for word in (subject + " " + asked).split(separator: " ").map(String.init) where !stop.contains(word) && !unique.contains(word) {
            unique.append(word)
            if unique.count == 4 { break }
        }
        if unique.isEmpty, let fallback = clip(subject, limit: 24) { return [fallback] }
        return unique
    }

    private static func pathPoints(_ count: Int) -> [ExplanationVector3] {
        let total = max(2, min(count, 4))
        return (0..<total).map { index in
            let x = 80.0 + Double(index) * 160
            let y = index % 2 == 0 ? 360.0 : 300.0
            return pt(x, y)
        }
    }

    /// Words other than the verb pick among arrows. A tie, or several unnamed arrows, does not guess.
    private static func namedArrow(in scene: ExplanationScene, request: String) -> ExplanationObject? {
        let arrows = scene.objects.values.filter { $0.geometry.kind == .arrow }
        guard !arrows.isEmpty else { return nil }
        let ignored: Set<String> = ["make", "the", "a", "an", "arrow", "larger", "please"]
        let hints = request.split(separator: " ").map(String.init).filter { !ignored.contains($0) }
        func score(_ object: ExplanationObject) -> Int {
            let hay = (object.id + " " + object.accessibleDescription).lowercased()
            return hints.reduce(0) { $0 + (hay.contains($1) ? 1 : 0) }
        }
        let best = arrows.map { ($0, score($0)) }.filter { $0.1 > 0 }.sorted { $0.1 > $1.1 }
        if let top = best.first, best.filter({ $0.1 == top.1 }).count == 1 { return top.0 }
        if !best.isEmpty { return nil }
        if arrows.count == 1 { return arrows.first }
        return arrows.first { $0.id == "direction-arrow" }
    }

    private static func kindHint(_ request: String) -> ExplanationGeometry.Kind? {
        if request.contains("arrow") { return .arrow }
        if request.contains("highlight") { return .highlight }
        if request.contains("card") { return .card }
        if request.contains("path") { return .path }
        return nil
    }

    private static func color(in request: String) -> ExplanationColor? {
        if request.contains("blue") { return .blue }
        if request.contains("green") { return .green }
        if request.contains("red") { return .red }
        if request.contains("orange") { return .orange }
        return nil
    }

    /// Hints pick one object. A kind word limits the search. A tie returns nil.
    private static func namedObject(in scene: ExplanationScene, request: String,
                                   kind: ExplanationGeometry.Kind?) -> ExplanationObject? {
        let pool = scene.objects.values.filter { kind == nil || $0.geometry.kind == kind }
        guard !pool.isEmpty else { return nil }
        let ignored: Set<String> = ["make", "the", "a", "an", "please", "hide", "card", "arrow", "highlight", "path",
                                    "blue", "green", "red", "orange"]
        let hints = request.split(separator: " ").map(String.init).filter { !ignored.contains($0) }
        func score(_ object: ExplanationObject) -> Int {
            let hay = (object.id + " " + (object.text ?? "") + " " + object.accessibleDescription).lowercased()
            return hints.reduce(0) { $0 + (hay.contains($1) ? 1 : 0) }
        }
        let best = pool.map { ($0, score($0)) }.filter { $0.1 > 0 }.sorted { $0.1 > $1.1 }
        if let top = best.first, best.filter({ $0.1 == top.1 }).count == 1 { return top.0 }
        if pool.count == 1, hints.isEmpty { return pool.first }
        return nil
    }

    private static func box(_ id: String, _ x: Double, _ y: Double, _ w: Double, _ h: Double, _ description: String) -> ExplanationOperation {
        object(id, .init(kind: .roundedRectangle, size: .init(x: w, y: h, z: 0), radius: 12),
               at: pt(x, y), text: nil, description: description)
    }

    private static func highlight(_ id: String, _ x: Double, _ y: Double, _ w: Double, _ h: Double, _ description: String) -> ExplanationOperation {
        object(id, .init(kind: .highlight, size: .init(x: w, y: h, z: 0), radius: 14),
               at: pt(x, y), text: nil, style: .init(lineWidth: 8), description: description)
    }

    private static func card(_ id: String, _ x: Double, _ y: Double, _ text: String, _ description: String,
                             width: Double = 280, height: Double = 64) -> ExplanationOperation {
        object(id, .init(kind: .card, size: .init(x: width, y: height, z: 0), radius: 12),
               at: pt(x, y), text: text, description: description)
    }

    private static func path(_ id: String, _ points: [ExplanationVector3], _ description: String) -> ExplanationOperation {
        object(id, .init(kind: .path, points: points), at: .zero, text: nil, reveal: 0, description: description)
    }

    private static func arrow(_ id: String, _ from: ExplanationVector3, _ to: ExplanationVector3, _ description: String) -> ExplanationOperation {
        object(id, .init(kind: .arrow, points: [from, to]), at: .zero, text: nil, reveal: 0,
               style: .init(fill: .orange, stroke: .orange, lineWidth: 3), description: description)
    }

    private static func label(_ id: String, _ x: Double, _ y: Double, _ text: String, _ description: String) -> ExplanationOperation {
        object(id, .init(kind: .label), at: pt(x, y), text: text, description: description)
    }

    private static func reveal(_ id: String) -> ExplanationOperation {
        .animate(id: id, animation: .init(property: .strokeReveal, to: .init(x: 1, y: 0, z: 0), duration: 0.5, curve: .easeInOut))
    }

    private static func object(_ id: String, _ geometry: ExplanationGeometry, at: ExplanationVector3, text: String?,
                              reveal: Double = 1, style: ExplanationStyle = .init(), description: String) -> ExplanationOperation {
        .create(ExplanationObject(id: id, geometry: geometry, transform: .init(position: at), style: style,
                                 text: text, accessibleDescription: description, reveal: reveal))
    }

    private static func pt(_ x: Double, _ y: Double) -> ExplanationVector3 { .init(x: x, y: y, z: 0) }

    private static func normalize(_ text: String) -> String {
        let scalars = text.lowercased().unicodeScalars.map { scalar -> Character in
            if scalar == "?" || scalar == "!" || scalar == "." || scalar == "," { return " " }
            return Character(scalar)
        }
        return String(scalars).split(separator: " ").joined(separator: " ")
    }

    private static func stripArticle(_ text: String) -> String {
        var words = text.split(separator: " ").map(String.init)
        if let first = words.first, ["a", "an", "the", "this"].contains(first) { words.removeFirst() }
        return words.joined(separator: " ")
    }

    private static func lastWord(_ text: String) -> String? {
        guard let word = text.split(separator: " ").last else { return nil }
        return clip(String(word), limit: 24)
    }

    private static func clip(_ text: String, limit: Int = 40) -> String? {
        let cleaned = text.unicodeScalars.filter { scalar in
            let value = scalar.value
            return (value >= 97 && value <= 122) || (value >= 48 && value <= 57) || scalar == " " || scalar == "-"
        }
        var result = String(String.UnicodeScalarView(cleaned)).split(separator: " ").joined(separator: " ")
        if result.count > limit {
            result = String(result.prefix(limit))
            if let space = result.lastIndex(of: " ") { result = String(result[..<space]) }
        }
        return result.isEmpty ? nil : result
    }
}

/// Admits any explanation plan on the stub playback clock. The Roadster golden events are one plan.
public struct ExplainScenePlayer: Equatable, Sendable {
    public var plan: ExplainScenePlan
    public var clock: FixturePlaybackClock
    public var reduceMotion: Bool
    public var staticFallback: Bool
    public private(set) var interruptedAt: Double?

    public init(plan: ExplainScenePlan, clock: FixturePlaybackClock = .init(), reduceMotion: Bool = false,
                staticFallback: Bool = false) {
        self.plan = plan
        self.clock = clock
        self.reduceMotion = reduceMotion
        self.staticFallback = staticFallback
    }

    public mutating func interrupt() {
        if interruptedAt == nil { interruptedAt = clock.sample.presentationTime }
    }

    public func schedule() throws -> [CueScheduleEntry] {
        try ExplainCueScheduler.schedule(events: plan.events, phrases: plan.phrases, alignment: plan.alignment,
                                 staticFallback: staticFallback)
    }

    public func admittedScene() throws -> ExplanationScene {
        let sample = audibleSample()
        let admitted = ExplainCueScheduler.admitted(try schedule(), at: sample)
        let admittedIDs = Set(admitted.map(\.cueID))
        var scene = ExplanationScene(sessionID: plan.sessionID, sceneID: plan.sceneID, canvasSize: plan.canvas)
        var blends: [Blend] = []
        for event in plan.events {
            for cue in event.cues where admittedIDs.contains(cue.id) {
                guard let entry = admitted.first(where: { $0.cueID == cue.id }) else { continue }
                for operation in cue.operations {
                    if case .animate(let id, let animation) = operation, let object = scene.objects[id] {
                        blends.append(Blend(id: id, property: animation.property, fromPosition: object.transform.position,
                                            fromReveal: object.reveal, fromOpacity: object.style.opacity,
                                            fromScale: object.transform.scale, to: animation.to,
                                            duration: animation.duration, curve: animation.curve, onset: entry.onset))
                    }
                    scene = try ExplanationSceneReducer.applyingOperations([operation], to: scene,
                                                                          resultingRevision: scene.revision + 1)
                }
            }
        }
        var latest: [String: Blend] = [:]
        for blend in blends { latest["\(blend.id).\(blend.property.rawValue)"] = blend }
        for blend in latest.values {
            let unit = reduceMotion ? 1.0 : ExplanationMotionBlend.unit(elapsed: sample.presentationTime - blend.onset,
                                                                       duration: blend.duration, curve: blend.curve)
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
        return VisualDrawFrame(marks: VisualPrimitiveRenderer.render(scene, reduceMotion: reduceMotion).marks,
                               admitted: ExplainCueScheduler.admitted(try schedule(), at: audibleSample()),
                               heldForBuffering: clock.sample.buffering)
    }

    private func audibleSample() -> PlaybackClockSample {
        var sample = clock.sample
        if let interruptedAt { sample.presentationTime = min(sample.presentationTime, interruptedAt) }
        return sample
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
