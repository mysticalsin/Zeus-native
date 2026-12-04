import Foundation

/// Pure policies for Wave 4 local on-device Media Tools:
/// video compress & trim, batch image convert/resize/watermark, GIF maker, and local image/PDF OCR.
/// Zero cloud uploads or external binaries.
public enum MediaToolsPolicy {
    public enum VideoCompressPreset: String, CaseIterable, Equatable, Codable, Sendable, Identifiable {
        case high = "High (1080p)"
        case medium = "Balanced (720p)"
        case compact = "Compact (540p)"

        public var id: String { rawValue }

        public var avExportPresetName: String {
            switch self {
            case .high: "AVAssetExportPreset1920x1080"
            case .medium: "AVAssetExportPreset1280x720"
            case .compact: "AVAssetExportPreset960x540"
            }
        }
    }

    public enum ImageOutputFormat: String, CaseIterable, Equatable, Codable, Sendable, Identifiable {
        case png = "PNG"
        case jpeg = "JPEG"
        case heic = "HEIC"
        case tiff = "TIFF"

        public var id: String { rawValue }

        public var fileExtension: String {
            switch self {
            case .png: "png"
            case .jpeg: "jpg"
            case .heic: "heic"
            case .tiff: "tiff"
            }
        }

        public var utTypeIdentifier: String {
            switch self {
            case .png: "public.png"
            case .jpeg: "public.jpeg"
            case .heic: "public.heic"
            case .tiff: "public.tiff"
            }
        }

        public var supportsLossyQuality: Bool {
            self == .jpeg || self == .heic
        }
    }

    public struct TrimSpec: Equatable, Sendable {
        public var start: Double
        public var end: Double
        public var duration: Double { end - start }

        public init(start: Double, end: Double) {
            self.start = start
            self.end = end
        }
    }

    /// Validates and clamps a trim window within `0...totalDuration`. Minimum output is 0.1 s.
    public static func validateTrim(start: Double, end: Double?, totalDuration: Double) -> TrimSpec? {
        guard totalDuration.isFinite, totalDuration >= 0.1 else { return nil }
        let s = min(max(start.isFinite ? start : 0, 0), totalDuration)
        let rawEnd = end.flatMap { $0.isFinite ? $0 : nil } ?? totalDuration
        let e = min(max(rawEnd, s), totalDuration)
        guard e - s >= 0.1 else { return nil }
        return TrimSpec(start: s, end: e)
    }

    /// Computes aspect-preserving target dimensions capped at `maxLongSide` (never upscales).
    public static func scaledDimensions(width: Int, height: Int, maxLongSide: Int?) -> (width: Int, height: Int)? {
        guard width > 0, height > 0 else { return nil }
        guard let maxSide = maxLongSide, maxSide > 0 else { return (width, height) }
        let currentMax = max(width, height)
        guard currentMax > maxSide else { return (width, height) }
        let ratio = Double(maxSide) / Double(currentMax)
        let w = max(1, Int((Double(width) * ratio).rounded()))
        let h = max(1, Int((Double(height) * ratio).rounded()))
        return (w, h)
    }

    /// Deterministic GIF frame schedule from a video trim range.
    public struct GIFPlan: Equatable, Sendable {
        public var times: [Double]
        public var frameDelay: Double
        public var maxLongSide: Int
        public var truncated: Bool

        public init(times: [Double], frameDelay: Double, maxLongSide: Int, truncated: Bool) {
            self.times = times
            self.frameDelay = frameDelay
            self.maxLongSide = maxLongSide
            self.truncated = truncated
        }
    }

    public static let gifMaxDurationSeconds: Double = 30.0
    public static let gifMaxFrames: Int = 480

    public static func gifPlan(
        start: Double,
        end: Double?,
        totalDuration: Double,
        fps: Double = 12,
        maxLongSide: Int = 720
    ) -> GIFPlan? {
        guard let trim = validateTrim(start: start, end: end, totalDuration: totalDuration) else { return nil }
        let clampedFPS = min(max(fps.isFinite ? fps : 12, 4), 24)
        let clampedSide = min(max(maxLongSide, 160), 1280)
        let span = min(trim.duration, gifMaxDurationSeconds)
        let count = max(1, min(Int((span * clampedFPS).rounded(.down)), gifMaxFrames))
        let step = 1.0 / clampedFPS
        let times = (0..<count).map { trim.start + Double($0) * step }
        return GIFPlan(
            times: times,
            frameDelay: step,
            maxLongSide: clampedSide,
            truncated: trim.duration > gifMaxDurationSeconds + 1e-9
        )
    }

    public static let supportedOCRExtensions: Set<String> = [
        "png", "jpg", "jpeg", "heic", "tiff", "tif", "bmp", "webp", "gif", "pdf",
    ]

    public static func isSupportedOCRFile(extension ext: String) -> Bool {
        supportedOCRExtensions.contains(ext.lowercased())
    }

    /// Produces a collision-safe output filename alongside an input file without overwriting.
    public static func outputFilename(stem: String, suffix: String, fileExtension: String) -> String {
        let cleanedStem = stem
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .map { ch -> Character in
                (ch.isASCII && (ch.isLetter || ch.isNumber || ch == "-" || ch == "_" || ch == ".")) ? ch : "-"
            }
        let safeStem = String(cleanedStem).trimmingCharacters(in: CharacterSet(charactersIn: ".-"))
        let base = safeStem.isEmpty ? "media" : safeStem
        let ext = fileExtension.lowercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
        return "\(base)-\(suffix).\(ext.isEmpty ? "out" : ext)"
    }
}
