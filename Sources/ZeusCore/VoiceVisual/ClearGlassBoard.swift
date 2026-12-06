import Foundation

/// One whiteboard mark on the clear glass panel.
///
/// `family` is `rect`, `rounded`, or `ellipse`. Coordinates are normalized, origin
/// at the top-left, y down. A sticky here is a note on the glass. It does not open,
/// save, or delete a sticky in the note store.
public enum ClearGlassMark: Equatable, Sendable {
    case shape(id: String, family: String, from: VoiceVisualPoint, to: VoiceVisualPoint, label: String?)
    case arrow(id: String, from: VoiceVisualPoint, to: VoiceVisualPoint)
    case ink(id: String, points: [VoiceVisualPoint])
    case sticky(id: String, at: VoiceVisualPoint, text: String)
}

/// Turns whiteboard marks into scene-protocol cues.
///
/// The events are ordinary `visualCue` upserts. `VoiceVisualDecoder` and
/// `VoiceVisualSceneReducer` admit them. The panel is click-through and does not
/// perform a user action. No window is drawn here.
public enum ClearGlassBoard {
    public static let surface = "clearGlass"
    public static let opacity = 0.25
    public static let stroke = "#F7F4EE"
    public static let strokeWidthPt = 1.25
    public static let cornerRadiusPt = 16.0
    public static let clickThrough = true
    public static let performsAction = false
    public static let maxMarks = 12
    public static let revealMs = 180

    public static func events(_ marks: [ClearGlassMark], sessionId: String, turnId: String, generationId: String, reduceMotion: Bool) throws -> [VoiceVisualEvent] {
        _ = try identifier(sessionId, name: "sessionId")
        _ = try identifier(turnId, name: "turnId")
        _ = try identifier(generationId, name: "generationId")
        guard !marks.isEmpty else { throw VoiceVisualFailure.missingField("marks") }
        guard marks.count <= maxMarks else { throw VoiceVisualFailure.oversized("marks") }
        var seen: Set<String> = []
        var events: [VoiceVisualEvent] = []
        let duration = reduceMotion ? 0 : revealMs
        for (index, mark) in marks.enumerated() {
            let id = try identifier(markID(mark), name: "id")
            guard seen.insert(id).inserted else { throw VoiceVisualFailure.outOfRange("id") }
            let object = try object(mark, id: id, index: index)
            let cue = VoiceVisualCue(cueId: id, phraseId: phrase(mark), atMs: 0, durationMs: duration,
                                      ops: [.upsert(object), .reveal(objectId: id, durationMs: duration)])
            events.append(VoiceVisualEvent(sessionId: sessionId, turnId: turnId, generationId: generationId,
                                            sequence: index, type: .visualCue, payload: .cue(cue)))
        }
        return events
    }

    private static func object(_ mark: ClearGlassMark, id: String, index: Int) throws -> VoiceVisualObject {
        let painted = style(for: mark)
        switch mark {
        case .shape(_, let family, let from, let to, let label):
            guard VoiceVisualShapeFamily.all.contains(family) else { throw VoiceVisualFailure.outOfRange("shape") }
            let box = try corners(from, to)
            let note = try optionalNote(label)
            let center = VoiceVisualAnchor(kind: .normalized, u: (box[0].u + box[1].u) / 2, v: (box[0].v + box[1].v) / 2)
            return VoiceVisualObject(id: id, revision: 1, owner: .assistant, scope: .turn, kind: .shape,
                                      anchor: center, style: painted, text: note, points: box, zOrder: index,
                                      accessibleDescription: note ?? "Shape", shape: family)
        case .arrow(_, let from, let to):
            try point(from)
            try point(to)
            guard from != to else { throw VoiceVisualFailure.outOfRange("arrow") }
            return VoiceVisualObject(id: id, revision: 1, owner: .assistant, scope: .turn, kind: .arrow,
                                      style: painted, points: [from, to], zOrder: 20 + index,
                                      accessibleDescription: "Arrow")
        case .ink(_, let points):
            guard points.count >= 2 else { throw VoiceVisualFailure.missingField("points") }
            guard points.count <= VoiceVisualLimits.maxPoints else { throw VoiceVisualFailure.oversized("points") }
            for item in points { try point(item) }
            return VoiceVisualObject(id: id, revision: 1, owner: .assistant, scope: .turn, kind: .ink,
                                      style: painted, points: points, zOrder: 40 + index,
                                      accessibleDescription: "Ink")
        case .sticky(_, let at, let text):
            try point(at)
            let note = try requiredNote(text)
            return VoiceVisualObject(id: id, revision: 1, owner: .assistant, scope: .turn, kind: .sticky,
                                      anchor: VoiceVisualAnchor(kind: .normalized, u: at.u, v: at.v),
                                      style: painted, text: note, zOrder: 60 + index,
                                      accessibleDescription: note)
        }
    }

    private static func style(for mark: ClearGlassMark) -> VoiceVisualStyle {
        let radius: Double
        switch mark {
        case .shape(_, let family, _, _, _):
            switch family {
            case "rect": radius = 0
            case "ellipse": radius = VoiceVisualLimits.maxCornerRadiusPt
            default: radius = cornerRadiusPt
            }
        case .sticky:
            radius = cornerRadiusPt
        case .arrow, .ink:
            radius = 0
        }
        return VoiceVisualStyle(stroke: stroke, strokeWidthPt: strokeWidthPt, cornerRadiusPt: radius,
                                 opacity: opacity, surface: surface)
    }

    private static func markID(_ mark: ClearGlassMark) -> String {
        switch mark {
        case .shape(let id, _, _, _, _), .arrow(let id, _, _), .ink(let id, _), .sticky(let id, _, _):
            return id
        }
    }

    private static func phrase(_ mark: ClearGlassMark) -> String {
        switch mark {
        case .shape: return "shape"
        case .arrow: return "arrow"
        case .ink: return "ink"
        case .sticky: return "sticky"
        }
    }

    private static func corners(_ from: VoiceVisualPoint, _ to: VoiceVisualPoint) throws -> [VoiceVisualPoint] {
        try point(from)
        try point(to)
        guard abs(from.u - to.u) > 0, abs(from.v - to.v) > 0 else { throw VoiceVisualFailure.outOfRange("shape") }
        return [VoiceVisualPoint(u: min(from.u, to.u), v: min(from.v, to.v)),
                VoiceVisualPoint(u: max(from.u, to.u), v: max(from.v, to.v))]
    }

    private static func point(_ value: VoiceVisualPoint) throws {
        guard value.u.isFinite, value.v.isFinite, (0...1).contains(value.u), (0...1).contains(value.v) else {
            throw VoiceVisualFailure.outOfRange("point")
        }
    }

    private static func optionalNote(_ raw: String?) throws -> String? {
        guard let raw, !raw.isEmpty else { return nil }
        return try requiredNote(raw)
    }

    private static func requiredNote(_ raw: String) throws -> String {
        guard !raw.isEmpty else { throw VoiceVisualFailure.missingField("text") }
        guard raw.count <= VoiceVisualLimits.maxTextLength else { throw VoiceVisualFailure.oversized("text") }
        try reject(raw)
        return raw
    }

    private static func identifier(_ raw: String, name: String) throws -> String {
        guard !raw.isEmpty, raw.count <= VoiceVisualLimits.maxIdLength else { throw VoiceVisualFailure.missingField(name) }
        try reject(raw)
        return raw
    }

    private static func reject(_ text: String) throws {
        let folded = text.lowercased()
        if folded.contains("://") || folded.contains("javascript:") || folded.contains("<script") || text.contains("\u{0000}") {
            throw VoiceVisualFailure.executableContent
        }
    }
}
