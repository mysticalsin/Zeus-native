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

    public struct RGB: Equatable, Sendable {
        public var r: Double
        public var g: Double
        public var b: Double

        public init(r: Double, g: Double, b: Double) {
            self.r = r
            self.g = g
            self.b = b
        }
    }

    public struct StepAccess: Equatable, Sendable {
        public var voiceOverLabel: String
        public var keyboardActions: [String]
        public var focusOrder: [String]
        public var textScales: Bool
        public var usesTextNotColorAlone: Bool
        public var textContrast: Double

        public init(voiceOverLabel: String, keyboardActions: [String], focusOrder: [String], textScales: Bool,
                    usesTextNotColorAlone: Bool, textContrast: Double) {
            self.voiceOverLabel = voiceOverLabel
            self.keyboardActions = keyboardActions
            self.focusOrder = focusOrder
            self.textScales = textScales
            self.usesTextNotColorAlone = usesTextNotColorAlone
            self.textContrast = textContrast
        }
    }

    /// Instruction text. Black on white. The red mark is not this path.
    public static let instructionInk = RGB(r: 0, g: 0, b: 0)
    public static let instructionPaper = RGB(r: 1, g: 1, b: 1)
    public static let markRed = RGB(r: 227.0 / 255.0, g: 66.0 / 255.0, b: 66.0 / 255.0)
    public static let bodyContrastMinimum = 4.5

    public static func contrastRatio(_ foreground: RGB, _ background: RGB) -> Double {
        func channel(_ value: Double) -> Double {
            let clamped = min(max(value, 0), 1)
            return clamped <= 0.03928 ? clamped / 12.92 : pow((clamped + 0.055) / 1.055, 2.4)
        }
        func luminance(_ color: RGB) -> Double {
            0.2126 * channel(color.r) + 0.7152 * channel(color.g) + 0.0722 * channel(color.b)
        }
        let lighter = max(luminance(foreground), luminance(background))
        let darker = min(luminance(foreground), luminance(background))
        return (lighter + 0.05) / (darker + 0.05)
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
        let contrast = contrastRatio(instructionInk, instructionPaper)
        guard contrast >= bodyContrastMinimum else { return nil }
        return StepAccess(voiceOverLabel: label,
                          keyboardActions: ["pause", "skip", "back", "cancel"],
                          focusOrder: ["instruction", "confirm", "pause", "skip", "back", "cancel"],
                          textScales: true, usesTextNotColorAlone: true, textContrast: contrast)
    }
}

enum GuidanceFile {
    /// Replaces the file in one rename, so a failed save leaves the previous bytes in place.
    static func write(_ data: Data, to url: URL) -> Bool {
        let directory = url.deletingLastPathComponent()
        let temp = directory.appendingPathComponent(".guidance-\(UUID().uuidString).tmp")
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            guard FileManager.default.createFile(atPath: temp.path, contents: data, attributes: [.posixPermissions: 0o600]) else {
                return false
            }
            if rename(temp.path, url.path) != 0 {
                try? FileManager.default.removeItem(at: temp)
                return false
            }
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
            return true
        } catch {
            try? FileManager.default.removeItem(at: temp)
            return false
        }
    }

    static func read(_ url: URL) -> Data? {
        try? Data(contentsOf: url)
    }
}
