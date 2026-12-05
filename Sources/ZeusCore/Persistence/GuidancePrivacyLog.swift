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
        public var cueLateMs: Int
        public var droppedFrames: Int

        public init(eventID: String, durationMs: Int, count: Int, category: String, cueLateMs: Int = 0, droppedFrames: Int = 0) {
            self.eventID = eventID
            self.durationMs = durationMs
            self.count = count
            self.category = category
            self.cueLateMs = cueLateMs
            self.droppedFrames = droppedFrames
        }
    }

    public enum Processing: String, Equatable, Sendable { case local, remote }

    /// Truthful capture state. A microphone that is off is not described as listening.
    public struct CaptureState: Equatable, Sendable {
        public var microphoneOn: Bool
        public var screenCaptureOn: Bool
        public var processing: Processing
        public var spoken: String

        public init(microphoneOn: Bool, screenCaptureOn: Bool, processing: Processing, spoken: String) {
            self.microphoneOn = microphoneOn
            self.screenCaptureOn = screenCaptureOn
            self.processing = processing
            self.spoken = spoken
        }
    }

    public struct StepAccess: Equatable, Sendable {
        public var voiceOverLabel: String
        public var keyboardActions: [String]
        public var textScales: Bool
        public var usesTextNotColorAlone: Bool

        public init(voiceOverLabel: String, keyboardActions: [String], textScales: Bool, usesTextNotColorAlone: Bool) {
            self.voiceOverLabel = voiceOverLabel
            self.keyboardActions = keyboardActions
            self.textScales = textScales
            self.usesTextNotColorAlone = usesTextNotColorAlone
        }
    }

    public static func entry(eventID: String, durationMs: Int, count: Int, category: String, body: String,
                             cueLateMs: Int = 0, droppedFrames: Int = 0) -> Entry? {
        guard (1...80).contains(eventID.count), durationMs >= 0, count >= 0, cueLateMs >= 0, droppedFrames >= 0 else { return nil }
        guard (1...40).contains(category.count) else { return nil }
        let lowered = body.lowercased()
        let privateMarkers = ["password", "passcode", "otp", "clipboard", "transcript", "screenshot", "raw audio", "cvv"]
        if privateMarkers.contains(where: { lowered.contains($0) }) { return nil }
        if body.count > 120 { return nil }
        return Entry(eventID: eventID, durationMs: durationMs, count: count, category: category,
                     cueLateMs: cueLateMs, droppedFrames: droppedFrames)
    }

    public static func captureState(microphoneOn: Bool, screenCaptureOn: Bool, processing: Processing) -> CaptureState {
        let mic = microphoneOn ? "The microphone is on." : "The microphone is off."
        let screen = screenCaptureOn ? "Screen capture is on." : "Screen capture is off."
        let whereProcessed = processing == .local ? "Processing stays on this Mac." : "Processing leaves this Mac."
        return CaptureState(microphoneOn: microphoneOn, screenCaptureOn: screenCaptureOn, processing: processing,
                            spoken: "\(mic) \(screen) \(whereProcessed)")
    }

    /// Text path for a step. An empty alternative has no accessible step.
    public static func stepAccess(textAlternative: String) -> StepAccess? {
        let label = textAlternative.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !label.isEmpty else { return nil }
        return StepAccess(voiceOverLabel: label, keyboardActions: ["pause", "skip", "back", "cancel"],
                          textScales: true, usesTextNotColorAlone: true)
    }
}

enum GuidanceFile {
    static func write(_ data: Data, to url: URL) -> Bool {
        let directory = url.deletingLastPathComponent()
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let temp = directory.appendingPathComponent(".guidance-\(UUID().uuidString).tmp")
            guard FileManager.default.createFile(atPath: temp.path, contents: data, attributes: [.posixPermissions: 0o600]) else {
                return false
            }
            if FileManager.default.fileExists(atPath: url.path) {
                try FileManager.default.removeItem(at: url)
            }
            try FileManager.default.moveItem(at: temp, to: url)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
            return true
        } catch {
            return false
        }
    }

    static func read(_ url: URL) -> Data? {
        try? Data(contentsOf: url)
    }
}
