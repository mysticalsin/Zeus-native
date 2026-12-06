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

public enum VoiceVisualComposerHitRegion: String, Equatable, Sendable {
    /// The grounded Message Zeus field. The outline does not own this point.
    case composer
    /// The stroke outside the field.
    case stroke
    /// The label beside the field.
    case pill
    /// Neither the field, the stroke, nor the label.
    case clear
}

public struct VoiceVisualComposerPointer: Equatable, Sendable {
    public var region: VoiceVisualComposerHitRegion
    /// The outline never takes the pointer, including on its own stroke.
    public var captured: Bool
    /// A hit never sends the draft.
    public var sendsMessage: Bool
}

public struct VoiceVisualComposerClick: Equatable, Sendable {
    public var region: VoiceVisualComposerHitRegion
    public var captured: Bool
    public var sent: Bool
    /// The draft the caller already had. A click does not edit it.
    public var draft: String
}

public struct VoiceVisualComposerRect: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double
    public var maxX: Double { x + width }
    public var maxY: Double { y + height }
    public func contains(_ px: Double, _ py: Double) -> Bool {
        px >= x && px <= maxX && py >= y && py <= maxY
    }
    public func contains(_ other: VoiceVisualComposerRect) -> Bool {
        other.x >= x && other.y >= y && other.maxX <= maxX && other.maxY <= maxY
    }
    public func overlaps(_ other: VoiceVisualComposerRect) -> Bool {
        x < other.maxX && other.x < maxX && y < other.maxY && other.y < maxY
    }
    public func outset(by amount: Double) -> VoiceVisualComposerRect {
        .init(x: x - amount, y: y - amount, width: width + amount * 2, height: height + amount * 2)
    }
    public func inset(by amount: Double) -> VoiceVisualComposerRect {
        .init(x: x + amount, y: y + amount, width: max(0, width - amount * 2), height: max(0, height - amount * 2))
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
    public var field: VoiceVisualComposerRect
    public var strokeCenterline: VoiceVisualComposerRect
    public var strokeOuter: VoiceVisualComposerRect
    public var strokeInner: VoiceVisualComposerRect
    public var pillRect: VoiceVisualComposerRect
    public var edgeErrorMedianPt: Double
    public var edgeErrorMaxPt: Double
    public var coversFieldText: Bool
    public var events: [VoiceVisualEvent]

    /// Error of the stroke centerline against `offsetPt`, measured on the four sides.
    public func edgeDeviationPt() -> (median: Double, max: Double) {
        (edgeErrorMedianPt, edgeErrorMaxPt)
    }

    /// Field first, so the stroke's outer bounds cannot swallow the composer.
    public func pointer(atX x: Double, y: Double) -> VoiceVisualComposerPointer {
        let region: VoiceVisualComposerHitRegion
        if field.contains(x, y) {
            region = .composer
        } else if pillRect.contains(x, y) {
            region = .pill
        } else if strokeOuter.contains(x, y), !strokeInner.contains(x, y) {
            region = .stroke
        } else {
            region = .clear
        }
        return VoiceVisualComposerPointer(region: region, captured: false, sendsMessage: false)
    }

    /// Returns the same draft. The outline has no send action.
    public func click(atX x: Double, y: Double, draft: String) -> VoiceVisualComposerClick {
        let hit = pointer(atX: x, y: y)
        return VoiceVisualComposerClick(region: hit.region, captured: hit.captured, sent: hit.sendsMessage, draft: draft)
    }

    /// True when the field, the stroke, the label, and a point outside them all leave the pointer alone.
    public var passiveClickThrough: Bool {
        probePoints.allSatisfy { !pointer(atX: $0.x, y: $0.y).captured }
    }

    public var sendsMessage: Bool {
        probePoints.contains { pointer(atX: $0.x, y: $0.y).sendsMessage }
    }

    private var probePoints: [(x: Double, y: Double)] {
        let midX = field.x + field.width / 2
        let midY = field.y + field.height / 2
        return [
            (midX, midY),
            (midX, strokeCenterline.y),
            (midX, strokeCenterline.maxY),
            (strokeCenterline.x, midY),
            (strokeCenterline.maxX, midY),
            (pillRect.x + pillRect.width / 2, pillRect.y + pillRect.height / 2),
            (strokeOuter.maxX + 8, strokeOuter.y - 8),
        ]
    }
}

public enum VoiceVisualComposerFixture {
    public static let offsetPt = 2.0
    public static let strokeWidthPt = 2.0
    public static let pillText = "Message Zeus"
    public static let stroke = "#E34242"
    public static let pillWidthPt = 112.0
    public static let pillHeightPt = 28.0
    /// Center of the label, far enough that a 28 pt pill clears the field and the stroke.
    public static let pillCenterGapPt = 28.0

    public static func outline(grounding: VoiceVisualComposerGrounding, displayWidth: Double, displayHeight: Double, originX: Double = 0, originY: Double = 0, atMs: Int = 0, reduceMotion: Bool = false, sessionId: String = "s1", turnId: String = "t1", generationId: String = "g1") throws -> VoiceVisualComposerOutline {
        guard displayWidth > 0, displayHeight > 0, [displayWidth, displayHeight, originX, originY].allSatisfy(\.isFinite) else {
            throw VoiceVisualFailure.outOfRange("display")
        }
        let field = VoiceVisualComposerRect(x: grounding.x - originX, y: grounding.y - originY, width: grounding.width, height: grounding.height)
        let hugged = hug(field: field, offset: offsetPt, cornerRadius: grounding.cornerRadiusPt)
        let halfStroke = strokeWidthPt / 2
        let centerline = hugged.frame
        let outer = centerline.outset(by: halfStroke)
        let inner = centerline.inset(by: halfStroke)
        let display = VoiceVisualComposerRect(x: 0, y: 0, width: displayWidth, height: displayHeight)
        let pill = try placePill(field: field, avoiding: outer, display: display)
        let gaps = [
            field.x - centerline.x,
            centerline.maxX - field.maxX,
            field.y - centerline.y,
            centerline.maxY - field.maxY,
        ]
        let errors = gaps.map { abs($0 - offsetPt) }
        let revealMs = reduceMotion ? 0 : 400
        let u = (pill.x + pill.width / 2) / displayWidth
        let v = (pill.y + pill.height / 2) / displayHeight
        let frame = VoiceVisualObject(id: "composer-frame", revision: 1, owner: .assistant, scope: .turn, kind: .frame,
                                       anchor: VoiceVisualAnchor(kind: .target, targetId: grounding.targetId, captureRevision: grounding.captureRevision),
                                       style: VoiceVisualStyle(stroke: stroke, strokeWidthPt: strokeWidthPt, cornerRadiusPt: hugged.cornerRadius),
                                       accessibleDescription: "Outline of the message composer")
        let label = VoiceVisualObject(id: "composer-pill", revision: 1, owner: .assistant, scope: .turn, kind: .pill,
                                       anchor: VoiceVisualAnchor(kind: .normalized, u: u, v: v),
                                       text: pillText, accessibleDescription: pillText)
        let cue = VoiceVisualCue(cueId: "composer-outline", phraseId: "composer", atMs: atMs, durationMs: revealMs, ops: [
            .upsert(frame), .upsert(label), .reveal(objectId: frame.id, durationMs: revealMs),
        ])
        let event = VoiceVisualEvent(sessionId: sessionId, turnId: turnId, generationId: generationId, sequence: 0, type: .visualCue, payload: .cue(cue))
        return VoiceVisualComposerOutline(stroke: stroke, strokeWidthPt: strokeWidthPt, cornerRadiusPt: hugged.cornerRadius,
                                           offsetPt: offsetPt, pillText: pillText, pillU: u, pillV: v,
                                           field: field, strokeCenterline: centerline, strokeOuter: outer, strokeInner: inner,
                                           pillRect: pill, edgeErrorMedianPt: median(errors), edgeErrorMaxPt: errors.max() ?? 0,
                                           coversFieldText: !field.contains(hugged.text), events: [event])
    }

    /// The frame is the field expanded by `offset`. Corner radius cannot exceed half the shorter frame side.
    /// The text rect stays inside the field, so the stroke does not cover the words. Same rule as `VisualBoundHug`.
    private static func hug(field: VoiceVisualComposerRect, offset: Double, cornerRadius: Double) -> (frame: VoiceVisualComposerRect, cornerRadius: Double, text: VoiceVisualComposerRect) {
        let outset = min(max(offset.isFinite ? offset : 0, 0), 64)
        let frame = field.outset(by: outset)
        let limit = max(0, min(frame.width, frame.height) / 2)
        let radius = min(max(cornerRadius.isFinite ? cornerRadius : 0, 0), limit)
        let inset = min(2, min(field.width, field.height) / 4)
        return (frame, radius, field.inset(by: inset))
    }

    /// Above the field when the whole label fits, otherwise below. A label that would cover the field or leave the display is refused.
    private static func placePill(field: VoiceVisualComposerRect, avoiding stroke: VoiceVisualComposerRect, display: VoiceVisualComposerRect) throws -> VoiceVisualComposerRect {
        let midX = field.x + field.width / 2
        let candidates = [
            pill(centerX: midX, centerY: field.y - pillCenterGapPt),
            pill(centerX: midX, centerY: field.maxY + pillCenterGapPt),
        ]
        if let placed = candidates.first(where: { display.contains($0) && !$0.overlaps(field) && !$0.overlaps(stroke) }) {
            return placed
        }
        throw VoiceVisualFailure.outOfRange("pill")
    }

    private static func pill(centerX: Double, centerY: Double) -> VoiceVisualComposerRect {
        VoiceVisualComposerRect(x: centerX - pillWidthPt / 2, y: centerY - pillHeightPt / 2, width: pillWidthPt, height: pillHeightPt)
    }

    private static func median(_ values: [Double]) -> Double {
        let sorted = values.sorted()
        guard !sorted.isEmpty else { return 0 }
        let mid = sorted.count / 2
        if sorted.count.isMultiple(of: 2) { return (sorted[mid - 1] + sorted[mid]) / 2 }
        return sorted[mid]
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
