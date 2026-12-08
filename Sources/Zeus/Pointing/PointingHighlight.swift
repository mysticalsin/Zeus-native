import AppKit
import ZeusCore

/// Hand-drawn ring, curved arrow, and ink on the click-through pointing overlay.
/// The companion may also fly there. This overlay is what stays when the spark is hidden.
@MainActor
enum PointingHighlight {
    private static var generation = 0

    @discardableResult
    static func show(ring: CGRect, label: String) -> Int {
        guard ring.width.isFinite, ring.height.isFinite, ring.width > 1, ring.height > 1,
              ring.minX.isFinite, ring.minY.isFinite else { return generation }
        generation += 1
        let mine = generation
        let model = MarkModel.shared
        let padded = ring.insetBy(dx: -6, dy: -6)
        let ringRect = WhiteboardRect(x: Double(padded.minX), y: Double(padded.minY),
                                      width: Double(padded.width), height: Double(padded.height))
        let rawSeed = Double(ring.minX).bitPattern &* 31
            &+ Double(ring.minY).bitPattern &* 17
            &+ UInt64(max(1, mine))
        let seed = max(1, rawSeed)
        let oval = WhiteboardHandDrawn.sketchyEllipse(in: ringRect, seed: seed, roughness: 0.55, samples: 40)
            .map { CGPoint(x: $0.x, y: $0.y) }

        let preferBelow = padded.minY >= 80
        let tipY = preferBelow ? Double(padded.minY) - 4 : Double(padded.maxY) + 4
        let tailOffset = max(42, Double(ring.height) * 0.45)
        let tailY = preferBelow ? tipY - tailOffset : tipY + tailOffset
        let tip = WhiteboardPoint(x: Double(ring.midX), y: tipY)
        let tail = WhiteboardPoint(x: Double(ring.midX) + max(24, Double(ring.width) * 0.25), y: tailY)
        let midCurve = WhiteboardPoint(
            x: (tail.x + tip.x) * 0.5 + 10,
            y: (tail.y + tip.y) * 0.5
        )
        let shaft = WhiteboardSketch.stroke(
            WhiteboardHandDrawn.smoothPolyline([tail, midCurve, tip], samplesPerSegment: 6),
            seed: seed ^ 0xA5A5,
            roughness: 0.45,
            weight: 3.0
        )
        let actualTip = shaft.last ?? tip
        var beforeTip = midCurve
        for index in stride(from: shaft.count - 2, through: 0, by: -1) {
            let candidate = shaft[index]
            if whiteboardDistance(candidate, actualTip) >= 16.0 {
                beforeTip = candidate
                break
            }
            beforeTip = candidate
        }
        let shaftLen = whiteboardDistance(tail, actualTip)
        let wings = WhiteboardHandDrawn.openArrowhead(
            tip: actualTip, before: beforeTip, width: 3.0, seed: seed, roughness: 0.48, shaftLength: shaftLen)

        var strokes: [[CGPoint]] = [oval, shaft.map { CGPoint(x: $0.x, y: $0.y) }]
        if wings.left.count >= 2 { strokes.append(wings.left.map { CGPoint(x: $0.x, y: $0.y) }) }
        if wings.right.count >= 2 { strokes.append(wings.right.map { CGPoint(x: $0.x, y: $0.y) }) }

        model.strokes = strokes
        model.pointerMarker = CGPoint(x: ring.midX, y: ring.midY)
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
