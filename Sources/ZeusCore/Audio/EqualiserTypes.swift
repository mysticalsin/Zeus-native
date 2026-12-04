import Foundation

// Shared values for the per-app equaliser. Pure and `Sendable`, so the filter maths, the settings model and the engine
// rules compile apart and meet only here. Nothing in this file touches audio, the store or the main thread.

/// The three second-order filter shapes the equaliser uses: peaking between, a shelf at each end.
public enum BiquadKind: String, Sendable, Codable, CaseIterable {
    case peaking
    case lowShelf
    case highShelf
}

/// What the render callback needs for one app: ten band gains in decibels, a volume from 0 to 1, and a bypass.
/// The preamp is not a field; it is worked out from the smoothed gains each buffer.
public struct EqualiserParameters: Sendable, Equatable {
    /// Ten octave bands, 31.5 Hz to 16 kHz.
    public static let bandCount = 10
    /// Maximum post-unity volume boost (200%).
    public static let boostCeiling: Double = 2

    public var gainsDB: [Double]
    /// 0 is silent, 1 is unchanged.
    public var volume: Double
    public var bypass: Bool
    /// Post-unity multiplier from 1 to 2, soft-limited in the render kernel.
    public var boost: Double

    public static let flat = EqualiserParameters()

    public init(
        gainsDB: [Double] = [Double](repeating: 0, count: EqualiserParameters.bandCount),
        volume: Double = 1,
        bypass: Bool = false,
        boost: Double = 1
    ) {
        self.gainsDB = gainsDB
        self.volume = volume
        self.bypass = bypass
        self.boost = boost
    }
}

/// What the owner chose for one app, keyed by bundle id. The model clamps and judges it; this is only the shape.
public struct AppSoundSettings: Sendable, Codable, Equatable, Hashable {
    public var bundleID: String
    public var displayName: String
    public var gainsDB: [Double]
    /// 0 is silent, 1 is unchanged.
    public var volume: Double
    /// The "Shape this app" switch. Off means the app is never tapped.
    public var shapes: Bool
    public var lastUsed: Date
    /// Post-unity volume boost from 1 (100%) to 2 (200%), soft-limited in the kernel.
    public var boost: Double

    public init(
        bundleID: String,
        displayName: String,
        gainsDB: [Double] = [Double](repeating: 0, count: EqualiserParameters.bandCount),
        volume: Double = 1,
        shapes: Bool = false,
        lastUsed: Date = Date(timeIntervalSince1970: 0),
        boost: Double = 1
    ) {
        self.bundleID = bundleID
        self.displayName = displayName
        self.gainsDB = gainsDB
        self.volume = volume
        self.shapes = shapes
        self.lastUsed = lastUsed
        self.boost = boost
    }

    private enum CodingKeys: String, CodingKey {
        case bundleID, displayName, gainsDB, volume, shapes, lastUsed, boost
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        bundleID = try container.decode(String.self, forKey: .bundleID)
        displayName = try container.decode(String.self, forKey: .displayName)
        gainsDB = try container.decode([Double].self, forKey: .gainsDB)
        volume = try container.decode(Double.self, forKey: .volume)
        shapes = try container.decode(Bool.self, forKey: .shapes)
        lastUsed = try container.decode(Date.self, forKey: .lastUsed)
        boost = try container.decodeIfPresent(Double.self, forKey: .boost) ?? 1
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(bundleID, forKey: .bundleID)
        try container.encode(displayName, forKey: .displayName)
        try container.encode(gainsDB, forKey: .gainsDB)
        try container.encode(volume, forKey: .volume)
        try container.encode(shapes, forKey: .shapes)
        try container.encode(lastUsed, forKey: .lastUsed)
        if boost != 1 {
            try container.encode(boost, forKey: .boost)
        }
    }
}

/// Why a playing app is never shaped.
public enum EqualiserExclusion: String, Sendable, Codable, CaseIterable {
    /// Zeus itself.
    case zeus
    /// A call app: it records the microphone, and muting it would break the call.
    case callApp
    /// A shared web engine helper, which carries audio for every web view, not one app.
    case sharedEngine
    /// A process with no bundle id, so no setting can belong to it.
    case noBundleID
    /// The app plays to an output other than the current default.
    case otherDevice
}

/// Why every tap is destroyed for now. The engine resumes by itself when the reason ends.
public enum EqualiserPause: Sendable, Equatable {
    case callRecording
    case zeusCaptures
    case otherShaper
    case asleep
    case unsupportedOutput(reason: String)
}

/// Why shaping stopped until the owner presses "Try again". `app` is the display name, as the state line names it.
public enum EqualiserStop: Sendable, Equatable {
    case silentWhilePlaying(app: String)
    case repeatedFailures(app: String)
    /// A Core Audio status (`OSStatus`) from the first build.
    case startFailed(status: Int32)
}

/// One line of the per-app list.
public struct EqualiserRow: Sendable, Equatable, Identifiable {
    public var id: String { settings.bundleID }
    /// The saved settings, or flat defaults for an app that is playing and not saved yet.
    public let settings: AppSoundSettings
    public let isPlaying: Bool
    public let exclusion: EqualiserExclusion?
    /// The reason shown beside a greyed row, nil when the app is not excluded.
    public let exclusionLabel: String?

    public var bundleID: String { settings.bundleID }
    public var displayName: String { settings.displayName }

    public init(
        settings: AppSoundSettings,
        isPlaying: Bool,
        exclusion: EqualiserExclusion? = nil,
        exclusionLabel: String? = nil
    ) {
        self.settings = settings
        self.isPlaying = isPlaying
        self.exclusion = exclusion
        self.exclusionLabel = exclusionLabel
    }
}

/// What the card shows: one line of words, a symbol that repeats it, and the rows.
public struct EqualiserStatus: Sendable, Equatable {
    public let line: String
    /// An SF Symbol name. The line carries the meaning; the symbol only repeats it.
    public let symbol: String
    public let rows: [EqualiserRow]
    /// Why shaping stopped, when it did. The card shows "Try again" for any stop and a System Settings link for a
    /// silent one.
    public let stop: EqualiserStop?

    public init(line: String, symbol: String, rows: [EqualiserRow], stop: EqualiserStop? = nil) {
        self.line = line
        self.symbol = symbol
        self.rows = rows
        self.stop = stop
    }

    /// Fixed content for snapshots, so a render never starts the controller or reads a real app list.
    public static let snapshotSample = EqualiserStatus(
        line: "Shaping 2 apps.",
        symbol: "waveform",
        rows: [
            EqualiserRow(
                settings: AppSoundSettings(
                    bundleID: "com.apple.Music", displayName: "Music",
                    gainsDB: [4, 3, 2, 0, 0, 0, 0, 0, 0, 0], volume: 1, shapes: true,
                    lastUsed: Date(timeIntervalSince1970: 1_700_000_000)),
                isPlaying: true),
            EqualiserRow(
                settings: AppSoundSettings(
                    bundleID: "com.apple.podcasts", displayName: "Podcasts",
                    gainsDB: [-3, -2, 0, 1, 2, 3, 3, 2, 0, 0], volume: 0.8, shapes: true,
                    lastUsed: Date(timeIntervalSince1970: 1_699_999_000)),
                isPlaying: true),
        ])
}

/// What the Settings card and the app delegate use to drive the equaliser. Main-actor isolated so a main-actor
/// controller and a main-actor test fake can both conform.
@MainActor
public protocol EqualiserControlling: AnyObject {
    var status: EqualiserStatus { get }
    /// The owner's switch. Turning it on is the only way to the System Audio Recording prompt.
    func setSwitch(_ on: Bool)
    /// Apply and save one app's settings.
    func update(_ settings: AppSoundSettings)
    /// Remove an app's saved settings.
    func forget(bundleID: String)
    /// Start again after a stop.
    func tryAgain()
}

/// Where the ten octave bands sit and how wide each is: a low shelf at the bottom, a high shelf at the top, peaking
/// between. The shelves use Q 0.71 and the peaks Q 1.41.
public enum EqualiserBandLayout {
    /// ISO 266 octave centres, in hertz.
    public static let tenBandFrequencies: [Double] = [31.5, 63, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]
    public static let shelfQ = 0.71
    public static let peakQ = 1.41

    public static func frequency(at index: Int, count: Int) -> Double {
        if count == tenBandFrequencies.count, tenBandFrequencies.indices.contains(index) {
            return tenBandFrequencies[index]
        }
        guard count > 1 else { return 1000 }
        let low = tenBandFrequencies[0]
        let high = tenBandFrequencies[tenBandFrequencies.count - 1]
        return low * pow(high / low, Double(index) / Double(count - 1))
    }

    public static func kind(at index: Int, count: Int) -> BiquadKind {
        if count > 1, index == 0 { return .lowShelf }
        if count > 1, index == count - 1 { return .highShelf }
        return .peaking
    }

    public static func q(for kind: BiquadKind) -> Double {
        kind == .peaking ? peakQ : shelfQ
    }
}
