import Foundation

/// Arc-length prefix of a polyline. The fraction is applied after the object's transform,
/// so a non-uniform scale does not change which portion of the stroke is visible.
public enum VisualPathMath {
    public static func length(_ points: [ExplanationVector3]) -> Double {
        zip(points, points.dropFirst()).reduce(0) { total, pair in
            let dx = pair.1.x - pair.0.x, dy = pair.1.y - pair.0.y
            return total + sqrt(dx * dx + dy * dy)
        }
    }

    /// Empty when `fraction` is not positive. The full polyline when `fraction` is at least 1.
    public static func prefix(_ points: [ExplanationVector3], fraction: Double) -> [ExplanationVector3] {
        guard fraction.isFinite, fraction > 0, let first = points.first else { return [] }
        if fraction >= 1 { return points }
        let lengths = zip(points, points.dropFirst()).map { pair -> Double in
            let dx = pair.1.x - pair.0.x, dy = pair.1.y - pair.0.y
            return sqrt(dx * dx + dy * dy)
        }
        var remaining = lengths.reduce(0, +) * fraction
        var result = [first]
        for (index, segment) in lengths.enumerated() where segment > 0 {
            let start = points[index], end = points[index + 1]
            if remaining >= segment {
                result.append(end)
                remaining -= segment
                if remaining <= 0.000000001 { break }
            } else {
                let t = remaining / segment
                result.append(.init(x: start.x + (end.x - start.x) * t, y: start.y + (end.y - start.y) * t, z: 0))
                break
            }
        }
        return result
    }
}

public struct VisualDrawMark: Equatable, Sendable {
    public enum Kind: String, Equatable, Sendable {
        case path, arrow, underline, card, chart, highlight, callout, pill, frame, ring, point
        case connector, primitive, photo
    }

    public var id: String
    public var kind: Kind
    public var points: [ExplanationVector3]
    public var text: String?
    public var accessibleDescription: String
    public var reveal: Double
    /// True when a 3D point could not be projected, or a connector lost an endpoint.
    public var flatFallback: Bool
    /// Supplied chart values after `ExplanationChartMath` accepts them. Nil when the chart is refused.
    public var chartValues: [Double]?
    public var chartRejected: String?
    public var clickThrough: Bool
    public var performsAction: Bool
    public var arrowhead: [ExplanationVector3]
    public var units: String?
    public var provenance: String?
    public var includesBaseline: Bool
    public var shade: Double?
    public var lineWidth: Double
    public var labelPoint: ExplanationVector3?
    public var guidance: String?

    public init(id: String, kind: Kind, points: [ExplanationVector3] = [], text: String? = nil,
                accessibleDescription: String, reveal: Double = 1, flatFallback: Bool = false,
                chartValues: [Double]? = nil, chartRejected: String? = nil,
                clickThrough: Bool = true, performsAction: Bool = false,
                arrowhead: [ExplanationVector3] = [], units: String? = nil, provenance: String? = nil,
                includesBaseline: Bool = false, shade: Double? = nil, lineWidth: Double = 2,
                labelPoint: ExplanationVector3? = nil, guidance: String? = nil) {
        self.id = id
        self.kind = kind
        self.points = points
        self.text = text
        self.accessibleDescription = accessibleDescription
        self.reveal = reveal
        self.flatFallback = flatFallback
        self.chartValues = chartValues
        self.chartRejected = chartRejected
        self.clickThrough = clickThrough
        self.performsAction = performsAction
        self.arrowhead = arrowhead
        self.units = units
        self.provenance = provenance
        self.includesBaseline = includesBaseline
        self.shade = shade
        self.lineWidth = lineWidth
        self.labelPoint = labelPoint
        self.guidance = guidance
    }
}

public struct VisualDrawFrame: Equatable, Sendable {
    public var marks: [VisualDrawMark]
    public var admitted: [CueScheduleEntry]
    public var heldForBuffering: Bool

    public init(marks: [VisualDrawMark], admitted: [CueScheduleEntry] = [], heldForBuffering: Bool = false) {
        self.marks = marks
        self.admitted = admitted
        self.heldForBuffering = heldForBuffering
    }

    public func mark(_ id: String) -> VisualDrawMark? { marks.first { $0.id == id } }
}

/// Portable draw list for explanation scenes. SwiftUI Canvas and SceneKit stay on macOS;
/// this evaluates the same scene data into marks a harness can measure.
/// Reduced Motion snaps a partial reveal to fully shown. Reveal at zero stays hidden.
public enum VisualPrimitiveRenderer {
    /// `clock` is the overlay presentation pose. Nil keeps the rest drawing: no spin and no flow
    /// markers, which is what the section-13 gallery measures. A clock draws the same parts after
    /// their spin and lays flow markers on the path at that pose.
    public static func render(_ scene: ExplanationScene, reduceMotion: Bool = false,
                              assets: [String: VisualAssetRecord] = [:],
                              clock: ExplanationModelClock? = nil) -> VisualDrawFrame {
        var marks: [VisualDrawMark] = []
        let viewport = scene.canvasSize
        for object in scene.objects.values.sorted(by: { $0.id < $1.id }) {
            if let mark = canvasMark(object, scene: scene, reduceMotion: reduceMotion, viewport: viewport, assets: assets) {
                marks.append(mark)
            }
        }
        if let model = scene.model {
            for part in model.parts.values.sorted(by: { $0.id < $1.id }) {
                guard part.visible else { continue }
                if model.cutaway.style == .hide, model.cutaway.partIDs.contains(part.id) { continue }
                marks.append(contentsOf: partMarks(part, camera: scene.camera, viewport: viewport, clock: clock, reduceMotion: reduceMotion))
            }
            if clock != nil {
                for flow in model.flows.values.sorted(by: { $0.id < $1.id }) {
                    marks.append(contentsOf: flowMarks(flow, model: model, camera: scene.camera, viewport: viewport,
                                                       clock: clock, reduceMotion: reduceMotion))
                }
            }
            for callout in model.callouts.values.sorted(by: { $0.id < $1.id }) where callout.visible {
                marks.append(calloutMark(callout, model: model, camera: scene.camera, viewport: viewport))
            }
        }
        return VisualDrawFrame(marks: marks)
    }

    private static func canvasMark(_ object: ExplanationObject, scene: ExplanationScene,
                                   reduceMotion: Bool, viewport: ExplanationSize2,
                                   assets: [String: VisualAssetRecord]) -> VisualDrawMark? {
        var reveal = object.reveal
        if reduceMotion, reveal > 0, reveal < 1 { reveal = 1 }
        guard object.style.opacity > 0, reveal > 0 else { return nil }
        switch object.geometry.kind {
        case .path, .arrow, .underline:
            let mapped = (object.geometry.points ?? []).map { apply(object.transform, $0.x, $0.y) }
            let shown = VisualPathMath.prefix(mapped, fraction: reveal)
            guard shown.count >= 2 else { return nil }
            let kind: VisualDrawMark.Kind = object.geometry.kind == .arrow ? .arrow : object.geometry.kind == .underline ? .underline : .path
            let headed = object.geometry.kind == .arrow || (object.geometry.kind == .path && object.text != nil)
            let tip = shown[shown.count - 1]
            let tail = shown[shown.count - 2]
            let arrowhead = headed ? VisualArrowhead.head(tail: tail, tip: tip) : []
            let label = (object.geometry.kind == .arrow || object.text != nil) ? labelPoint(tail: tail, tip: tip) : nil
            return VisualDrawMark(id: object.id, kind: kind, points: shown, text: object.text,
                                  accessibleDescription: object.accessibleDescription, reveal: reveal,
                                  arrowhead: arrowhead, lineWidth: object.style.lineWidth, labelPoint: label)
        case .connector:
            let from = object.geometry.fromID.flatMap { scene.objects[$0] }.flatMap(center)
            let to = object.geometry.toID.flatMap { scene.objects[$0] }.flatMap(center)
            if let from, let to {
                return VisualDrawMark(id: object.id, kind: .connector, points: [from, to],
                                      accessibleDescription: object.accessibleDescription, reveal: reveal)
            }
            return VisualDrawMark(id: object.id, kind: .connector, accessibleDescription: object.accessibleDescription,
                                  reveal: reveal, flatFallback: true, chartRejected: "Missing anchor")
        case .card, .highlight, .roundedRectangle, .region, .chart, .timeline, .image:
            if object.geometry.kind == .chart || object.geometry.kind == .timeline {
                return chartMark(object, reveal: reveal)
            }
            if object.geometry.kind == .image {
                return photoMark(object, reveal: reveal, assets: assets)
            }
            let kind: VisualDrawMark.Kind = object.geometry.kind == .card ? .card
                : object.geometry.kind == .highlight ? .highlight : .frame
            let corners = kind == .highlight ? huggedCorners(object) : rectCorners(object)
            let text = kind == .card ? VisualCardText.visible(object.text ?? "", reveal: reveal) : object.text
            return VisualDrawMark(id: object.id, kind: kind, points: corners, text: text,
                                  accessibleDescription: object.accessibleDescription, reveal: reveal,
                                  lineWidth: object.style.lineWidth)
        case .badge:
            let radius = (object.geometry.radius ?? 0) * object.transform.scale.x
            let center = badgeCenter(object, scene: scene, radius: radius)
            let guidance = VisualGuidance(rawValue: object.text ?? "")?.rawValue
            return VisualDrawMark(id: object.id, kind: .pill, points: [center, .init(x: center.x + radius, y: center.y, z: 0)],
                                  text: object.text, accessibleDescription: object.accessibleDescription, reveal: reveal,
                                  performsAction: false, lineWidth: object.style.lineWidth, guidance: guidance)
        case .ring, .point:
            let center = apply(object.transform, 0, 0)
            let radius = (object.geometry.radius ?? 0) * object.transform.scale.x
            return VisualDrawMark(id: object.id, kind: object.geometry.kind == .ring ? .ring : .point,
                                  points: [center, .init(x: center.x + radius, y: center.y, z: 0)],
                                  text: object.text, accessibleDescription: object.accessibleDescription, reveal: reveal)
        case .label:
            let origin = apply(object.transform, 0, 0)
            return VisualDrawMark(id: object.id, kind: .callout, points: [origin], text: object.text,
                                  accessibleDescription: object.accessibleDescription, reveal: reveal)
        case .box, .sphere, .cylinder, .cone, .tube, .extrusion, .mesh:
            return primitiveMark(id: object.id, shape: object.geometry.kind.rawValue,
                                description: object.accessibleDescription,
                                world: object.transform.position, camera: scene.camera, viewport: viewport)
        case .group:
            return nil
        }
    }

    private static func chartMark(_ object: ExplanationObject, reveal: Double) -> VisualDrawMark {
        let geometry = object.geometry
        let plan = ExplanationChartMath.plan(kind: geometry.kind, values: geometry.values ?? [],
                                             labels: geometry.labels ?? [], axis: geometry.axis)
        switch plan {
        case .rejected(let reason):
            return VisualDrawMark(id: object.id, kind: .chart, text: reason,
                                  accessibleDescription: object.accessibleDescription, reveal: reveal,
                                  flatFallback: true, chartRejected: reason)
        case .plan(let chart):
            let summary = VisualChartReadout.summarize(kind: geometry.kind, values: geometry.values ?? [],
                                                      labels: geometry.labels ?? [], axis: geometry.axis,
                                                      accessible: object.accessibleDescription)
            return VisualDrawMark(id: object.id, kind: .chart, text: chart.sourceNote,
                                  accessibleDescription: summary?.accessible ?? object.accessibleDescription, reveal: reveal,
                                  chartValues: chart.marks.map(\.value), units: summary?.units,
                                  provenance: chart.sourceNote, includesBaseline: summary?.includesBaseline ?? false)
        }
    }

    private static func photoMark(_ object: ExplanationObject, reveal: Double,
                                 assets: [String: VisualAssetRecord]) -> VisualDrawMark {
        let record = object.assetID.flatMap { assets[$0] }
        switch VisualAssetPolicy.decide(record) {
        case .fallback(let message):
            return VisualDrawMark(id: object.id, kind: .photo, text: message,
                                  accessibleDescription: object.accessibleDescription, reveal: reveal, flatFallback: true)
        case .show(let aspect, let caption):
            let width = object.geometry.size?.x ?? 0
            let height = object.geometry.size?.y ?? 0
            let fitted = VisualAssetPolicy.fit(containerWidth: width, containerHeight: height, aspect: aspect)
            let origin = apply(object.transform, 0, 0)
            let corners = [
                origin,
                apply(object.transform, fitted.width, 0),
                apply(object.transform, fitted.width, fitted.height),
                apply(object.transform, 0, fitted.height),
            ]
            return VisualDrawMark(id: object.id, kind: .photo, points: corners, text: caption,
                                  accessibleDescription: object.accessibleDescription + " " + caption, reveal: reveal)
        }
    }

    private static func partMarks(_ part: ExplanationPart, camera: ExplanationCamera,
                                  viewport: ExplanationSize2, clock: ExplanationModelClock?,
                                  reduceMotion: Bool) -> [VisualDrawMark] {
        switch part.kind {
        case .recipe:
            guard let recipe = part.recipe else { return [] }
            let angle = reduceMotion ? 0 : (clock?.spinAngles[part.id] ?? 0)
            let axis = part.spin?.axis ?? .z
            return ExplanationRecipes.primitives(recipe).map { primitive in
                var local = primitive.position
                if let spin = primitive.spin, clock != nil, angle != 0 {
                    local = rotated(local, around: spin.pivot, angle: angle * spin.factor, axis: axis)
                }
                let world = worldPoint(local, part.transform)
                let shape: String
                switch primitive.shape {
                case .box: shape = "box"
                case .cylinder: shape = "cylinder"
                case .sphere: shape = "sphere"
                }
                return primitiveMark(id: "\(part.id).\(primitive.name)", shape: shape,
                                    description: part.accessibleDescription, world: world,
                                    camera: camera, viewport: viewport, metalness: part.material.metalness)
            }
        case .box, .cylinder, .sphere, .group:
            let shape = part.kind == .group ? "group" : part.kind.rawValue
            guard part.kind != .group else { return [] }
            return [primitiveMark(id: part.id, shape: shape, description: part.accessibleDescription,
                                 world: part.transform.position, camera: camera, viewport: viewport,
                                 metalness: part.material.metalness)]
        }
    }

    private static func flowMarks(_ flow: ExplanationFlow, model: ExplanationModel3D, camera: ExplanationCamera,
                                  viewport: ExplanationSize2, clock: ExplanationModelClock?,
                                  reduceMotion: Bool) -> [VisualDrawMark] {
        guard flow.active, let path = model.paths[flow.pathID] else { return [] }
        let progress = reduceMotion ? 0 : (clock?.flowProgress[flow.id] ?? 0)
        return ExplanationFlowMath.markers(for: flow, path: path, progress: progress).enumerated().map { index, marker in
            primitiveMark(id: "\(flow.id).\(index)", shape: "flow", description: "Flow \(flow.id)",
                          world: marker.position, camera: camera, viewport: viewport)
        }
    }

    /// Right-handed spin about `axis` through `pivot`. The same rule poses a SceneKit spinner.
    private static func rotated(_ point: ExplanationVector3, around pivot: ExplanationVector3,
                                angle: Double, axis: ExplanationAxis) -> ExplanationVector3 {
        let x = point.x - pivot.x, y = point.y - pivot.y, z = point.z - pivot.z
        let cosine = cos(angle), sine = sin(angle)
        let turned: ExplanationVector3
        switch axis {
        case .x: turned = .init(x: x, y: y * cosine - z * sine, z: y * sine + z * cosine)
        case .y: turned = .init(x: x * cosine + z * sine, y: y, z: -x * sine + z * cosine)
        case .z: turned = .init(x: x * cosine - y * sine, y: x * sine + y * cosine, z: z)
        }
        return .init(x: pivot.x + turned.x, y: pivot.y + turned.y, z: pivot.z + turned.z)
    }

    private static func calloutMark(_ callout: ExplanationCallout, model: ExplanationModel3D,
                                    camera: ExplanationCamera, viewport: ExplanationSize2) -> VisualDrawMark {
        let origin = callout.partID.flatMap { model.parts[$0]?.transform.position } ?? .zero
        let world = ExplanationVector3(x: origin.x + callout.anchor.x, y: origin.y + callout.anchor.y,
                                       z: origin.z + callout.anchor.z)
        var mark = primitiveMark(id: callout.id, shape: "callout", description: callout.text,
                                world: world, camera: camera, viewport: viewport)
        mark = VisualDrawMark(id: callout.id, kind: .callout, points: mark.points, text: callout.text,
                              accessibleDescription: callout.text, reveal: 1, flatFallback: mark.flatFallback)
        return mark
    }

    private static func primitiveMark(id: String, shape: String, description: String,
                                      world: ExplanationVector3, camera: ExplanationCamera,
                                      viewport: ExplanationSize2, metalness: Double? = nil) -> VisualDrawMark {
        if let projected = ExplanationProjection.project(world, camera: camera, viewport: viewport) {
            return VisualDrawMark(id: id, kind: .primitive,
                                  points: [.init(x: projected.x, y: projected.y, z: 0)],
                                  text: shape, accessibleDescription: description,
                                  shade: shape == "callout" ? nil : VisualShade.factor(metalness: metalness))
        }
        return VisualDrawMark(id: id, kind: .primitive, text: shape, accessibleDescription: description, flatFallback: true)
    }

    /// Yaw around Y, then scale, then translate. A zero rotation leaves the local point unchanged.
    private static func worldPoint(_ local: ExplanationVector3, _ transform: ExplanationTransform) -> ExplanationVector3 {
        let yaw = transform.rotation.y
        let cosine = cos(yaw), sine = sin(yaw)
        let x = local.x * cosine + local.z * sine
        let z = -local.x * sine + local.z * cosine
        return .init(x: transform.position.x + x * transform.scale.x,
                     y: transform.position.y + local.y * transform.scale.y,
                     z: transform.position.z + z * transform.scale.z)
    }

    private static func apply(_ transform: ExplanationTransform, _ x: Double, _ y: Double) -> ExplanationVector3 {
        let cosine = cos(transform.rotation.z), sine = sin(transform.rotation.z)
        let scaledX = x * transform.scale.x, scaledY = y * transform.scale.y
        return .init(x: cosine * scaledX - sine * scaledY + transform.position.x,
                     y: sine * scaledX + cosine * scaledY + transform.position.y, z: 0)
    }

    /// A badge left at the origin is placed around the first card or frame. An explicit position stays put.
    /// The same scene produces the same center; the clock does not enter this choice.
    private static func badgeCenter(_ object: ExplanationObject, scene: ExplanationScene, radius: Double) -> ExplanationVector3 {
        guard object.transform.position == .zero,
              let anchor = scene.objects.values.sorted(by: { $0.id < $1.id }).first(where: {
                  $0.id != object.id && ($0.geometry.kind == .roundedRectangle || $0.geometry.kind == .card || $0.geometry.kind == .highlight)
              }), let size = anchor.geometry.size else {
            return apply(object.transform, 0, 0)
        }
        let anchorRect = VisualRect(x: anchor.transform.position.x, y: anchor.transform.position.y, width: size.x, height: size.y)
        let obstacles = scene.objects.values.compactMap { other -> VisualRect? in
            guard other.id != object.id, let size = other.geometry.size, size.x > 0, size.y > 0 else { return nil }
            return VisualRect(x: other.transform.position.x, y: other.transform.position.y, width: size.x, height: size.y)
        }
        let canvas = VisualRect(x: 0, y: 0, width: scene.canvasSize.width, height: scene.canvasSize.height)
        let placed = VisualPillPlacement.place(anchor: anchorRect,
                                               pillSize: .init(width: radius * 2, height: radius * 2),
                                               obstacles: obstacles, canvas: canvas)
        return placed.center
    }

    private static func huggedCorners(_ object: ExplanationObject) -> [ExplanationVector3] {
        let width = object.geometry.size?.x ?? 0
        let height = object.geometry.size?.y ?? 0
        let bounds = VisualRect(x: object.transform.position.x, y: object.transform.position.y, width: width, height: height)
        let hugged = VisualBoundHug.hug(bounds: bounds, offset: object.style.lineWidth, cornerRadius: object.geometry.radius ?? 8)
        let frame = hugged.frame
        return [
            .init(x: frame.x, y: frame.y, z: 0),
            .init(x: frame.maxX, y: frame.y, z: 0),
            .init(x: frame.maxX, y: frame.maxY, z: 0),
            .init(x: frame.x, y: frame.maxY, z: 0),
        ]
    }

    private static func labelPoint(tail: ExplanationVector3, tip: ExplanationVector3) -> ExplanationVector3 {
        let dx = tip.x - tail.x, dy = tip.y - tail.y
        let span = sqrt(dx * dx + dy * dy)
        let px = span > 0.001 ? -dy / span : 0
        let py = span > 0.001 ? dx / span : -1
        return .init(x: tip.x + px * 14, y: tip.y + py * 14, z: 0)
    }

    private static func rectCorners(_ object: ExplanationObject) -> [ExplanationVector3] {
        let width = object.geometry.size?.x ?? 0
        let height = object.geometry.size?.y ?? 0
        return [(0, 0), (width, 0), (width, height), (0, height)].map { apply(object.transform, $0.0, $0.1) }
    }

    private static func center(_ object: ExplanationObject) -> ExplanationVector3? {
        switch object.geometry.kind {
        case .badge, .ring, .point:
            return apply(object.transform, 0, 0)
        case .card, .highlight, .roundedRectangle, .region, .chart, .timeline, .image, .label:
            let corners = rectCorners(object)
            guard !corners.isEmpty else { return nil }
            let count = Double(corners.count)
            return .init(x: corners.reduce(0) { $0 + $1.x } / count,
                         y: corners.reduce(0) { $0 + $1.y } / count, z: 0)
        default:
            return nil
        }
    }
}
