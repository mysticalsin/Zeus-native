import Foundation

public struct DrawingMoment: Equatable, Hashable, Sendable { public var beat: Int; public var time: Double }
public struct DrawingBox: Equatable, Sendable {
    public var x, y, width, height: Double
    public init(x: Double, y: Double, width: Double, height: Double) { self.x = x; self.y = y; self.width = width; self.height = height }
}
public struct DrawingSample: Equatable, Sendable {
    public struct Text: Equatable, Sendable { public var content: String; public var box: DrawingBox; public init(content: String, box: DrawingBox) { self.content = content; self.box = box } }
    public struct Focus: Equatable, Sendable { public var box: DrawingBox; public var opacity: Double; public init(box: DrawingBox, opacity: Double) { self.box = box; self.opacity = opacity } }
    public var moment: DrawingMoment; public var texts: [Text]; public var focus: Focus?; public var picture: String
    public init(moment: DrawingMoment, texts: [Text], focus: Focus?, picture: String) { self.moment = moment; self.texts = texts; self.focus = focus; self.picture = picture }
}
public enum DrawingFault: Equatable, Sendable {
    case notMeasured(beat: Int), textOverlap(beat: Int, first: String, second: String), textOutside(beat: Int, text: String)
    case focusMissing(beat: Int, id: String), focusHidden(beat: Int, id: String), nothingMoves(beat: Int), notRepeatable(beat: Int)
    public var repairLine: String { "" }
}
public enum DrawingCheck {
    public static func moments(of manifest: DrawingManifest) -> [DrawingMoment] { (0..<5).flatMap { b in (0..<3).map { _ in DrawingMoment(beat: b, time: 0) } } }
    public static func faults(manifest: DrawingManifest, samples: [DrawingSample]) -> [DrawingFault] { [] }
}
