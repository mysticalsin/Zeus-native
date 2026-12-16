import Foundation

public struct VisualizeLessonSample: Equatable, Sendable {
    public let slug: String
    public let title: String
    public let topic: String
    public let ndjson: String
}

/// STUB (fail-first): no samples yet.
public enum VisualizeLessonSamples {
    public static let all: [VisualizeLessonSample] = []

    public static func sample(forSlug slug: String) -> VisualizeLessonSample? { nil }
}

/// STUB (fail-first): no chunks yet.
public struct VisualizeFixtureStream: Equatable, Sendable {
    public struct Chunk: Equatable, Sendable {
        public let text: String
        public let delaySeconds: TimeInterval
    }

    public let chunks: [Chunk]

    public init(ndjson: String, charactersPerChunk: Int = 48, secondsPerChunk: TimeInterval = 0.02) {
        chunks = []
    }

    public init(sample: VisualizeLessonSample, charactersPerChunk: Int = 48, secondsPerChunk: TimeInterval = 0.02) {
        chunks = []
    }

    public func replay(into parser: inout VisualizeStreamParser) -> [VisualizeStreamEvent] { [] }
}
