import Foundation

/// STUB (fail-first): the interface only; measurements are zeroed.
public enum VisualizeSceneMetrics {
    public static let triangleBudget = 600_000

    public struct Report: Equatable, Sendable {
        public var partCount: Int
        public var estimatedTriangles: Int
        public var floatingParts: [String]
        public var escapingParts: [String]
        public var glassEnclosures: [String]
        public var motionParts: [String]
        public var framingFit: Double
        public var skippedLines: Int
        public var partsPerBeat: [Int]

        public var isWithinTriangleBudget: Bool { estimatedTriangles <= VisualizeSceneMetrics.triangleBudget }
    }

    public static func measure(_ scene: VisualizeScene, skippedLines: Int = 0) -> Report {
        Report(
            partCount: 0, estimatedTriangles: 0, floatingParts: [], escapingParts: [], glassEnclosures: [],
            motionParts: [], framingFit: 0, skippedLines: skippedLines, partsPerBeat: []
        )
    }
}
