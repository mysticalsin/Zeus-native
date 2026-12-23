import Foundation

/// Saved editor state (Zeus project format, not .recordly).
public struct RecordlyProject: Equatable, Codable, Sendable {
    public static let fileExtension = "zeuscast"
    public static let formatVersion = 1

    public var version: Int
    public var createdAt: Date
    public var source: RecordlyCaptureSource
    public var audio: RecordlyAudioOptions
    public var rawMediaPath: String
    public var trimStart: Double
    public var trimEnd: Double?
    public var cursorSamples: [RecordlyCursorSample]
    public var zoomRegions: [RecordlyZoomRegion]
    public var export: RecordlyExportSettings
    public var frameStyle: RecordlyFrameStyle
    public var loopCursor: Bool
    /// Optional sibling microphone audio path (`.aac`; `.m4a` in older projects), recorded separately from system audio.
    public var micMediaPath: String?
    public var audioMix: RecordlyAudioMixSettings
    public var cutRanges: [RecordlyCutRange]
    public var blurRegions: [RecordlyBlurRegion]
    /// How long the microphone file runs before the first video frame. Absent in older projects.
    public var micLeadSeconds: Double?

    public init(
        version: Int = formatVersion,
        createdAt: Date = Date(),
        source: RecordlyCaptureSource,
        audio: RecordlyAudioOptions = RecordlyAudioOptions(),
        rawMediaPath: String,
        trimStart: Double = 0,
        trimEnd: Double? = nil,
        cursorSamples: [RecordlyCursorSample] = [],
        zoomRegions: [RecordlyZoomRegion] = [],
        export: RecordlyExportSettings = RecordlyExportSettings(),
        frameStyle: RecordlyFrameStyle = .default,
        loopCursor: Bool = false,
        micMediaPath: String? = nil,
        audioMix: RecordlyAudioMixSettings = .default,
        cutRanges: [RecordlyCutRange] = [],
        blurRegions: [RecordlyBlurRegion] = []
    ) {
        self.version = version
        self.createdAt = createdAt
        self.source = source
        self.audio = audio
        self.rawMediaPath = rawMediaPath
        self.trimStart = trimStart
        self.trimEnd = trimEnd
        self.cursorSamples = cursorSamples
        self.zoomRegions = zoomRegions
        self.export = export
        self.frameStyle = frameStyle
        self.loopCursor = loopCursor
        self.micMediaPath = micMediaPath
        self.audioMix = audioMix
        self.cutRanges = cutRanges
        self.blurRegions = blurRegions
    }

    private enum CodingKeys: String, CodingKey {
        case version, createdAt, source, audio, rawMediaPath, trimStart, trimEnd
        case cursorSamples, zoomRegions, export, frameStyle, loopCursor
        case micMediaPath, audioMix, cutRanges, blurRegions, micLeadSeconds
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decode(Int.self, forKey: .version)
        createdAt = try c.decode(Date.self, forKey: .createdAt)
        source = try c.decode(RecordlyCaptureSource.self, forKey: .source)
        audio = try c.decode(RecordlyAudioOptions.self, forKey: .audio)
        rawMediaPath = try c.decode(String.self, forKey: .rawMediaPath)
        trimStart = try c.decode(Double.self, forKey: .trimStart)
        trimEnd = try c.decodeIfPresent(Double.self, forKey: .trimEnd)
        cursorSamples = try c.decode([RecordlyCursorSample].self, forKey: .cursorSamples)
        zoomRegions = try c.decode([RecordlyZoomRegion].self, forKey: .zoomRegions)
        export = try c.decode(RecordlyExportSettings.self, forKey: .export)
        frameStyle = try c.decode(RecordlyFrameStyle.self, forKey: .frameStyle)
        loopCursor = try c.decode(Bool.self, forKey: .loopCursor)
        micMediaPath = try c.decodeIfPresent(String.self, forKey: .micMediaPath)
        audioMix = try c.decodeIfPresent(RecordlyAudioMixSettings.self, forKey: .audioMix) ?? .default
        cutRanges = try c.decodeIfPresent([RecordlyCutRange].self, forKey: .cutRanges) ?? []
        blurRegions = try c.decodeIfPresent([RecordlyBlurRegion].self, forKey: .blurRegions) ?? []
        micLeadSeconds = try c.decodeIfPresent(Double.self, forKey: .micLeadSeconds)
    }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(self)
    }

    public static func decode(_ data: Data) throws -> RecordlyProject {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(RecordlyProject.self, from: data)
    }

    public mutating func applyAutoZoomFromClicks() {
        zoomRegions = RecordlyZoomPlanner.regions(from: RecordlyCursorLog.clicks(in: cursorSamples))
    }
}
