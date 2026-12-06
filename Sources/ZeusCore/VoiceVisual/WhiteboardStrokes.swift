import Foundation

/// Builds freehand, sticky, and shape strokes on the shared scene protocol.
///
/// Every stroke is checked by `VoiceVisualDecoder` before it is returned.
/// A caller then applies an assistant stroke with `VoiceVisualSceneReducer.apply`
/// or a user stroke with `VoiceVisualSceneReducer.applyUserStroke`. There is
/// no second scene schema. The tool surface calls these builders. This file
/// does not draw and does not open the overlay.
public enum WhiteboardStrokes {
    public static let ink = VoiceVisualStyle(stroke: "#E34242", strokeWidthPt: 2, cornerRadiusPt: 0, opacity: 1)

    public static func freehand(id: String, revision: Int = 1, owner: VoiceVisualOwner, scope: VoiceVisualScope = .turn,
                                 points: [VoiceVisualPoint], style: VoiceVisualStyle = ink, zOrder: Int = 0,
                                 accessibleDescription: String? = nil) throws -> VoiceVisualObject {
        try validated(VoiceVisualObject(
            id: id, revision: revision, owner: owner, scope: scope, kind: .freehand,
            style: style, points: points, zOrder: zOrder,
            accessibleDescription: accessibleDescription ?? "freehand \(id)"))
    }

    public static func sticky(id: String, revision: Int = 1, owner: VoiceVisualOwner, scope: VoiceVisualScope = .persistent,
                               text: String, anchor: VoiceVisualAnchor, style: VoiceVisualStyle? = nil, zOrder: Int = 1,
                               accessibleDescription: String? = nil) throws -> VoiceVisualObject {
        try validated(VoiceVisualObject(
            id: id, revision: revision, owner: owner, scope: scope, kind: .sticky,
            anchor: anchor, style: style, text: text, zOrder: zOrder,
            accessibleDescription: accessibleDescription ?? "sticky \(id)"))
    }

    public static func shape(id: String, revision: Int = 1, owner: VoiceVisualOwner, scope: VoiceVisualScope = .turn,
                              shape: VoiceVisualShape, anchor: VoiceVisualAnchor? = nil, size: VoiceVisualSize? = nil,
                              points: [VoiceVisualPoint]? = nil, style: VoiceVisualStyle = ink, zOrder: Int = 0,
                              accessibleDescription: String? = nil) throws -> VoiceVisualObject {
        try validated(VoiceVisualObject(
            id: id, revision: revision, owner: owner, scope: scope, kind: .shape,
            anchor: anchor, style: style, points: points, zOrder: zOrder,
            accessibleDescription: accessibleDescription ?? "shape \(id)", shape: shape, size: size))
    }

    /// Adds one normalized point and advances the revision by one.
    /// The result still has to pass the same decoder as a new stroke.
    public static func appending(_ point: VoiceVisualPoint, to object: VoiceVisualObject) throws -> VoiceVisualObject {
        guard object.kind == .freehand else { throw VoiceVisualFailure.unknownKind }
        var next = object
        next.points = (object.points ?? []) + [point]
        next.revision = object.revision + 1
        next.motion = nil
        return try validated(next)
    }

    private static func validated(_ object: VoiceVisualObject) throws -> VoiceVisualObject {
        let event = try VoiceVisualDecoder.event(from: VoiceVisualEncoder.probeJSON(object))
        guard let op = event.cue?.ops.first, case .upsert(let decoded) = op else {
            throw VoiceVisualFailure.missingField("object")
        }
        var stored = decoded
        stored.reveal = object.reveal
        return stored
    }
}
