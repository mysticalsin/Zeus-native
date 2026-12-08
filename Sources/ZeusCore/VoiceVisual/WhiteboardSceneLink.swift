import Foundation

/// Puts one `VoiceVisualScene` on the transparent glass session and reads the glass back.
///
/// The panel in #956 calls `WhiteboardOverlaySession.adopt(projection:)`. This link builds
/// that projection from freehand, sticky, shape, and the other flat scene kinds, then
/// installs the cue-bridge playhead on the same session clock. Normalized scene points are
/// `u = x / width`, `v = y / height` on the overlay's top-left, y-down plane. The glass
/// fill stays clear. Empty glass stays click-through. This file does not open a window.
public enum WhiteboardSceneLink {
    public struct Placed: Equatable, Sendable {
        public var projection: WhiteboardSceneProjection
        public var skipped: [String]
        public init(projection: WhiteboardSceneProjection, skipped: [String]) {
            self.projection = projection
            self.skipped = skipped
        }
    }

    public static func place(_ scene: VoiceVisualScene, on display: WhiteboardDisplayFrame) -> Placed {
        guard display.isUsable else {
            return Placed(projection: WhiteboardSceneProjection(displayID: display.displayID, width: display.width,
                                                                 height: display.height, backingScale: display.backingScale,
                                                                 objects: []),
                          skipped: scene.objects.keys.sorted())
        }
        var objects: [WhiteboardProjectedObject] = []
        var skipped: [String] = []
        for object in scene.objects.values.sorted(by: { $0.id < $1.id }) {
            if let projected = project(object, display: display) {
                objects.append(projected)
            } else {
                skipped.append(object.id)
            }
        }
        let projection = WhiteboardSceneProjection(displayID: display.displayID, width: display.width, height: display.height,
                                                    backingScale: display.backingScale, objects: objects)
        return Placed(projection: projection, skipped: skipped)
    }

    /// Adopts the scene onto the open glass session. A user-owned stroke is locked.
    /// A later assistant copy of that id is reported as a conflict and is not stored.
    @discardableResult
    public static func adopt(_ scene: VoiceVisualScene, on session: inout WhiteboardOverlaySession) -> WhiteboardAdoptResult {
        let placed = place(scene, on: session.display)
        return session.adopt(projection: placed.projection)
    }

    /// Adopts the scene and installs the cue-bridge clock in one step.
    /// A mark whose cue has not started is stored at opacity 0, so the host draws nothing
    /// until that cue. Label, badge, and pill placement stay in the host session.
    @discardableResult
    public static func present(_ scene: VoiceVisualScene, bridge: WhiteboardCueBridge, on session: inout WhiteboardOverlaySession) -> WhiteboardAdoptResult {
        let placed = visible(place(scene, on: session.display), bridge: bridge)
        let result = session.adopt(projection: placed.projection)
        sync(bridge, on: &session)
        return result
    }

    /// Moves the glass clock to the cue bridge playhead and reveals each scheduled stroke
    /// from that time. The bridge remains the sample clock. The host trims by arc length
    /// and places callouts. This link does not place those labels.
    public static func sync(_ bridge: WhiteboardCueBridge, on session: inout WhiteboardOverlaySession) {
        session.setReduceMotion(bridge.reducedMotion)
        session.pause()
        let now = Double(bridge.clock.playheadMs)
        session.setPlayhead(ms: now)
        var projection = session.projection()
        var changed: [WhiteboardProjectedObject] = []
        for index in projection.objects.indices {
            let shown = shownOpacity(id: projection.objects[index].id, bridge: bridge, now: now)
            guard abs(projection.objects[index].opacity - shown) > 0.001 else { continue }
            projection.objects[index].opacity = shown
            changed.append(projection.objects[index])
        }
        if !changed.isEmpty {
            projection.objects = changed
            _ = session.adopt(projection: projection)
        }
        for schedule in bridge.schedules {
            guard let atMs = schedule.atMs, validID(schedule.id) else { continue }
            guard shownOpacity(id: schedule.id, bridge: bridge, now: now) > 0 else { continue }
            let cueID = "cue-" + schedule.id
            guard validID(cueID), !session.cues.contains(where: { $0.id == cueID }) else { continue }
            let kind: WhiteboardCueKind = schedule.motion == .pulse ? .pulse : .reveal
            // A hold is the finished pose at its instant. Starting the cue 1 ms earlier
            // makes that instant already complete. A reveal keeps its own duration.
            let cueAt = schedule.motion == .hold ? Double(atMs) - 1 : Double(atMs)
            let duration = schedule.motion == .hold ? 1.0 : Double(max(schedule.durationMs, 1))
            _ = session.addCue(WhiteboardCue(id: cueID, markID: schedule.id, atMs: cueAt,
                                              durationMs: duration, easing: .easeInOut, kind: kind))
        }
    }

    /// Rebuilds scene objects from the glass. An id the scene already has keeps its kind.
    /// A new ink mark becomes freehand, a new card becomes a sticky, and a new rectangle,
    /// ellipse, or line becomes a shape. Points that fall outside the display are dropped.
    public static func merge(_ projection: WhiteboardSceneProjection, into scene: VoiceVisualScene) throws -> VoiceVisualScene {
        guard projection.type == WhiteboardSceneProjection.typeName,
              projection.version == WhiteboardSceneProjection.version,
              projection.space == "overlayLocalTopLeftYDown",
              projection.width > 1, projection.height > 1 else { throw VoiceVisualFailure.unknownVersion }
        var next = scene
        for object in projection.objects {
            guard let built = sceneObject(object, width: projection.width, height: projection.height, existing: next.objects[object.id]) else {
                continue
            }
            if built.owner == .user {
                if let updated = try? VoiceVisualSceneReducer.applyUserStroke(built, to: next) {
                    next = updated
                }
                continue
            }
            if next.objects[built.id]?.owner == .user { continue }
            next.objects[built.id] = built
        }
        return next
    }

    private static func project(_ object: VoiceVisualObject, display: WhiteboardDisplayFrame) -> WhiteboardProjectedObject? {
        guard validID(object.id), object.revision >= 1 else { return nil }
        let width = display.width
        let height = display.height
        func local(_ point: VoiceVisualPoint) -> [Double] { [point.u * width, point.v * height] }
        let host: WhiteboardMarkKind
        var origin = [0.0, 0.0]
        var size = [0.0, 0.0]
        var points: [[Double]] = []
        var radius = 0.0
        var text = ""
        switch object.kind {
        case .freehand:
            guard let raw = object.points, raw.count >= 2 else { return nil }
            host = .ink
            points = raw.map(local)
        case .sticky:
            guard let anchor = object.anchor, anchor.kind == .normalized, let u = anchor.u, let v = anchor.v, let note = object.text else { return nil }
            host = .card
            origin = [u * width, v * height]
            size = [min(220, width * 0.2), 72]
            text = note
        case .shape:
            guard let shape = object.shape else { return nil }
            switch shape {
            case .rectangle, .ellipse:
                guard let anchor = object.anchor, anchor.kind == .normalized, let u = anchor.u, let v = anchor.v,
                      let box = object.size, box.width > 0, box.height > 0 else { return nil }
                host = shape == .rectangle ? .rectangle : .ellipse
                origin = [u * width, v * height]
                size = [box.width * width, box.height * height]
            case .triangle:
                guard let raw = object.points, raw.count == 3 else { return nil }
                host = .path
                points = raw.map(local)
            case .line:
                guard let raw = object.points, raw.count == 2 else { return nil }
                host = .line
                points = raw.map(local)
            }
        case .point, .ring, .frame, .highlight:
            guard let anchor = object.anchor, anchor.kind == .normalized, let u = anchor.u, let v = anchor.v else { return nil }
            switch object.kind {
            case .point:
                host = .point
                origin = [u * width, v * height]
            case .ring:
                host = .ring
                origin = [u * width, v * height]
                radius = 28
            case .frame, .highlight:
                host = object.kind == .frame ? .frame : .highlight
                origin = [u * width, v * height]
                size = [min(160, width * 0.12), min(48, height * 0.08)]
            default:
                return nil
            }
        case .path, .underline, .arrow:
            guard let raw = object.points, raw.count >= 2 else { return nil }
            host = object.kind == .arrow ? .arrow : (object.kind == .underline ? .underline : .path)
            points = raw.map(local)
        case .label, .badge, .pill, .card:
            guard let note = object.text else { return nil }
            host = object.kind == .label ? .label : (object.kind == .card ? .card : (object.kind == .pill ? .pill : .badge))
            if let anchor = object.anchor, anchor.kind == .normalized, let u = anchor.u, let v = anchor.v {
                origin = [u * width, v * height]
            }
            size = [min(220, width * 0.2), object.kind == .card ? 72 : 28]
            text = note
        case .connector:
            guard let raw = object.points, raw.count >= 2 else { return nil }
            host = .arrow
            points = raw.map(local)
        case .chart, .image, .box, .sphere, .cylinder, .cone, .plane:
            return nil
        }
        let style = glassStyle(object)
        let mark = WhiteboardMark(
            id: object.id, revision: object.revision, owner: object.owner == .user ? .user : .assistant,
            scope: object.scope == .persistent ? .persistent : .turn, kind: host, displayID: display.displayID,
            origin: WhiteboardPoint(x: origin[0], y: origin[1]),
            size: WhiteboardSize(width: size[0], height: size[1]),
            points: points.map { WhiteboardPoint(x: $0[0], y: $0[1]) },
            radius: radius, text: text, fromID: sceneTag(object),
            style: WhiteboardStyle(stroke: style.stroke, fill: style.fill, lineWidth: style.lineWidth,
                                   dashed: false, roughness: 0,
                                   fillOpacity: style.fillOpacity, opacity: style.opacity),
            z: object.zOrder, seed: 1, userLocked: object.owner == .user,
            accessibleDescription: object.accessibleDescription)
        return WhiteboardProjectedObject(mark: mark)
    }

    private static func sceneObject(_ object: WhiteboardProjectedObject, width: Double, height: Double, existing: VoiceVisualObject?) -> VoiceVisualObject? {
        guard validID(object.id), width > 1, height > 1 else { return nil }
        let owner: VoiceVisualOwner = object.owner == "user" ? .user : .assistant
        let scope: VoiceVisualScope = object.scope == "persistent" ? .persistent : .turn
        let revision = existing.map { $0.revision + 1 } ?? 1
        let tagged = taggedKind(object.fromID)
        let kind = existing?.kind ?? tagged?.kind ?? inferredKind(object)
        let style = sceneStyle(stroke: object.stroke, lineWidth: object.lineWidth)
        let description = object.accessibleDescription.isEmpty ? "\(kind.rawValue) \(object.id)" : object.accessibleDescription
        let points = normalized(object.points, width: width, height: height)
        guard points.count == object.points.count else { return nil }
        let anchor = object.origin.count == 2
            ? VoiceVisualAnchor(kind: .normalized, u: clampUnit(object.origin[0] / width), v: clampUnit(object.origin[1] / height))
            : nil
        switch kind {
        case .freehand:
            return try? WhiteboardStrokes.freehand(id: object.id, revision: revision, owner: owner, scope: scope,
                                                    points: points, style: style, zOrder: object.z,
                                                    accessibleDescription: description)
        case .sticky:
            guard !object.text.isEmpty, let anchor else { return nil }
            return try? WhiteboardStrokes.sticky(id: object.id, revision: revision, owner: owner, scope: scope,
                                                  text: object.text, anchor: anchor, style: style, zOrder: object.z,
                                                  accessibleDescription: description)
        case .shape:
            let shape = existing?.shape ?? tagged?.shape ?? inferredShape(object)
            guard let shape else { return nil }
            switch shape {
            case .rectangle, .ellipse:
                guard let anchor, object.size.count == 2, object.size[0] > 0, object.size[1] > 0 else { return nil }
                let box = VoiceVisualSize(width: min(1, object.size[0] / width), height: min(1, object.size[1] / height))
                guard box.width > 0, box.height > 0 else { return nil }
                return try? WhiteboardStrokes.shape(id: object.id, revision: revision, owner: owner, scope: scope,
                                                     shape: shape, anchor: anchor, size: box, style: style, zOrder: object.z,
                                                     accessibleDescription: description)
            case .triangle, .line:
                return try? WhiteboardStrokes.shape(id: object.id, revision: revision, owner: owner, scope: scope,
                                                     shape: shape, points: points, style: style, zOrder: object.z,
                                                     accessibleDescription: description)
            }
        case .path, .underline, .arrow:
            return checked(VoiceVisualObject(id: object.id, revision: revision, owner: owner, scope: scope, kind: kind,
                                              style: style, points: points, zOrder: object.z, accessibleDescription: description))
        case .point, .ring, .frame, .highlight:
            guard let anchor else { return nil }
            return checked(VoiceVisualObject(id: object.id, revision: revision, owner: owner, scope: scope, kind: kind,
                                              anchor: anchor, style: style, zOrder: object.z, accessibleDescription: description))
        case .label, .badge, .pill, .card:
            guard let anchor, !object.text.isEmpty else { return nil }
            return checked(VoiceVisualObject(id: object.id, revision: revision, owner: owner, scope: scope, kind: kind,
                                              anchor: anchor, style: style, text: object.text, zOrder: object.z,
                                              accessibleDescription: description))
        case .connector, .chart, .image, .box, .sphere, .cylinder, .cone, .plane:
            return nil
        }
    }

    private static func inferredKind(_ object: WhiteboardProjectedObject) -> VoiceVisualKind {
        switch object.hostKind {
        case "ink": return .freehand
        case "card": return .sticky
        case "rectangle", "ellipse", "line": return .shape
        case "path", "underline": return object.hostKind == "underline" ? .underline : .path
        case "arrow": return .arrow
        case "ring": return .ring
        case "frame": return .frame
        case "highlight": return .highlight
        case "point": return .point
        case "label": return .label
        case "badge": return .badge
        case "pill": return .pill
        default: return .freehand
        }
    }

    private static func inferredShape(_ object: WhiteboardProjectedObject) -> VoiceVisualShape? {
        switch object.hostKind {
        case "rectangle": return .rectangle
        case "ellipse": return .ellipse
        case "line": return .line
        default: return nil
        }
    }

    /// The glass projection has one host kind for several scene kinds. `fromID` carries the
    /// scene kind (`vv-path`, `vv-shape-triangle`) so a read-back does not turn a path into ink.
    private static func sceneTag(_ object: VoiceVisualObject) -> String {
        if object.kind == .shape, let shape = object.shape {
            return "vv-shape-\(shape.rawValue)"
        }
        return "vv-\(object.kind.rawValue)"
    }

    private static func taggedKind(_ fromID: String?) -> (kind: VoiceVisualKind, shape: VoiceVisualShape?)? {
        guard let fromID, fromID.hasPrefix("vv-") else { return nil }
        let rest = String(fromID.dropFirst(3))
        if rest.hasPrefix("shape-"), let shape = VoiceVisualShape(rawValue: String(rest.dropFirst(6))) {
            return (.shape, shape)
        }
        guard let kind = VoiceVisualKind(rawValue: rest) else { return nil }
        return (kind, nil)
    }

    private static func normalized(_ raw: [[Double]], width: Double, height: Double) -> [VoiceVisualPoint] {
        raw.compactMap { pair in
            guard pair.count == 2, width > 0, height > 0 else { return nil }
            let u = pair[0] / width
            let v = pair[1] / height
            guard u >= 0, u <= 1, v >= 0, v <= 1 else { return nil }
            return VoiceVisualPoint(u: u, v: v)
        }
    }

    private static func checked(_ object: VoiceVisualObject) -> VoiceVisualObject? {
        guard let json = try? VoiceVisualEncoder.probeJSON(object),
              let event = try? VoiceVisualDecoder.event(from: json),
              let op = event.cue?.ops.first, case .upsert(let decoded) = op else { return nil }
        var stored = decoded
        stored.reveal = object.reveal
        return stored
    }

    private static func glassStyle(_ object: VoiceVisualObject) -> (stroke: String, fill: String, lineWidth: Double, dashed: Bool, fillOpacity: Double, opacity: Double) {
        let stroke = glassColor(object.style?.stroke)
        let width = min(16, max(0.5, object.style?.strokeWidthPt ?? 2))
        let fillOpacity = object.kind == .sticky ? 0.16 : 0
        return (stroke, object.kind == .sticky ? "orange" : "clear", width, false, fillOpacity, 1)
    }

    private static func glassColor(_ stroke: String?) -> String {
        guard let stroke else { return "red" }
        if WhiteboardInkColor.allowed(stroke) { return stroke }
        let folded = stroke.lowercased()
        let table = ["#e34242": "red", "#2f6fed": "blue", "#2e8b57": "green", "#e07a2f": "orange",
                     "#7a4dd6": "purple", "#2aa8b5": "cyan", "#1c1c1e": "ink"]
        return table[folded] ?? "ink"
    }

    private static func sceneStyle(stroke: String, lineWidth: Double) -> VoiceVisualStyle {
        let hex = ["red": "#E34242", "blue": "#2F6FED", "green": "#2E8B57", "orange": "#E07A2F",
                   "purple": "#7A4DD6", "cyan": "#2AA8B5", "ink": "#1C1C1E", "clear": "#000000"][stroke] ?? "#1C1C1E"
        return VoiceVisualStyle(stroke: hex, strokeWidthPt: min(12, max(0.5, lineWidth)), cornerRadiusPt: 0, opacity: 1)
    }

    private static func clampUnit(_ value: Double) -> Double { min(1, max(0, value)) }

    /// Opacity 0 keeps a future cue off the glass. The host's `presentedMarks` omits it,
    /// including any label, badge, or pill, until the cue time. Unscheduled marks stay visible.
    private static func visible(_ placed: Placed, bridge: WhiteboardCueBridge) -> Placed {
        let now = Double(bridge.clock.playheadMs)
        var projection = placed.projection
        for index in projection.objects.indices {
            projection.objects[index].opacity = shownOpacity(id: projection.objects[index].id, bridge: bridge, now: now)
        }
        return Placed(projection: projection, skipped: placed.skipped)
    }

    private static func shownOpacity(id: String, bridge: WhiteboardCueBridge, now: Double) -> Double {
        let mine = bridge.schedules.filter { $0.id == id }
        guard !mine.isEmpty else { return 1 }
        guard let start = mine.compactMap(\.atMs).min() else { return 0 }
        return now >= Double(start) ? 1 : 0
    }

    private static func validID(_ id: String) -> Bool {
        let bytes = Array(id.utf8)
        return (1...64).contains(bytes.count) && bytes.allSatisfy { byte in
            (65...90).contains(byte) || (97...122).contains(byte) || (48...57).contains(byte) || byte == 45 || byte == 95
        }
    }
}
