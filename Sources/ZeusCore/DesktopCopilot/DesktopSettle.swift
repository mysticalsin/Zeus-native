import Foundation

/// How long to wait after an input before the screen counts as settled. Waiting is driven by frame changes
/// from the stream, never by a fixed sleep: an action that changes nothing is called "no change" at `minMs`,
/// and an action that changes the screen is settled once `quietMs` pass without another change.
public struct DesktopSettleProfile: Equatable, Sendable {
    /// The shortest wait. A screen that has not changed by now is reported unchanged.
    public let minMs: Double
    /// How long the screen must stay still after its last change.
    public let quietMs: Double
    /// Hard stop, even if the screen is still changing (video, animation, a spinner).
    public let timeoutMs: Double

    public init(minMs: Double, quietMs: Double, timeoutMs: Double) {
        self.minMs = minMs
        self.quietMs = quietMs
        self.timeoutMs = timeoutMs
    }

    /// Clicks, scrolls, moves and opening an app. Starting values from the Desktop speed plan; tune on the bench.
    public static let pointer = DesktopSettleProfile(minMs: 150, quietMs: 320, timeoutMs: 2_800)
    /// Typing and key chords. Starting values from the Desktop speed plan; tune on the bench.
    public static let keyboard = DesktopSettleProfile(minMs: 100, quietMs: 160, timeoutMs: 600)

    public static func profile(for action: DesktopActionKind) -> DesktopSettleProfile {
        switch action {
        case .type, .press: .keyboard
        default: .pointer
        }
    }

    /// The same profile with a longer minimum (the "slower mouse movement" setting asks for a calmer pace).
    public func withMinimum(atLeast floorMs: Double) -> DesktopSettleProfile {
        let floor = floorMs.isFinite ? floorMs : 0
        let newMin = max(minMs, floor)
        return DesktopSettleProfile(minMs: newMin, quietMs: quietMs, timeoutMs: max(timeoutMs, newMin))
    }
}

/// Settle-by-quiet as pure logic on an injected clock: first change, then quiet, with a hard timeout.
/// The caller feeds it the time of every frame change and asks what to do at a given time. No sleeping here.
public struct DesktopSettle: Equatable, Sendable {
    public enum Outcome: Equatable, Sendable {
        /// The screen changed and then stayed quiet for `quietMs`.
        case changedThenQuiet
        /// Nothing changed by `minMs`.
        case noChange
        /// The screen was still changing at `timeoutMs`.
        case timedOut

        /// Whether the action visibly did something before settling.
        public var sawChange: Bool { self != .noChange }
    }

    public enum Decision: Equatable, Sendable {
        case settled(Outcome)
        /// Not settled yet: wake at this time (or earlier, when a frame change arrives).
        case waitUntil(Double)
    }

    public let profile: DesktopSettleProfile
    public let startMs: Double
    public private(set) var firstChangeMs: Double?
    public private(set) var lastChangeMs: Double?

    public init(profile: DesktopSettleProfile, startMs: Double) {
        self.profile = profile
        self.startMs = startMs
    }

    /// Records one frame change. A change stamped before the action started is ignored.
    public mutating func recordChange(atMs changeMs: Double) {
        guard changeMs.isFinite, changeMs >= startMs else { return }
        if firstChangeMs == nil { firstChangeMs = changeMs }
        lastChangeMs = max(lastChangeMs ?? changeMs, changeMs)
    }

    public func decision(nowMs: Double) -> Decision {
        guard nowMs.isFinite else { return .settled(.timedOut) }
        let timeoutAt = startMs + profile.timeoutMs
        let minimumAt = startMs + profile.minMs
        guard let lastChangeMs else {
            if nowMs >= minimumAt { return .settled(.noChange) }
            if nowMs >= timeoutAt { return .settled(.timedOut) }
            return .waitUntil(min(minimumAt, timeoutAt))
        }
        let quietAt = max(lastChangeMs + profile.quietMs, minimumAt)
        if nowMs >= quietAt { return .settled(.changedThenQuiet) }
        if nowMs >= timeoutAt { return .settled(.timedOut) }
        return .waitUntil(min(quietAt, timeoutAt))
    }
}
