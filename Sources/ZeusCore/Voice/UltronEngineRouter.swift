import Foundation

/// Every engine that can speak, in the order `auto` prefers them.
public enum UltronEngine: String, CaseIterable, Sendable {
    case elevenLabs, gemini, googleCloud, openAI, kokoro, chatterbox, system

    public var label: String {
        switch self {
        case .elevenLabs: "ElevenLabs"
        case .gemini: "Gemini voice"
        case .googleCloud: "Google Cloud TTS"
        case .openAI: "OpenAI voice"
        case .kokoro: "Kokoro"
        case .chatterbox: "Chatterbox"
        case .system: "Mac voice"
        }
    }

    /// The `engine=` word in voice.log.
    public var logName: String { rawValue.lowercased() }
}

/// What is usable right now. The system voice is always usable and is always last.
public struct UltronEngineAvailability: Equatable, Sendable {
    public var elevenLabsConfigured: Bool
    public var elevenLabsPaused: Bool
    public var openAIConfigured: Bool
    public var openAIPaused: Bool
    public var geminiConfigured: Bool
    public var geminiPaused: Bool
    public var googleCloudConfigured: Bool
    public var googleCloudPaused: Bool
    public var kokoroReady: Bool
    public var kokoroPaused: Bool
    public var chatterboxReady: Bool
    public var chatterboxPaused: Bool
    /// OpenAI speech has shut down (`OpenAISpeechRetirement`): treated like a missing key, the saved choice is kept.
    public var openAIRetired: Bool

    public init(elevenLabsConfigured: Bool = false, elevenLabsPaused: Bool = false,
                openAIConfigured: Bool = false, openAIPaused: Bool = false,
                geminiConfigured: Bool = false, geminiPaused: Bool = false,
                googleCloudConfigured: Bool = false, googleCloudPaused: Bool = false,
                kokoroReady: Bool = false, kokoroPaused: Bool = false,
                chatterboxReady: Bool = false, chatterboxPaused: Bool = false,
                openAIRetired: Bool = false) {
        self.elevenLabsConfigured = elevenLabsConfigured
        self.elevenLabsPaused = elevenLabsPaused
        self.openAIConfigured = openAIConfigured
        self.openAIPaused = openAIPaused
        self.geminiConfigured = geminiConfigured
        self.geminiPaused = geminiPaused
        self.googleCloudConfigured = googleCloudConfigured
        self.googleCloudPaused = googleCloudPaused
        self.kokoroReady = kokoroReady
        self.kokoroPaused = kokoroPaused
        self.chatterboxReady = chatterboxReady
        self.chatterboxPaused = chatterboxPaused
        self.openAIRetired = openAIRetired
    }

    /// Nil when usable, else the plain reason it is skipped.
    public func skipReason(_ engine: UltronEngine) -> String? {
        switch engine {
        case .elevenLabs: !elevenLabsConfigured ? "no ElevenLabs key or worker" : (elevenLabsPaused ? "ElevenLabs paused after a failure" : nil)
        case .openAI: openAIRetired ? "OpenAI voices ended January 6, 2027" : !openAIConfigured ? "no OpenAI key" : (openAIPaused ? "OpenAI paused after a failure" : nil)
        case .gemini: !geminiConfigured ? "no Gemini key" : (geminiPaused ? "Gemini paused after a failure" : nil)
        case .googleCloud: !googleCloudConfigured ? "no Google Cloud TTS key" : (googleCloudPaused ? "Google Cloud TTS paused after a failure" : nil)
        case .kokoro: !kokoroReady ? "Kokoro not set up" : (kokoroPaused ? "Kokoro paused after a failure" : nil)
        case .chatterbox: !chatterboxReady ? "Chatterbox not ready" : (chatterboxPaused ? "Chatterbox paused after a failure" : nil)
        case .system: nil
        }
    }
}

/// `auto` (the default) or one engine the owner picked in Settings.
public enum UltronEngineChoice: Equatable, Sendable {
    case auto
    case fixed(UltronEngine)
}

public struct UltronRouteDecision: Equatable, Sendable {
    public var engine: UltronEngine
    /// One plain sentence for voice.log and the self-test receipt. Never holds a key.
    public var reason: String
}

/// Pure engine choice: no Keychain, no network. `Speaker` walks the chain until one speaks.
public enum UltronEngineRouter {
    /// Automatic order: local Kokoro first, then ElevenLabs, Google Voice (Gemini TTS, Google Cloud TTS), then Mac.
    /// OpenAI and Chatterbox are used only when the owner picks them.
    public static let autoOrder: [UltronEngine] = [.kokoro, .elevenLabs, .gemini, .googleCloud, .system]
    public static let slowMs = 2_500

    public static func chain(choice: UltronEngineChoice, availability: UltronEngineAvailability,
                             observedFirstAudioMs: [UltronEngine: Int] = [:]) -> [UltronRouteDecision] {
        switch choice {
        case .auto:
            return automaticChain(availability: availability, observedFirstAudioMs: observedFirstAudioMs)
        case .fixed(let engine):
            if engine == .system {
                return [UltronRouteDecision(engine: .system, reason: "chosen in Settings")]
            }
            if isCloud(engine) {
                if let why = availability.skipReason(engine) {
                    var fallback = automaticChain(availability: availability, observedFirstAudioMs: observedFirstAudioMs)
                    if !fallback.isEmpty {
                        fallback[0].reason = "\(engine.label) chosen but \(why); \(fallback[0].reason)"
                    }
                    return fallback
                }
                return [UltronRouteDecision(engine: engine, reason: "chosen in Settings")]
                    + local(availability, note: "local fallback after \(engine.label)")
            }
            if engine == .chatterbox {
                if let why = availability.skipReason(.chatterbox) {
                    return local(availability, note: "Chatterbox chosen but \(why); local fallback")
                }
                return [UltronRouteDecision(engine: .chatterbox, reason: "chosen in Settings")]
                    + local(availability, note: "local fallback")
            }
            if availability.skipReason(.kokoro) == nil {
                return [UltronRouteDecision(engine: .kokoro, reason: "chosen in Settings"),
                        UltronRouteDecision(engine: .system, reason: "Mac voice offline fallback")]
            }
            var fallback = automaticChain(availability: availability, observedFirstAudioMs: observedFirstAudioMs)
            if !fallback.isEmpty {
                let why = availability.skipReason(.kokoro) ?? "not set up"
                fallback[0].reason = "Kokoro chosen but \(why); \(fallback[0].reason)"
            }
            return fallback
        }
    }

    private static func automaticChain(availability: UltronEngineAvailability,
                                       observedFirstAudioMs: [UltronEngine: Int]) -> [UltronRouteDecision] {
        var candidates: [UltronEngine] = []
        for engine in autoOrder where engine != .system {
            if availability.skipReason(engine) == nil {
                candidates.append(engine)
            }
        }
        guard !candidates.isEmpty else {
            return [UltronRouteDecision(
                engine: .system,
                reason: "auto: no cloud or local voice is ready; the deepest Mac voice with the Ultron effect"
            )]
        }
        // Local Kokoro and ElevenLabs never drop behind slower fallback tiers; other cloud engines above `slowMs` drop behind faster ones.
        let ordered = orderByLatency(candidates, observedFirstAudioMs: observedFirstAudioMs)
        var decisions = ordered.enumerated().map { index, engine -> UltronRouteDecision in
            let reason = index == 0 ? "auto: \(engine.label)" : "auto fallback: \(engine.label)"
            return UltronRouteDecision(engine: engine, reason: reason)
        }
        decisions.append(UltronRouteDecision(engine: .system, reason: "Mac voice offline fallback"))
        return decisions
    }

    private static func orderByLatency(_ candidates: [UltronEngine], observedFirstAudioMs: [UltronEngine: Int]) -> [UltronEngine] {
        var pinned: [UltronEngine] = []
        var rest: [UltronEngine] = []
        for engine in candidates {
            if engine == .kokoro || engine == .elevenLabs { pinned.append(engine) } else { rest.append(engine) }
        }
        let fast = rest.filter { (observedFirstAudioMs[$0] ?? 0) <= slowMs }
        let slow = rest.filter { (observedFirstAudioMs[$0] ?? 0) > slowMs }
        return pinned + fast + slow
    }

    private static func isCloud(_ engine: UltronEngine) -> Bool {
        switch engine {
        case .elevenLabs, .gemini, .googleCloud, .openAI: true
        case .kokoro, .chatterbox, .system: false
        }
    }

    /// Kokoro when it is ready, then the Mac voice. No second cloud.
    private static func local(_ availability: UltronEngineAvailability, note: String) -> [UltronRouteDecision] {
        if availability.skipReason(.kokoro) == nil {
            return [UltronRouteDecision(engine: .kokoro, reason: note),
                    UltronRouteDecision(engine: .system, reason: "Mac voice offline fallback")]
        }
        return [UltronRouteDecision(engine: .system, reason: note)]
    }
}
