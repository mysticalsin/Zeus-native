import Foundation

/// Progressive auto-framing for lessons: the camera frames the bounding sphere of the parts revealed so
/// far, so a lesson starts close on the first part and pulls back as the mechanism builds up.
/// Pure so the maths is tested without SceneKit.
public enum VisualizeProgressiveFraming {
    /// Breathing room around the sphere so parts never touch the panel edge.
    public static let margin = 1.18

    public static func boundingSphere(of parts: [VisualizePartSpec]) -> (center: VisualizeVec3, radius: Double)? {
        let boxes = VisualizeSceneMetrics.worldBoxes(for: parts)
        guard !boxes.isEmpty else { return nil }
        var minimum = VisualizeVec3(x: .infinity, y: .infinity, z: .infinity)
        var maximum = VisualizeVec3(x: -.infinity, y: -.infinity, z: -.infinity)
        for box in boxes.values {
            minimum = VisualizeVec3(x: min(minimum.x, box.minimum.x), y: min(minimum.y, box.minimum.y), z: min(minimum.z, box.minimum.z))
            maximum = VisualizeVec3(x: max(maximum.x, box.maximum.x), y: max(maximum.y, box.maximum.y), z: max(maximum.z, box.maximum.z))
        }
        let center = VisualizeVec3(x: (minimum.x + maximum.x) / 2, y: (minimum.y + maximum.y) / 2, z: (minimum.z + maximum.z) / 2)
        let halfDiagonal = (
            pow(maximum.x - minimum.x, 2) + pow(maximum.y - minimum.y, 2) + pow(maximum.z - minimum.z, 2)
        ).squareRoot() / 2
        return (center, max(halfDiagonal, 0.3))
    }

    /// How far the camera sits from the centre so a sphere of `radius` fits the narrower view axis.
    public static func cameraDistance(radius: Double, fieldOfViewDegrees: Double) -> Double {
        let halfAngle = max(5, min(120, fieldOfViewDegrees)) * .pi / 360
        return radius * margin / sin(halfAngle)
    }
}
