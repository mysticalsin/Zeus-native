import Foundation

// The six Zeus Live earcons (docs/zeus-plan/ZEUS-LIVE-DESIGN.md section 8). They reuse the bundled sounds in
// `SoundCatalog`; this file only decides which sound, how loud, and whether to stay silent.

public struct LiveEarconContext: Equatable, Sendable {
    /// The one switch.
    public var enabled = true
    public var volumePercent = LiveEarconPolicy.defaultVolumePercent
    /// The built-in speakers are the output and the mic is open: a cue would feed back into the transcript.
    public var builtInSpeakersWithHotMic = false
    /// The echo gate is filtering the mic, so a cue is safe on the built-in speakers.
    public var echoGateActive = false
    public var quietHours = false

    public init() {}
}

public struct LiveEarconDecision: Equatable, Sendable {
    public var slot: SoundSlot
    /// 0 to 1.
    public var volume: Double
    /// The player stops the sound at this length: the bundled files are longer than a cue should be.
    public var maxSeconds: Double
}

public enum LiveEarconPolicy {
    public static let defaultVolumePercent = 35
    public static let maxSeconds = 0.25

    public static func slot(for earcon: LiveEarcon) -> SoundSlot {
        switch earcon {
        case .start: .listenStart
        case .resumed: .todo
        case .needsYou: .request
        case .done: .voiceDone
        case .error: .failure
        case .stop: .listenStop
        }
    }

    public static func decision(_ earcon: LiveEarcon, context: LiveEarconContext) -> LiveEarconDecision? {
        resolve(slot(for: earcon), context: context)
    }

    /// The optional tick on each commit. Only Watch has one; acting is silent otherwise.
    public static func commitTick(speed: LiveCursorSpeed, context: LiveEarconContext) -> LiveEarconDecision? {
        speed == .watch ? resolve(.todo, context: context) : nil
    }

    private static func resolve(_ slot: SoundSlot, context: LiveEarconContext) -> LiveEarconDecision? {
        guard context.enabled, !context.quietHours else { return nil }
        if context.builtInSpeakersWithHotMic, !context.echoGateActive { return nil }
        let percent = min(max(context.volumePercent, 0), 100)
        guard percent > 0 else { return nil }
        return LiveEarconDecision(slot: slot, volume: Double(percent) / 100, maxSeconds: maxSeconds)
    }
}
