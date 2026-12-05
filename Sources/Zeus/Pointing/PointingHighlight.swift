import AppKit

/// Ring, arrow, and ink on the click-through pointing overlay.
/// The companion may also fly there. This overlay is what stays when the spark is hidden.
@MainActor
enum PointingHighlight {
    private static var generation = 0

    @discardableResult
    static func show(ring: CGRect, label: String) -> Int {
        guard ring.width > 1, ring.height > 1,
              ring.minX.isFinite, ring.minY.isFinite else { return generation }
        generation += 1
        let mine = generation
        let model = MarkModel.shared
        let box = [
            CGPoint(x: ring.minX, y: ring.minY),
            CGPoint(x: ring.maxX, y: ring.minY),
            CGPoint(x: ring.maxX, y: ring.maxY),
            CGPoint(x: ring.minX, y: ring.maxY),
            CGPoint(x: ring.minX, y: ring.minY),
        ]
        let tip = CGPoint(x: ring.midX, y: ring.midY)
        let tail = CGPoint(x: ring.midX, y: ring.maxY + max(28, ring.height * 0.35))
        model.strokes = [box, [tail, tip]]
        model.pointerMarker = tip
        model.caption = String(label.prefix(40))
        MarkOverlay.shared.show(capturingMouse: false)
        return mine
    }

    /// Drops this highlight when a newer one has not replaced it and the pointer is not drawing.
    static func clear(generation shown: Int) {
        guard shown == generation, !MarkOverlay.shared.capturesMouse else { return }
        let model = MarkModel.shared
        model.strokes = []
        model.pointerMarker = nil
        model.caption = ""
        MarkOverlay.shared.hide()
    }
}
