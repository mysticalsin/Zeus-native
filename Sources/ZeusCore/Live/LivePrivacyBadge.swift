import Foundation

// The privacy badge (docs/zeus-plan/ZEUS-LIVE-DESIGN.md section 10). It is a function of transport byte counters and
// nothing else: never of intent, never of a setting, never of the session state. A badge that could be set by what Zeus
// meant to do would be a promise; one that reads what was sent is a fact.

/// Cumulative bytes handed to a network transport, by kind. Plain integers, no content.
public struct LiveTransportReading: Equatable, Sendable {
    public var audioBytes: Int
    public var frameBytes: Int
    public var textBytes: Int
    /// Model request bodies from the desktop executor (`DesktopRunCounters.bytesUploaded`): prompt text and any frames.
    public var modelBytes: Int

    public init(audioBytes: Int = 0, frameBytes: Int = 0, textBytes: Int = 0, modelBytes: Int = 0) {
        self.audioBytes = audioBytes
        self.frameBytes = frameBytes
        self.textBytes = textBytes
        self.modelBytes = modelBytes
    }

    public static let zero = LiveTransportReading()
    public var total: Int { audioBytes + frameBytes + textBytes + modelBytes }

    /// What was sent since `earlier`. A counter that went backwards (a reset) counts as nothing sent.
    public func minus(_ earlier: LiveTransportReading) -> LiveTransportReading {
        LiveTransportReading(
            audioBytes: max(audioBytes - earlier.audioBytes, 0), frameBytes: max(frameBytes - earlier.frameBytes, 0),
            textBytes: max(textBytes - earlier.textBytes, 0), modelBytes: max(modelBytes - earlier.modelBytes, 0))
    }
}

/// Which kinds of data are leaving, for the badge glyphs.
public struct LiveChannels: OptionSet, Equatable, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    public static let mic = LiveChannels(rawValue: 1)
    public static let screen = LiveChannels(rawValue: 2)
    /// Text, including model request bodies.
    public static let text = LiveChannels(rawValue: 4)
}

public struct LiveTransportSnapshot: Equatable, Sendable {
    /// Bytes since the last sample, by kind.
    public var delta: LiveTransportReading
    /// Bytes since this turn began.
    public var turnTotal: Int
    /// Only labels the badge while no byte has left. It never turns the badge to Live.
    public var connecting: Bool
    /// Only picks grey over green when nothing is flowing. Counters win over it.
    public var paused: Bool

    public init(turnStart: LiveTransportReading, previous: LiveTransportReading, current: LiveTransportReading,
                connecting: Bool = false, paused: Bool = false) {
        self.delta = current.minus(previous)
        self.turnTotal = current.minus(turnStart).total
        self.connecting = connecting
        self.paused = paused
    }

    public var isFlowing: Bool { delta.total > 0 }
    public var channels: LiveChannels {
        var out: LiveChannels = []
        if delta.audioBytes > 0 { out.insert(.mic) }
        if delta.frameBytes > 0 { out.insert(.screen) }
        if delta.textBytes > 0 || delta.modelBytes > 0 { out.insert(.text) }
        return out
    }
}

public enum LivePrivacyState: Equatable, Sendable {
    /// Green outline, house glyph: zero network bytes this turn.
    case onThisMac
    /// Filled accent: bytes are flowing now.
    case live(LiveChannels)
    /// Grey: nothing is leaving now. Bytes may have left earlier in the turn.
    case paused
}

public enum LivePrivacyBadge {
    public static func state(_ snapshot: LiveTransportSnapshot) -> LivePrivacyState {
        if snapshot.isFlowing { return .live(snapshot.channels) }
        if snapshot.turnTotal > 0 { return .paused }
        return snapshot.paused ? .paused : .onThisMac
    }

    public static func label(_ state: LivePrivacyState, connecting: Bool) -> String {
        if connecting, state == .onThisMac { return "Connecting" }
        switch state {
        case .onThisMac: return "On this Mac"
        case .live: return "Live"
        case .paused: return "Paused"
        }
    }

    /// SF Symbol names for the channels that are leaving, in a fixed order.
    public static func glyphs(for channels: LiveChannels) -> [String] {
        var out: [String] = []
        if channels.contains(.mic) { out.append("mic.fill") }
        if channels.contains(.screen) { out.append("display") }
        if channels.contains(.text) { out.append("text.cursor") }
        return out
    }
}
