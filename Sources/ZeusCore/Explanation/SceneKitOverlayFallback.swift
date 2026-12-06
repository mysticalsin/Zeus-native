import Foundation

/// How an F21 primitive reads when SceneKit cannot draw it. A mark is a callout or a kind
/// that has no silhouette (tube, extrusion, mesh).
public enum SceneKitOverlaySilhouette: String, Equatable, Sendable {
    case box, sphere, cylinder, cone, mark
}

/// One F21 primitive drawn when SceneKit cannot. A parked glyph failed projection, or landed
/// outside the viewport, and was given a stable place inside it. Shade stays on solids.
public struct SceneKitOverlayGlyph: Equatable, Sendable {
    public var id: String
    public var shape: String
    public var accessibleDescription: String
    public var point: ExplanationVector3
    public var shade: Double?
    public var parked: Bool
    public var silhouette: SceneKitOverlaySilhouette

    public init(id: String, shape: String, accessibleDescription: String, point: ExplanationVector3,
                shade: Double?, parked: Bool, silhouette: SceneKitOverlaySilhouette) {
        self.id = id
        self.shape = shape
        self.accessibleDescription = accessibleDescription
        self.point = point
        self.shade = shade
        self.parked = parked
        self.silhouette = silhouette
    }
}

/// Flat drawing for the desktop card when SceneKit has no Metal device, or a caller forces it.
/// Canvas diagrams stay on the canvas. This does not start SceneKit, capture, or a clock.
public enum SceneKitOverlayFallback {
    public static let solids: Set<ExplanationGeometry.Kind> = [.box, .sphere, .cylinder, .cone, .tube, .extrusion, .mesh]
    public static let glyphRadius = 8.0
    public static let labelGap = 6.0
    public static let labelAdvance = 6.2
    public static let labelInset = 4.0

    /// SceneKit draws only when Metal is present and the caller did not force the flat overlay.
    public static func useFlatOverlay(metalAvailable: Bool, forced: Bool = false) -> Bool {
        forced || !metalAvailable
    }

    public static func silhouette(for shape: String) -> SceneKitOverlaySilhouette {
        switch shape {
        case "box": return .box
        case "sphere": return .sphere
        case "cylinder": return .cylinder
        case "cone": return .cone
        default: return .mark
        }
    }

    public static func labelWidth(shape: String) -> Double {
        Double(max(shape.count, 1)) * labelAdvance
    }

    /// Pulls a glyph left until its one-word label fits, and keeps the center inside the viewport.
    /// A viewport too narrow for the label keeps the center on the left inset; the label may still clip.
    public static func centerKeepingTheLabelInside(_ point: ExplanationVector3, shape: String,
                                                   viewport: ExplanationSize2) -> ExplanationVector3 {
        guard viewport.width >= 1, viewport.height >= 1, point.x.isFinite, point.y.isFinite else {
            return .init(x: 0, y: 0, z: 0)
        }
        let needed = glyphRadius + labelGap + labelWidth(shape: shape)
        let glyphMaxX = max(glyphRadius, viewport.width - glyphRadius)
        let labelMaxX = viewport.width - labelInset - needed
        let hi = max(0, min(glyphMaxX, labelMaxX))
        let lo = min(glyphRadius, hi)
        let yLimit = max(glyphRadius, viewport.height - glyphRadius)
        return .init(x: min(max(point.x, lo), hi),
                     y: min(max(point.y, glyphRadius), yLimit),
                     z: 0)
    }

    public static func glyphs(for scene: ExplanationScene) -> [SceneKitOverlayGlyph] {
        let viewport = scene.canvasSize
        guard viewport.width >= 1, viewport.height >= 1 else { return [] }
        let marks = VisualPrimitiveRenderer.render(scene).marks.filter { isOverlayMark($0, scene: scene) }
        return place(marks, viewport: viewport)
    }

    /// One spoken line for the overlay. Parked primitives say they are a flat fallback.
    public static func spokenSummary(_ glyphs: [SceneKitOverlayGlyph]) -> String {
        glyphs.map { glyph in
            let place = glyph.parked ? "flat fallback" : "projected"
            return "\(glyph.shape), \(place). \(glyph.accessibleDescription)"
        }.joined(separator: " ")
    }

    private static func isOverlayMark(_ mark: VisualDrawMark, scene: ExplanationScene) -> Bool {
        if let object = scene.objects[mark.id] {
            return mark.kind == .primitive && object.space == .world && solids.contains(object.geometry.kind)
        }
        guard let model = scene.model else { return false }
        if model.callouts[mark.id] != nil { return mark.kind == .callout }
        if model.parts[mark.id] != nil { return mark.kind == .primitive && model.parts[mark.id]?.kind != .group }
        guard mark.kind == .primitive, let dot = mark.id.firstIndex(of: ".") else { return false }
        let parent = String(mark.id[..<dot])
        return model.parts[parent]?.kind == .recipe
    }

    private static func place(_ marks: [VisualDrawMark], viewport: ExplanationSize2) -> [SceneKitOverlayGlyph] {
        let margin = min(16, max(1, min(viewport.width, viewport.height) / 4))
        let step = min(28, max(8, (min(viewport.width, viewport.height) - 2 * margin) / 2))
        let maxX = max(margin, viewport.width - margin)
        let maxY = max(margin, viewport.height - margin)
        let usable = max(step, viewport.height - 2 * margin)
        let rows = max(1, Int(usable / step))
        var parkedIndex = 0
        var used: [ExplanationVector3] = []

        func clashes(_ point: ExplanationVector3) -> Bool {
            used.contains { other in
                let dx = other.x - point.x, dy = other.y - point.y
                return dx * dx + dy * dy < 16 * 16
            }
        }
        func inside(_ point: ExplanationVector3) -> Bool {
            point.x >= glyphRadius && point.y >= glyphRadius
                && point.x <= viewport.width - glyphRadius && point.y <= viewport.height - glyphRadius
        }
        func park(shape: String) -> ExplanationVector3 {
            var point = centerKeepingTheLabelInside(.init(x: margin, y: margin, z: 0), shape: shape, viewport: viewport)
            var guardCount = 0
            while guardCount < 64 {
                let row = (parkedIndex + guardCount) % rows
                let column = (parkedIndex + guardCount) / rows
                let raw = ExplanationVector3(x: min(maxX, margin + Double(column) * step),
                                             y: min(maxY, margin + Double(row) * step), z: 0)
                point = centerKeepingTheLabelInside(raw, shape: shape, viewport: viewport)
                if !clashes(point) { break }
                guardCount += 1
            }
            parkedIndex += 1
            used.append(point)
            return point
        }

        return marks.map { mark in
            let shape = mark.kind == .callout ? "callout" : (mark.text ?? "shape")
            let projected = mark.flatFallback ? nil : mark.points.first
            let onScreen = projected.flatMap { inside($0) ? $0 : nil }
            let point: ExplanationVector3
            let parked: Bool
            if let onScreen {
                point = centerKeepingTheLabelInside(onScreen, shape: shape, viewport: viewport)
                parked = false
                used.append(point)
            } else {
                point = park(shape: shape)
                parked = true
            }
            let shade = mark.kind == .callout ? nil : (mark.shade ?? VisualShade.factor(metalness: nil))
            return SceneKitOverlayGlyph(id: mark.id, shape: shape, accessibleDescription: mark.accessibleDescription,
                                        point: point, shade: shade, parked: parked, silhouette: silhouette(for: shape))
        }
    }
}
