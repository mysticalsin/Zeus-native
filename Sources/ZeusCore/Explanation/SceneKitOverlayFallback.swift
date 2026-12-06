import Foundation

/// One F21 primitive drawn when SceneKit cannot. A parked glyph failed projection, or landed
/// outside the viewport, and was given a stable place inside it. Shade stays on solids.
public struct SceneKitOverlayGlyph: Equatable, Sendable {
    public var id: String
    public var shape: String
    public var accessibleDescription: String
    public var point: ExplanationVector3
    public var shade: Double?
    public var parked: Bool

    public init(id: String, shape: String, accessibleDescription: String, point: ExplanationVector3,
                shade: Double?, parked: Bool) {
        self.id = id
        self.shape = shape
        self.accessibleDescription = accessibleDescription
        self.point = point
        self.shade = shade
        self.parked = parked
    }
}

/// Flat drawing for the desktop card when SceneKit has no Metal device, or a test forces it.
/// Canvas diagrams stay on the canvas. This does not start SceneKit, capture, or a clock.
public enum SceneKitOverlayFallback {
    public static let solids: Set<ExplanationGeometry.Kind> = [.box, .sphere, .cylinder, .cone, .tube, .extrusion, .mesh]

    /// SceneKit draws only when Metal is present and the caller did not force the flat overlay.
    public static func useFlatOverlay(metalAvailable: Bool, forced: Bool = false) -> Bool {
        forced || !metalAvailable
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
        let radius = 8.0
        var parkedIndex = 0
        var used: [ExplanationVector3] = []
        func inside(_ point: ExplanationVector3) -> Bool {
            point.x.isFinite && point.y.isFinite && point.x >= radius && point.y >= radius
                && point.x <= viewport.width - radius && point.y <= viewport.height - radius
        }
        func park() -> ExplanationVector3 {
            let margin = min(16, max(1, min(viewport.width, viewport.height) / 4))
            let step = min(28, max(8, (min(viewport.width, viewport.height) - 2 * margin) / 2))
            let maxX = max(margin, viewport.width - margin)
            let maxY = max(margin, viewport.height - margin)
            let usable = max(step, viewport.height - 2 * margin)
            let rows = max(1, Int(usable / step))
            var point = ExplanationVector3(x: margin, y: margin, z: 0)
            var guardCount = 0
            while guardCount < 64 {
                let row = (parkedIndex + guardCount) % rows
                let column = (parkedIndex + guardCount) / rows
                point = .init(x: min(maxX, margin + Double(column) * step),
                              y: min(maxY, margin + Double(row) * step), z: 0)
                if !used.contains(point) { break }
                guardCount += 1
            }
            parkedIndex += 1
            used.append(point)
            return point
        }
        return marks.map { mark in
            let projected = mark.flatFallback ? nil : mark.points.first
            let onScreen = projected.flatMap { inside($0) ? $0 : nil }
            let point = onScreen ?? park()
            let shade = mark.kind == .callout ? nil : (mark.shade ?? VisualShade.factor(metalness: nil))
            return SceneKitOverlayGlyph(id: mark.id, shape: mark.text ?? "shape",
                                        accessibleDescription: mark.accessibleDescription,
                                        point: point, shade: shade, parked: onScreen == nil)
        }
    }
}
