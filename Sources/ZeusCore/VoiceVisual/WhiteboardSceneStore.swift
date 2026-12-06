import Foundation
#if canImport(Darwin)
import CoreFoundation
#endif

/// Versioned snapshot of one shared scene, including whiteboard strokes and explain-draw marks.
///
/// The file holds objects, revisions, owners, and the accepted event log. It does not hold
/// audio, screenshots, or a URL. Loading runs every object and every event back through
/// `VoiceVisualDecoder`. A user stroke that never travelled as a model event is kept from
/// the object list. Reveal set by the cue bridge is kept on the object.
public enum WhiteboardSceneStore {
    public static let maxBytes = 262_144
    public static let documentKind = "whiteboard-scene"
    private static let motionNames: Set<String> = ["reveal", "fade", "move", "rotate", "scale", "pulse"]

    public static func encode(_ scene: VoiceVisualScene) throws -> Data {
        guard scene.nextSequence == scene.applied.count else { throw VoiceVisualFailure.sequenceGap }
        let objects = try scene.objects.values.sorted { $0.id < $1.id }.map { try snapshotObject($0) }
        let events = try scene.applied.map { try eventObject($0) }
        let root: [String: Any] = [
            "v": VoiceVisualLimits.version,
            "kind": documentKind,
            "sessionId": scene.sessionId,
            "turnId": scene.turnId,
            "generationId": scene.generationId,
            "nextSequence": scene.nextSequence,
            "cancelled": scene.cancelled,
            "completed": scene.completed,
            "objects": objects,
            "events": events,
        ]
        let data = try jsonData(root)
        guard data.count <= maxBytes else { throw VoiceVisualFailure.oversized("snapshot") }
        return data
    }

    public static func decode(_ data: Data) throws -> VoiceVisualScene {
        guard data.count <= maxBytes else { throw VoiceVisualFailure.oversized("snapshot") }
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw VoiceVisualFailure.missingField("snapshot")
        }
        try allow(root, keys: ["v", "kind", "sessionId", "turnId", "generationId", "nextSequence", "cancelled", "completed", "objects", "events"])
        guard try integer(root["v"], name: "v") == VoiceVisualLimits.version else { throw VoiceVisualFailure.unknownVersion }
        guard (root["kind"] as? String) == documentKind else { throw VoiceVisualFailure.unknownKind }
        let sessionId = try text(root["sessionId"], name: "sessionId")
        let turnId = try text(root["turnId"], name: "turnId")
        let generationId = try text(root["generationId"], name: "generationId")
        _ = try VoiceVisualDecoder.event(from: try VoiceVisualEncoder.json(
            VoiceVisualEvent(sessionId: sessionId, turnId: turnId, generationId: generationId, sequence: 0, type: .turnStart)))
        let nextSequence = try integer(root["nextSequence"], name: "nextSequence")
        guard (0...VoiceVisualLimits.maxSequence).contains(nextSequence) else { throw VoiceVisualFailure.outOfRange("nextSequence") }
        let cancelled = try flag(root["cancelled"], name: "cancelled")
        let completed = try flag(root["completed"], name: "completed")
        guard let rawObjects = root["objects"] as? [Any], rawObjects.count <= VoiceVisualLimits.maxObjects else {
            throw VoiceVisualFailure.oversized("objects")
        }
        var objects: [String: VoiceVisualObject] = [:]
        for raw in rawObjects {
            let object = try snapshotObject(raw)
            guard objects[object.id] == nil else { throw VoiceVisualFailure.conflictingDuplicate }
            objects[object.id] = object
        }
        guard let rawEvents = root["events"] as? [Any], rawEvents.count == nextSequence else {
            throw VoiceVisualFailure.sequenceGap
        }
        var applied: [VoiceVisualEvent] = []
        var replay = VoiceVisualScene(sessionId: sessionId, turnId: turnId, generationId: generationId)
        for raw in rawEvents {
            guard let body = raw as? [String: Any] else { throw VoiceVisualFailure.missingField("event") }
            let event = try VoiceVisualDecoder.event(from: try jsonText(body))
            replay = try VoiceVisualSceneReducer.apply(event, to: replay)
            applied.append(event)
        }
        guard replay.nextSequence == applied.count else { throw VoiceVisualFailure.sequenceGap }
        var scene = VoiceVisualScene(sessionId: sessionId, turnId: turnId, generationId: generationId, nextSequence: nextSequence)
        scene.objects = objects
        scene.cancelled = cancelled
        scene.completed = completed
        scene.applied = applied
        return scene
    }

    public static func save(_ scene: VoiceVisualScene, to url: URL) throws {
        let data = try encode(scene)
        if FileManager.default.fileExists(atPath: url.path) {
            let values = try url.resourceValues(forKeys: [.isSymbolicLinkKey])
            if values.isSymbolicLink == true { throw VoiceVisualFailure.executableContent }
        }
        try data.write(to: url, options: .atomic)
    }

    public static func load(from url: URL) throws -> VoiceVisualScene {
        let values = try url.resourceValues(forKeys: [.isSymbolicLinkKey])
        if values.isSymbolicLink == true { throw VoiceVisualFailure.executableContent }
        let data = try Data(contentsOf: url)
        return try decode(data)
    }

    private static func snapshotObject(_ object: VoiceVisualObject) throws -> [String: Any] {
        guard object.reveal.isFinite, object.reveal >= 0, object.reveal <= 1 else {
            throw VoiceVisualFailure.outOfRange("reveal")
        }
        var body = VoiceVisualEncoder.wireObject(object)
        if let motion = object.motion {
            guard motionNames.contains(motion.name) else { throw VoiceVisualFailure.unknownOperation }
            guard (0...VoiceVisualLimits.maxDurationMs).contains(motion.durationMs) else {
                throw VoiceVisualFailure.outOfRange("durationMs")
            }
            var encoded: [String: Any] = ["name": motion.name, "durationMs": motion.durationMs]
            if motion.name == "scale" {
                guard let scale = motion.scale, scale.isFinite, scale >= 0.05, scale <= 8 else {
                    throw VoiceVisualFailure.outOfRange("factor")
                }
                encoded["scale"] = scale
            } else if motion.scale != nil {
                throw VoiceVisualFailure.outOfRange("factor")
            }
            body["motion"] = encoded
        }
        body["reveal"] = object.reveal
        return body
    }

    private static func snapshotObject(_ raw: Any) throws -> VoiceVisualObject {
        guard var body = raw as? [String: Any] else { throw VoiceVisualFailure.missingField("object") }
        let motion = body.removeValue(forKey: "motion")
        let revealValue = body.removeValue(forKey: "reveal")
        let event = try VoiceVisualDecoder.event(from: try jsonText([
            "v": VoiceVisualLimits.version,
            "sessionId": "probe",
            "turnId": "probe",
            "generationId": "probe",
            "seq": 0,
            "type": "visualCue",
            "payload": [
                "cueId": "probe",
                "clock": "turnAudioMs",
                "atMs": 0,
                "durationMs": 0,
                "ops": [["op": "upsert", "object": body]],
            ] as [String: Any],
        ]))
        guard let op = event.cue?.ops.first, case .upsert(var object) = op else {
            throw VoiceVisualFailure.missingField("object")
        }
        if let motion {
            object.motion = try decodeMotion(motion)
        }
        if let revealValue {
            let reveal = try number(revealValue, name: "reveal")
            guard reveal >= 0, reveal <= 1 else { throw VoiceVisualFailure.outOfRange("reveal") }
            object.reveal = reveal
        }
        return object
    }

    private static func decodeMotion(_ value: Any) throws -> VoiceVisualMotion {
        guard let body = value as? [String: Any] else { throw VoiceVisualFailure.missingField("motion") }
        try allow(body, keys: ["name", "durationMs", "scale"])
        guard let name = body["name"] as? String, motionNames.contains(name) else {
            throw VoiceVisualFailure.unknownOperation
        }
        let duration = try integer(body["durationMs"], name: "durationMs")
        guard (0...VoiceVisualLimits.maxDurationMs).contains(duration) else {
            throw VoiceVisualFailure.outOfRange("durationMs")
        }
        let scale: Double?
        if body["scale"] != nil {
            scale = try number(body["scale"], name: "scale")
        } else {
            scale = nil
        }
        if name == "scale" {
            guard let scale, scale >= 0.05, scale <= 8 else { throw VoiceVisualFailure.outOfRange("factor") }
        } else if scale != nil {
            throw VoiceVisualFailure.outOfRange("factor")
        }
        return VoiceVisualMotion(name: name, durationMs: duration, scale: scale)
    }

    private static func eventObject(_ event: VoiceVisualEvent) throws -> [String: Any] {
        guard let body = try JSONSerialization.jsonObject(with: Data(try VoiceVisualEncoder.json(event).utf8)) as? [String: Any] else {
            throw VoiceVisualFailure.missingField("event")
        }
        return body
    }

    private static func jsonText(_ object: Any) throws -> String {
        guard let text = String(data: try jsonData(object), encoding: .utf8) else {
            throw VoiceVisualFailure.missingField("json")
        }
        return text
    }

    private static func jsonData(_ object: Any) throws -> Data {
        guard JSONSerialization.isValidJSONObject(object),
              let data = try? JSONSerialization.data(withJSONObject: object) else {
            throw VoiceVisualFailure.missingField("json")
        }
        return data
    }

    private static func allow(_ object: [String: Any], keys: Set<String>) throws {
        for key in object.keys where !keys.contains(key) {
            throw VoiceVisualFailure.unknownField(key)
        }
    }

    private static func text(_ value: Any?, name: String) throws -> String {
        guard let raw = value as? String, !raw.isEmpty, raw.count <= VoiceVisualLimits.maxIdLength else {
            throw VoiceVisualFailure.missingField(name)
        }
        let folded = raw.lowercased()
        if folded.contains("://") || folded.contains("javascript:") || folded.contains("<script") || raw.contains("\u{0000}") {
            throw VoiceVisualFailure.executableContent
        }
        return raw
    }

    private static func flag(_ value: Any?, name: String) throws -> Bool {
        guard let number = value as? NSNumber else { throw VoiceVisualFailure.missingField(name) }
        #if canImport(Darwin)
        guard CFGetTypeID(number) == CFBooleanGetTypeID() else { throw VoiceVisualFailure.outOfRange(name) }
        #else
        let code = String(cString: number.objCType)
        guard code == "c" || code == "B" else { throw VoiceVisualFailure.outOfRange(name) }
        #endif
        return number.boolValue
    }

    private static func integer(_ value: Any?, name: String) throws -> Int {
        let number = try number(value, name: name)
        guard number.rounded() == number, number >= Double(Int.min), number <= Double(Int.max) else {
            throw VoiceVisualFailure.outOfRange(name)
        }
        return Int(number)
    }

    private static func number(_ value: Any?, name: String) throws -> Double {
        guard let number = value as? NSNumber else { throw VoiceVisualFailure.nonfinite }
        #if canImport(Darwin)
        if CFGetTypeID(number) == CFBooleanGetTypeID() { throw VoiceVisualFailure.nonfinite }
        #else
        let code = String(cString: number.objCType)
        if code == "c" || code == "B" { throw VoiceVisualFailure.nonfinite }
        #endif
        let double = number.doubleValue
        guard double.isFinite else { throw VoiceVisualFailure.nonfinite }
        return double
    }
}
