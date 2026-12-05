import Foundation

/// Privacy-preserving counts for this slice. A log line keeps an event id, a duration,
/// a count, and a category. A body that carries a screenshot, audio, a transcript,
/// clipboard text, or a credential is dropped instead of stored.
public enum GuidancePrivacyLog {
    public struct Entry: Equatable, Sendable {
        public var eventID: String
        public var durationMs: Int
        public var count: Int
        public var category: String

        public init(eventID: String, durationMs: Int, count: Int, category: String) {
            self.eventID = eventID
            self.durationMs = durationMs
            self.count = count
            self.category = category
        }
    }

    public static func entry(eventID: String, durationMs: Int, count: Int, category: String, body: String) -> Entry? {
        guard (1...80).contains(eventID.count), durationMs >= 0, count >= 0 else { return nil }
        guard (1...40).contains(category.count) else { return nil }
        let lowered = body.lowercased()
        let privateMarkers = ["password", "passcode", "otp", "clipboard", "transcript", "screenshot", "raw audio", "cvv"]
        if privateMarkers.contains(where: { lowered.contains($0) }) { return nil }
        if body.count > 120 { return nil }
        return Entry(eventID: eventID, durationMs: durationMs, count: count, category: category)
    }
}
