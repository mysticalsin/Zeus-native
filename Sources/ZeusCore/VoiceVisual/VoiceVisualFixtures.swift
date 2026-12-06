import Foundation

/// Wire form of a validated event. Round-trips through `VoiceVisualDecoder`.
public enum VoiceVisualEncoder {
    public static func json(_ event: VoiceVisualEvent) throws -> String {
        let data = try JSONSerialization.data(withJSONObject: wire(event), options: [.sortedKeys])
        guard data.count <= VoiceVisualLimits.maxEventBytes, let text = String(data: data, encoding: .utf8) else {
            throw VoiceVisualFailure.oversized("event")
        }
        return text
    }

    private static func wire(_ event: VoiceVisualEvent) -> [String: Any] {
        var object: [String: Any] = [
            "v": event.version,
            "sessionId": event.sessionId,
            "turnId": event.turnId,
            "generationId": event.generationId,
            "seq": event.sequence,
            "type": event.type.rawValue,
        ]
        if let payload = wirePayload(event.payload, type: event.type) {
            object["payload"] = payload
        }
        return object
    }

    private static func wirePayload(_ payload: VoiceVisualPayload, type: VoiceVisualEventType) -> [String: Any]? {
        switch payload {
        case .none:
            return nil
        case .text(let text, let phraseId):
            var body: [String: Any] = type == .cancellation ? ["reason": text] : ["text": text]
            if let phraseId { body["phraseId"] = phraseId }
            return body
        case .groundedTarget(let id, let revision):
            return ["targetId": id, "captureRevision": revision]
        case .audioMetadata(let phraseId, let rate, let count):
            return ["phraseId": phraseId, "sampleRate": rate, "sampleCount": count]
        case .audioReference(let assetId):
            return ["assetId": assetId]
        case .alignment(let phraseId, let start, let count):
            return ["phraseId": phraseId, "startSample": start, "sampleCount": count]
        case .cue(let cue):
            var body: [String: Any] = [
                "cueId": cue.cueId,
                "clock": VoiceVisualSchema.clock,
                "atMs": cue.atMs,
                "durationMs": cue.durationMs,
                "ops": cue.ops.map(wireOp),
            ]
            if let phraseId = cue.phraseId { body["phraseId"] = phraseId }
            return body
        case .assetStatus(let assetId, let status):
            return ["assetId": assetId, "status": status]
        case .approval(let state):
            return ["state": state]
        case .error(let code):
            return ["code": code]
        }
    }

    private static func wireOp(_ op: VoiceVisualOp) -> [String: Any] {
        switch op {
        case .upsert(let object):
            return ["op": "upsert", "object": wireObject(object)]
        case .patch(let id, let expected, let text, let stroke, let width, let radius, let opacity):
            var body: [String: Any] = ["op": "patch", "id": id, "expectedRevision": expected]
            if let text { body["text"] = text }
            if let stroke { body["stroke"] = stroke }
            if let width { body["strokeWidthPt"] = width }
            if let radius { body["cornerRadiusPt"] = radius }
            if let opacity { body["opacity"] = opacity }
            return body
        case .remove(let id, let expected):
            return ["op": "remove", "id": id, "expectedRevision": expected]
        case .clearScope(let scope):
            return ["op": "clearScope", "scope": scope.rawValue]
        case .reveal(let id, let duration):
            return ["op": "reveal", "objectId": id, "durationMs": duration]
        case .fade(let id, let duration):
            return ["op": "fade", "objectId": id, "durationMs": duration]
        case .move(let id, let duration):
            return ["op": "move", "objectId": id, "durationMs": duration]
        case .rotate(let id, let duration):
            return ["op": "rotate", "objectId": id, "durationMs": duration]
        case .scale(let id, let duration, let factor):
            return ["op": "scale", "objectId": id, "durationMs": duration, "factor": factor]
        case .pulse(let id, let duration):
            return ["op": "pulse", "objectId": id, "durationMs": duration]
        }
    }

    private static func wireObject(_ object: VoiceVisualObject) -> [String: Any] {
        var body: [String: Any] = [
            "id": object.id,
            "revision": object.revision,
            "owner": object.owner.rawValue,
            "scope": object.scope.rawValue,
            "kind": object.kind.rawValue,
            "zOrder": object.zOrder,
            "accessibleDescription": object.accessibleDescription,
        ]
        if let anchor = object.anchor { body["anchor"] = wireAnchor(anchor) }
        if let style = object.style {
            body["style"] = [
                "stroke": style.stroke,
                "strokeWidthPt": style.strokeWidthPt,
                "cornerRadiusPt": style.cornerRadiusPt,
                "opacity": style.opacity,
            ]
        }
        if let text = object.text { body["text"] = text }
        if let points = object.points { body["points"] = points.map { ["u": $0.u, "v": $0.v] } }
        if let values = object.values { body["values"] = values }
        if let units = object.units { body["units"] = units }
        if let assetId = object.assetId { body["assetId"] = assetId }
        if let provenance = object.provenance { body["provenance"] = provenance }
        if object.generated { body["generated"] = true }
        if let transform = object.transform {
            body["transform"] = ["x": transform.x, "y": transform.y, "z": transform.z, "rotation": transform.rotation, "scale": transform.scale]
        }
        return body
    }

    private static func wireAnchor(_ anchor: VoiceVisualAnchor) -> [String: Any] {
        switch anchor.kind {
        case .target:
            return ["kind": "target", "targetId": anchor.targetId ?? "", "captureRevision": anchor.captureRevision ?? 0]
        case .normalized:
            return ["kind": "normalized", "u": anchor.u ?? 0, "v": anchor.v ?? 0]
        }
    }
}

/// Holds a short run of out-of-order events. A gap wider than the window asks for a snapshot
/// and does not apply a partial scene.
public enum VoiceVisualReorderStep: Equatable, Sendable {
    case ready([VoiceVisualEvent])
    case waiting
    case needsSnapshot
}

public struct VoiceVisualReorderWindow: Equatable, Sendable {
    public private(set) var nextSequence: Int
    private var pending: [Int: VoiceVisualEvent]

    public init(nextSequence: Int = 0) {
        self.nextSequence = nextSequence
        self.pending = [:]
    }

    public mutating func push(_ event: VoiceVisualEvent) throws -> VoiceVisualReorderStep {
        if event.sequence < nextSequence { return .ready([]) }
        if event.sequence >= nextSequence + VoiceVisualLimits.reorderCapacity { return .needsSnapshot }
        if let prior = pending[event.sequence] {
            guard prior == event else { throw VoiceVisualFailure.conflictingDuplicate }
        } else {
            pending[event.sequence] = event
        }
        var ready: [VoiceVisualEvent] = []
        while let next = pending.removeValue(forKey: nextSequence) {
            ready.append(next)
            nextSequence += 1
        }
        return ready.isEmpty ? .waiting : .ready(ready)
    }
}

/// One sample object for every kind. Renderers and fixtures start from these shapes.
public enum VoiceVisualKindCatalog {
    public static func sample(_ kind: VoiceVisualKind) -> VoiceVisualObject {
        let anchor = VoiceVisualAnchor(kind: .normalized, u: 0.4, v: 0.4)
        let line = [VoiceVisualPoint(u: 0.2, v: 0.7), VoiceVisualPoint(u: 0.8, v: 0.3)]
        let transform = VoiceVisualTransform(x: 0, y: 0, z: 0, rotation: 0, scale: 1)
        switch kind {
        case .point, .ring, .frame, .highlight:
            return VoiceVisualObject(id: kind.rawValue, revision: 1, owner: .assistant, scope: .turn, kind: kind,
                                      anchor: anchor, accessibleDescription: kind.rawValue)
        case .label, .badge, .pill:
            return VoiceVisualObject(id: kind.rawValue, revision: 1, owner: .assistant, scope: .turn, kind: kind,
                                      anchor: anchor, text: kind.rawValue, accessibleDescription: kind.rawValue)
        case .path, .underline:
            return VoiceVisualObject(id: kind.rawValue, revision: 1, owner: .assistant, scope: .turn, kind: kind,
                                      points: line, accessibleDescription: kind.rawValue)
        case .arrow, .connector:
            return VoiceVisualObject(id: kind.rawValue, revision: 1, owner: .assistant, scope: .turn, kind: kind,
                                      points: line, accessibleDescription: kind.rawValue)
        case .card:
            return VoiceVisualObject(id: kind.rawValue, revision: 1, owner: .assistant, scope: .turn, kind: kind,
                                      text: "card", accessibleDescription: "card")
        case .chart:
            return VoiceVisualObject(id: kind.rawValue, revision: 1, owner: .assistant, scope: .turn, kind: kind,
                                      values: [1, 2], units: "m", provenance: "example", accessibleDescription: "example chart")
        case .image:
            return VoiceVisualObject(id: kind.rawValue, revision: 1, owner: .assistant, scope: .turn, kind: kind,
                                      assetId: "approved-photo", generated: false, accessibleDescription: "photo")
        case .box, .sphere, .cylinder, .cone, .plane:
            return VoiceVisualObject(id: kind.rawValue, revision: 1, owner: .assistant, scope: .turn, kind: kind,
                                      transform: transform, accessibleDescription: kind.rawValue)
        }
    }

    public static func event(_ object: VoiceVisualObject, sequence: Int, sessionId: String = "s1", turnId: String = "t1", generationId: String = "g1") -> VoiceVisualEvent {
        VoiceVisualEvent(sessionId: sessionId, turnId: turnId, generationId: generationId, sequence: sequence, type: .visualCue,
                          payload: .cue(VoiceVisualCue(cueId: object.id, atMs: 0, durationMs: 300, ops: [.upsert(object)])))
    }
}

/// Trusted bounds for the Message Zeus composer. Coordinates come from the caller, not from an old screenshot.
public struct VoiceVisualComposerGrounding: Equatable, Sendable {
    public var targetId: String
    public var captureRevision: Int
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double
    public var cornerRadiusPt: Double
    public init(targetId: String, captureRevision: Int, x: Double, y: Double, width: Double, height: Double, cornerRadiusPt: Double) throws {
        guard !targetId.isEmpty, captureRevision >= 0, width > 0, height > 0, cornerRadiusPt >= 0,
              [x, y, width, height, cornerRadiusPt].allSatisfy(\.isFinite) else {
            throw VoiceVisualFailure.outOfRange("grounding")
        }
        self.targetId = targetId
        self.captureRevision = captureRevision
        self.x = x
        self.y = y
        self.width = width
        self.height = height
        self.cornerRadiusPt = cornerRadiusPt
    }
}

public struct VoiceVisualComposerOutline: Equatable, Sendable {
    public var stroke: String
    public var strokeWidthPt: Double
    public var cornerRadiusPt: Double
    public var offsetPt: Double
    public var pillText: String
    public var pillU: Double
    public var pillV: Double
    public var passiveClickThrough: Bool
    public var sendsMessage: Bool
    public var events: [VoiceVisualEvent]
}

/// Display-global rectangle. The outline stroke is this band minus the caller control.
public struct VoiceVisualComposerBand: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double
    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public func contains(x: Double, y: Double) -> Bool {
        x >= self.x && y >= self.y && x <= self.x + width && y <= self.y + height
    }
}

/// What a pointer does to the Message Zeus composer outline.
/// `capturedByOutline` stays false: the mark does not take the click.
/// `sendsMessage` stays false: the mark does not send.
/// `reachesComposer` is true only when the point is inside the caller bounds, so the click
/// can land on the composer underneath. A missing grounding does not invent a rectangle.
public struct VoiceVisualComposerPointer: Equatable, Sendable {
    public var capturedByOutline: Bool
    public var sendsMessage: Bool
    public var reachesComposer: Bool
    public var onStroke: Bool
    public var outlineShown: Bool
    public init(capturedByOutline: Bool, sendsMessage: Bool, reachesComposer: Bool, onStroke: Bool, outlineShown: Bool) {
        self.capturedByOutline = capturedByOutline
        self.sendsMessage = sendsMessage
        self.reachesComposer = reachesComposer
        self.onStroke = onStroke
        self.outlineShown = outlineShown
    }
}

/// Click-through policy for the Message Zeus composer outline.
/// Coordinates come from the caller. This does not read a screenshot, open a window, or send a message.
/// A live AppKit overlay and a measured edge error are outside this policy.
public enum VoiceVisualComposerClickThrough {
    public static func frame(grounding: VoiceVisualComposerGrounding, offset: Double = VoiceVisualComposerFixture.offsetPt) -> VoiceVisualComposerBand {
        VoiceVisualComposerBand(x: grounding.x - offset, y: grounding.y - offset,
                                width: grounding.width + offset * 2, height: grounding.height + offset * 2)
    }

    /// Distance from each control edge to the outer stroke. The four edges are the measurement.
    public static func edgeDeviationPt(grounding: VoiceVisualComposerGrounding, offset: Double = VoiceVisualComposerFixture.offsetPt) -> (median: Double, max: Double) {
        let band = frame(grounding: grounding, offset: offset)
        let edges = [
            grounding.x - band.x,
            (band.x + band.width) - (grounding.x + grounding.width),
            grounding.y - band.y,
            (band.y + band.height) - (grounding.y + grounding.height),
        ].sorted()
        return ((edges[1] + edges[2]) / 2, edges[3])
    }

    public static func resolve(x: Double, y: Double, grounding: VoiceVisualComposerGrounding?, displayWidth: Double, displayHeight: Double) -> VoiceVisualComposerPointer {
        let idle = VoiceVisualComposerPointer(capturedByOutline: false, sendsMessage: false, reachesComposer: false, onStroke: false, outlineShown: false)
        guard let grounding, displayWidth > 0, displayHeight > 0, displayWidth.isFinite, displayHeight.isFinite else { return idle }
        guard x.isFinite, y.isFinite else {
            return VoiceVisualComposerPointer(capturedByOutline: false, sendsMessage: false, reachesComposer: false, onStroke: false, outlineShown: true)
        }
        let onComposer = x >= grounding.x && y >= grounding.y && x <= grounding.x + grounding.width && y <= grounding.y + grounding.height
        let band = frame(grounding: grounding)
        let onStroke = band.contains(x: x, y: y) && !onComposer
        return VoiceVisualComposerPointer(capturedByOutline: false, sendsMessage: false, reachesComposer: onComposer,
                                           onStroke: onStroke, outlineShown: true)
    }
}

public enum VoiceVisualComposerFixture {
    public static let offsetPt = 2.0
    public static let pillText = "Message Zeus"
    public static let stroke = "#E34242"

    /// The outline sits `offsetPt` outside every edge of the grounded control.
    /// The distances are the frame minus the caller bounds, not a copied screenshot.
    public static func edgeDeviationPt(grounding: VoiceVisualComposerGrounding) -> (median: Double, max: Double) {
        VoiceVisualComposerClickThrough.edgeDeviationPt(grounding: grounding)
    }

    /// Pill center in the same display-global space as the caller bounds.
    public static func pillGlobal(outline: VoiceVisualComposerOutline, displayWidth: Double, displayHeight: Double, originX: Double, originY: Double) -> (x: Double, y: Double) {
        (originX + outline.pillU * displayWidth, originY + outline.pillV * displayHeight)
    }

    public static func outline(grounding: VoiceVisualComposerGrounding, displayWidth: Double, displayHeight: Double, originX: Double = 0, originY: Double = 0, atMs: Int = 0, sessionId: String = "s1", turnId: String = "t1", generationId: String = "g1") throws -> VoiceVisualComposerOutline {
        guard displayWidth > 0, displayHeight > 0, [displayWidth, displayHeight, originX, originY].allSatisfy(\.isFinite) else {
            throw VoiceVisualFailure.outOfRange("display")
        }
        let localX = grounding.x - originX
        let localY = grounding.y - originY
        let above = (localY - 28) / displayHeight
        let below = (localY + grounding.height + 28) / displayHeight
        let v = above >= 0.02 ? above : below
        let u = (localX + grounding.width / 2) / displayWidth
        guard u >= 0, u <= 1, v >= 0, v <= 1 else { throw VoiceVisualFailure.outOfRange("pill") }
        let composer = (u0: localX / displayWidth, v0: localY / displayHeight, u1: (localX + grounding.width) / displayWidth, v1: (localY + grounding.height) / displayHeight)
        let covers = u >= composer.u0 && u <= composer.u1 && v >= composer.v0 && v <= composer.v1
        guard !covers else { throw VoiceVisualFailure.outOfRange("pill") }
        let frame = VoiceVisualObject(id: "composer-frame", revision: 1, owner: .assistant, scope: .turn, kind: .frame,
                                       anchor: VoiceVisualAnchor(kind: .target, targetId: grounding.targetId, captureRevision: grounding.captureRevision),
                                       style: VoiceVisualStyle(stroke: stroke, strokeWidthPt: 2, cornerRadiusPt: grounding.cornerRadiusPt),
                                       accessibleDescription: "Outline of the message composer")
        let pill = VoiceVisualObject(id: "composer-pill", revision: 1, owner: .assistant, scope: .turn, kind: .pill,
                                      anchor: VoiceVisualAnchor(kind: .normalized, u: u, v: v),
                                      text: pillText, accessibleDescription: pillText)
        let cue = VoiceVisualCue(cueId: "composer-outline", phraseId: "composer", atMs: atMs, durationMs: 400, ops: [
            .upsert(frame), .upsert(pill), .reveal(objectId: frame.id, durationMs: 400),
        ])
        let event = VoiceVisualEvent(sessionId: sessionId, turnId: turnId, generationId: generationId, sequence: 0, type: .visualCue, payload: .cue(cue))
        let pointer = VoiceVisualComposerClickThrough.resolve(x: grounding.x + grounding.width / 2, y: grounding.y + grounding.height / 2,
                                                               grounding: grounding, displayWidth: displayWidth, displayHeight: displayHeight)
        return VoiceVisualComposerOutline(stroke: stroke, strokeWidthPt: 2, cornerRadiusPt: grounding.cornerRadiusPt,
                                           offsetPt: offsetPt, pillText: pillText, pillU: u, pillV: v,
                                           passiveClickThrough: pointer.outlineShown && !pointer.capturedByOutline,
                                           sendsMessage: pointer.sendsMessage, events: [event])
    }
}

public struct VoiceVisualRoadsterPhrase: Equatable, Sendable {
    public var id: String
    public var text: String
    public var sampleCount: Int
    public init(id: String, text: String, sampleCount: Int) {
        self.id = id
        self.text = text
        self.sampleCount = sampleCount
    }
}

/// Protocol hook for fixture A. A ramp jump and a hypothetical hover are different objects.
/// The words do not say an ordinary Roadster already hovers.
public enum VoiceVisualRoadsterFixture {
    public static let thrustId = "up-thrust"
    public static let phrases: [VoiceVisualRoadsterPhrase] = [
        .init(id: "question", text: "A car sits on the ground. The question is how a jump could look like flight.", sampleCount: 8_000),
        .init(id: "ramp", text: "A ramp is the first part of a jump.", sampleCount: 8_000),
        .init(id: "ramp-jump", text: "The ramp jump is a ballistic arc, then a landing.", sampleCount: 8_000),
        .init(id: "hover", text: "Hypothetical hover is a different diagram.", sampleCount: 8_000),
        .init(id: "downwash", text: "Air directed downward is the idea, not a part this car has.", sampleCount: 8_000),
        .init(id: "thrust", text: "The reaction is an upward force. This drawing does not prove a Roadster hovers.", sampleCount: 8_000),
        .init(id: "compare", text: "Ramp jump and hypothetical hover stay side by side.", sampleCount: 8_000),
    ]

    public static func events(sessionId: String = "s1", turnId: String = "t1", generationId: String = "g1") throws -> [VoiceVisualEvent] {
        let clock = try VoiceVisualFakeClock(sampleRate: 16_000, generationId: generationId)
        let spans = try VoiceVisualFakeClock.spans(phrases.map { ($0.id, $0.sampleCount) })
        let beats: [String: [VoiceVisualObject]] = [
            "question": [box("car", x: 0.3, y: 0.7), path("ground", from: (0.1, 0.8), to: (0.9, 0.8))],
            "ramp": [path("ramp", from: (0.2, 0.8), to: (0.55, 0.45))],
            "ramp-jump": [label("ramp-jump", "ramp jump", u: 0.25, v: 0.2)],
            "hover": [card("hover-card", "hypothetical hover")],
            "downwash": [arrow("downwash", from: (0.4, 0.5), to: (0.4, 0.75))],
            "thrust": [arrow(thrustId, from: (0.6, 0.7), to: (0.6, 0.4))],
            "compare": [label("compare-label", "side by side", u: 0.7, v: 0.2)],
        ]
        return spans.enumerated().map { index, span in
            let objects = beats[span.id] ?? []
            var ops = objects.flatMap { object in
                [VoiceVisualOp.upsert(object), .reveal(objectId: object.id, durationMs: 400)]
            }
            if ops.isEmpty { ops = [] }
            let cue = VoiceVisualCue(cueId: span.id, phraseId: span.id, atMs: clock.milliseconds(for: span.startSample), durationMs: 400, ops: ops)
            return VoiceVisualEvent(sessionId: sessionId, turnId: turnId, generationId: generationId, sequence: index, type: .visualCue, payload: .cue(cue))
        }
    }

    /// Changes only the upward arrow. Other object ids stay as they are.
    public static func enlargeThrust(sequence: Int, sessionId: String = "s1", turnId: String = "t1", generationId: String = "g1") -> VoiceVisualEvent {
        let cue = VoiceVisualCue(cueId: "larger-thrust", phraseId: "thrust", atMs: 0, durationMs: 300, ops: [
            .scale(objectId: thrustId, durationMs: 300, factor: 1.6),
        ])
        return VoiceVisualEvent(sessionId: sessionId, turnId: turnId, generationId: generationId, sequence: sequence, type: .visualCue, payload: .cue(cue))
    }

    private static func box(_ id: String, x: Double, y: Double) -> VoiceVisualObject {
        VoiceVisualObject(id: id, revision: 1, owner: .assistant, scope: .turn, kind: .box,
                          transform: VoiceVisualTransform(x: x, y: y, scale: 1), accessibleDescription: "car body")
    }

    private static func path(_ id: String, from: (Double, Double), to: (Double, Double)) -> VoiceVisualObject {
        VoiceVisualObject(id: id, revision: 1, owner: .assistant, scope: .turn, kind: .path,
                          points: [VoiceVisualPoint(u: from.0, v: from.1), VoiceVisualPoint(u: to.0, v: to.1)],
                          accessibleDescription: id)
    }

    private static func arrow(_ id: String, from: (Double, Double), to: (Double, Double)) -> VoiceVisualObject {
        VoiceVisualObject(id: id, revision: 1, owner: .assistant, scope: .turn, kind: .arrow,
                          points: [VoiceVisualPoint(u: from.0, v: from.1), VoiceVisualPoint(u: to.0, v: to.1)],
                          accessibleDescription: id)
    }

    private static func card(_ id: String, _ text: String) -> VoiceVisualObject {
        VoiceVisualObject(id: id, revision: 1, owner: .assistant, scope: .turn, kind: .card, text: text, accessibleDescription: text)
    }

    private static func label(_ id: String, _ text: String, u: Double, v: Double) -> VoiceVisualObject {
        VoiceVisualObject(id: id, revision: 1, owner: .assistant, scope: .turn, kind: .label,
                          anchor: VoiceVisualAnchor(kind: .normalized, u: u, v: v), text: text, accessibleDescription: text)
    }
}
