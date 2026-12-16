import Foundation

/// STUB (fail-first): the interface only.
public enum VisualizeLessonTiming {
    public static let wordsPerSecond: Double = 2.6
    public static let minimumMutedSeconds: TimeInterval = 2.5

    public static func wordCount(in text: String) -> Int { 0 }

    public static func mutedSpeechDuration(forText text: String) -> TimeInterval { 0 }

    public static func labelRevealOffsets(
        narration: String,
        labels: [VisualizeCalloutSpec],
        speechDuration: TimeInterval?
    ) -> [TimeInterval] {
        []
    }
}
