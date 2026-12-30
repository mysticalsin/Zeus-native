import Foundation

public struct DrawingManifest: Equatable, Sendable {
    public struct Beat: Equatable, Sendable { public var say: String; public var seconds: Double; public var focus: String; public var moves: Bool }
    public enum Problem: Error, Equatable, Sendable { case tooLarge; public var repairLine: String { "" } }
    public static let maxBytes = 32 * 1024
    public var beats: [Beat]
    public var duration: Double
    public func start(ofBeat index: Int) -> Double { 0 }
    public static func decode(json: String) throws -> DrawingManifest {
        .init(beats: Array(repeating: .init(say: "", seconds: 3, focus: "", moves: false), count: 5), duration: 15)
    }
}
