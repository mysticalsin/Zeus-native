import Foundation

/// The yellow mic bars beside Zeus.
///
/// They light only while a listen is open and the level is real sound.
/// Silence, a finished turn, and a repeated sample stay dark, so the bars
/// cannot flash on a fake wave or stick yellow after the mic has stopped.
public struct MicIndicator: Equatable, Sendable {
    public enum Phase: Equatable, Sendable {
        case off
        case live(level: Double)
    }

    /// Levels at or below this are silence. The bars stay off.
    public static let silence = 0.02
    /// A smaller move is the same light. It does not count as a new flash.
    public static let republishEpsilon = 0.04

    public private(set) var phase: Phase

    public init() { phase = .off }

    public var level: Double? {
        if case .live(let level) = phase { return level }
        return nil
    }

    /// The notch meter. Off is 0, so a closed listen cannot keep a stale peak.
    public var meter: Double { level ?? 0 }

    public var showsYellowBars: Bool {
        if case .live = phase { return true }
        return false
    }

    /// One sample from the capture path. `changed` is false when the drawn phase stayed put.
    @discardableResult
    public mutating func sample(listening: Bool, level raw: Double?) -> (phase: Phase, changed: Bool) {
        let proposed = Self.phase(listening: listening, level: raw)
        if case .live(let current) = phase, case .live(let next) = proposed,
           abs(current - next) < Self.republishEpsilon {
            return (phase, false)
        }
        let changed = proposed != phase
        phase = proposed
        return (phase, changed)
    }

    /// The drawn phase for one sample. A closed listen is off even if a late level is still arriving.
    public static func phase(listening: Bool, level raw: Double?) -> Phase {
        guard listening, let raw, raw.isFinite else { return .off }
        let clamped = min(1, max(0, raw))
        guard clamped > silence else { return .off }
        return .live(level: clamped)
    }

    public static func showsYellowBars(listening: Bool, level raw: Double?) -> Bool {
        if case .live = phase(listening: listening, level: raw) { return true }
        return false
    }

    public static func liveLevel(listening: Bool, level raw: Double?) -> Double? {
        if case .live(let level) = phase(listening: listening, level: raw) { return level }
        return nil
    }
}
