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
        case connector, primitive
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

    public init(id: String, kind: Kind, points: [ExplanationVector3] = [], text: String? = nil,
                accessibleDescription: String, reveal: Double = 1, flatFallback: Bool = false,
                chartValues: [Double]? = nil, chartRejected: String? = nil) {
        self.id = id
        self.kind = kind
        self.points = points
        self.text = text
        self.accessibleDescription = accessibleDescription
        self.reveal = reveal
        self.flatFallback = flatFallback
        self.chartValues = chartValues
        self.chartRejected = chartRejected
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
    public static func render(_ scene: ExplanationScene, reduceMotion: Bool = false) -> VisualDrawFrame {
        var marks: [VisualDrawMark] = []
        let viewport = scene.canvasSize
        for object in scene.objects.values.sorted(by: { $0.id < $1.id }) {
            if let mark = canvasMark(object, scene: scene, reduceMotion: reduceMotion, viewport: viewport) {
                marks.append(mark)
            }
        }
        if let model = scene.model {
            for part in model.parts.values.sorted(by: { $0.id < $1.id }) {
                guard part.visible else { continue }
                if model.cutaway.style == .hide, model.cutaway.partIDs.contains(part.id) { continue }
                marks.append(contentsOf: partMarks(part, camera: scene.camera, viewport: viewport))
            }
            for callout in model.callouts.values.sorted(by: { $0.id < $1.id }) where callout.visible {
                marks.append(calloutMark(callout, model: model, camera: scene.camera, viewport: viewport))
            }
        }
        return VisualDrawFrame(marks: marks)
    }

    private static func canvasMark(_ object: ExplanationObject, scene: ExplanationScene,
                                   reduceMotion: Bool, viewport: ExplanationSize2) -> VisualDrawMark? {
        var reveal = object.reveal
        if reduceMotion, reveal > 0, reveal < 1 { reveal = 1 }
        guard object.style.opacity > 0, reveal > 0 else { return nil }
        switch object.geometry.kind {
        case .path, .arrow, .underline:
            let mapped = (object.geometry.points ?? []).map { apply(object.transform, $0.x, $0.y) }
            let shown = VisualPathMath.prefix(mapped, fraction: reveal)
            guard shown.count >= 2 else { return nil }
            let kind: VisualDrawMark.Kind = object.geometry.kind == .arrow ? .arrow : object.geometry.kind == .underline ? .underline : .path
            return VisualDrawMark(id: object.id, kind: kind, points: shown, text: object.text,
                                  accessibleDescription: object.accessibleDescription, reveal: reveal)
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
                return VisualDrawMark(id: object.id, kind: .card, text: "Image unavailable",
                                      accessibleDescription: object.accessibleDescription, reveal: reveal, flatFallback: true)
            }
            let corners = rectCorners(object)
            let kind: VisualDrawMark.Kind = object.geometry.kind == .card ? .card
                : object.geometry.kind == .highlight ? .highlight : .frame
            return VisualDrawMark(id: object.id, kind: kind, points: corners, text: object.text,
                                  accessibleDescription: object.accessibleDescription, reveal: reveal)
        case .badge:
            let center = apply(object.transform, 0, 0)
            let radius = (object.geometry.radius ?? 0) * object.transform.scale.x
            return VisualDrawMark(id: object.id, kind: .pill, points: [center, apply(object.transform, radius, 0)],
                                  text: object.text, accessibleDescription: object.accessibleDescription, reveal: reveal)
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
            return VisualDrawMark(id: object.id, kind: .chart, text: chart.sourceNote,
                                  accessibleDescription: object.accessibleDescription, reveal: reveal,
                                  chartValues: chart.marks.map(\.value))
        }
    }

    private static func partMarks(_ part: ExplanationPart, camera: ExplanationCamera,
                                  viewport: ExplanationSize2) -> [VisualDrawMark] {
        switch part.kind {
        case .recipe:
            guard let recipe = part.recipe else { return [] }
            return ExplanationRecipes.primitives(recipe).map { primitive in
                let world = ExplanationVector3(
                    x: part.transform.position.x + primitive.position.x,
                    y: part.transform.position.y + primitive.position.y,
                    z: part.transform.position.z + primitive.position.z)
                let shape: String
                switch primitive.shape {
                case .box: shape = "box"
                case .cylinder: shape = "cylinder"
                case .sphere: shape = "sphere"
                }
                return primitiveMark(id: "\(part.id).\(primitive.name)", shape: shape,
                                    description: part.accessibleDescription, world: world,
                                    camera: camera, viewport: viewport)
            }
        case .box, .cylinder, .sphere, .group:
            let shape = part.kind == .group ? "group" : part.kind.rawValue
            guard part.kind != .group else { return [] }
            return [primitiveMark(id: part.id, shape: shape, description: part.accessibleDescription,
                                 world: part.transform.position, camera: camera, viewport: viewport)]
        }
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
                                      viewport: ExplanationSize2) -> VisualDrawMark {
        if let projected = ExplanationProjection.project(world, camera: camera, viewport: viewport) {
            return VisualDrawMark(id: id, kind: .primitive,
                                  points: [.init(x: projected.x, y: projected.y, z: 0)],
                                  text: shape, accessibleDescription: description)
        }
        return VisualDrawMark(id: id, kind: .primitive, text: shape, accessibleDescription: description, flatFallback: true)
    }

    private static func apply(_ transform: ExplanationTransform, _ x: Double, _ y: Double) -> ExplanationVector3 {
        let cosine = cos(transform.rotation.z), sine = sin(transform.rotation.z)
        let scaledX = x * transform.scale.x, scaledY = y * transform.scale.y
        return .init(x: cosine * scaledX - sine * scaledY + transform.position.x,
                     y: sine * scaledX + cosine * scaledY + transform.position.y, z: 0)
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
