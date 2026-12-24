import Foundation

/// The stages of one spoken turn, in the order they normally happen. Raw values are the `key=` names
/// in the `[ZEUS] voice-latency` log line that `scripts/voice-latency.sh` reads.
public enum VoiceStage: String, CaseIterable, Sendable {
    case keyUp = "key_up"
    case transcriptFinal = "transcript"
    case requestSent = "request"
    case firstToken = "first_token"
    case firstSentence = "first_sentence"
    case ttsRequest = "tts_request"
    case firstAudio = "first_audio"
    case turnEnd = "turn_end"

    // Desktop Copilot stages. They share the turn clock (milliseconds since key-up) so one line covers
    // a spoken desktop command from the talk key to the verified result.
    /// A route was chosen for the desktop request: local phrasebook, AX pointing, or the model loop.
    case routeDecided = "route_decided"
    /// The control map of the front window was read from Accessibility.
    case axSnapshot = "ax_snapshot"
    /// A display frame is in hand (captured, decoded, or taken from the short cache).
    case frameReady = "frame_ready"
    /// The first complete line of the model reply arrived (streamed replies only).
    case modelFirstLine = "model_first_line"
    /// The whole model reply arrived. For a buffered reply this is the only model stage.
    case modelReply = "model_reply"
    /// The review card was requested for a step.
    case reviewShown = "review_shown"
    /// The review card was answered, approved or declined.
    case reviewAnswered = "review_answered"
    /// The first input of the step was handed to the system (AXPress, click, keys, text, scroll).
    case inputPosted = "input_posted"
    /// The fixed wait after the input ended and verification can start.
    case settleDone = "settle_done"
    /// Post-action verification finished (zero cost when the step skips it).
    case verifyDone = "verify_done"
    /// A stop request (spoken stop, Esc, takeover) was detected: the first moment Zeus knows. Marked before the
    /// kill flag is set, so `stop_ack` minus this is the cost of the stop itself.
    case stopRequested = "stop_requested"
    /// The kill flag is set: no input is posted after this. Held buttons are released and the run cancelled next.
    case stopAck = "stop_ack"

    /// The stages written first in the log line, unchanged since before the desktop stages existed.
    public static let voiceStages: [VoiceStage] = [
        .keyUp, .transcriptFinal, .requestSent, .firstToken, .firstSentence, .ttsRequest, .firstAudio, .turnEnd,
    ]

    /// The Desktop Copilot stages, in the order a step normally reaches them.
    public static let desktopStages: [VoiceStage] = allCases.filter { !voiceStages.contains($0) }

    public var isDesktop: Bool { !Self.voiceStages.contains(self) }
}

/// One latency trace per voice turn. Times are milliseconds since key-up (or since the transcript for a
/// wake or typed turn), the first mark for a stage wins, and the log line never holds the transcript,
/// the answer or any key.
public struct VoiceLatencyTrace: Sendable, Equatable {
    public private(set) var marks: [VoiceStage: Int] = [:]
    /// Desktop stages again, per round of a multi-step run (round 0 is the first observe, act, verify loop).
    /// Times stay absolute (ms since key-up). A voice stage is never stored per round.
    public private(set) var roundMarks: [Int: [VoiceStage: Int]] = [:]
    public var brainEngine = "-"
    public var model = "-"
    public var ttsEngine = "-"
    public var voice = "-"
    public var reason = "-"
    public var effectPercent: Int?
    public let turnID: String

    public init(turnID: String = UUID().uuidString.prefix(8).lowercased()) {
        self.turnID = turnID
        marks[.keyUp] = 0
    }

    /// Records a stage once. A later mark for the same stage, or a negative time, is ignored/clamped.
    public mutating func mark(_ stage: VoiceStage, atMs: Int) {
        guard marks[stage] == nil else { return }
        marks[stage] = max(0, atMs)
    }

    /// Records a desktop stage for the turn and for `round`. Each of the two keeps its first mark.
    /// Rounds beyond `maxTrackedRounds` count toward the turn only, so one runaway loop stays bounded.
    public mutating func mark(_ stage: VoiceStage, atMs: Int, round: Int) {
        mark(stage, atMs: atMs)
        guard stage.isDesktop, round >= 0, round < Self.maxTrackedRounds else { return }
        guard roundMarks[round]?[stage] == nil else { return }
        roundMarks[round, default: [:]][stage] = max(0, atMs)
    }

    public func ms(_ stage: VoiceStage) -> Int? { marks[stage] }

    public func ms(_ stage: VoiceStage, round: Int) -> Int? { roundMarks[round]?[stage] }

    /// How many rounds recorded at least one desktop stage.
    public var roundCount: Int { roundMarks.count }

    /// True when any Desktop Copilot stage was marked, so the line carries the desktop fields.
    public var hasDesktopMarks: Bool { VoiceStage.desktopStages.contains { marks[$0] != nil } }

    public static let maxTrackedRounds = 32
    /// The log line prints the first rounds only, so a 20-round run cannot make a runaway line.
    public static let maxLoggedRounds = 8

    /// Milliseconds from the stop request to the run being cancelled. Nil unless both were marked.
    public var stopMs: Int? {
        guard let requested = marks[.stopRequested], let acknowledged = marks[.stopAck] else { return nil }
        return max(0, acknowledged - requested)
    }

    /// The headline figure: talk key released to the first audio buffer scheduled for playback.
    public var keyUpToFirstAudioMs: Int? { marks[.firstAudio] }

    /// True once the turn reached `.firstAudio` or `.turnEnd`, so the log line is worth writing.
    public var isComplete: Bool { marks[.turnEnd] != nil }

    static func clean(_ text: String) -> String {
        let flat = text.replacingOccurrences(of: "\"", with: "'").replacingOccurrences(of: "\n", with: " ")
        let trimmed = flat.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? "-" : String(trimmed.prefix(140))
    }

    /// Desktop fields, only for a turn that marked a desktop stage, so a plain voice line is unchanged.
    /// `route_decided=12 ... stop_ack=- stop_ms=-`, then `rounds=3` and `r1_frame_ready=900 ...` for rounds after the first.
    /// Milliseconds and counts only: no transcript, screen text, control name or app name.
    private var desktopLogParts: [String] {
        guard hasDesktopMarks else { return [] }
        var parts = VoiceStage.desktopStages.map { "\($0.rawValue)=\(marks[$0].map(String.init) ?? "-")" }
        parts.append("stop_ms=\(stopMs.map(String.init) ?? "-")")
        parts.append("rounds=\(roundCount)")
        guard roundCount > 1 else { return parts }
        for round in roundMarks.keys.sorted().prefix(Self.maxLoggedRounds) {
            for stage in VoiceStage.desktopStages {
                if let value = roundMarks[round]?[stage] { parts.append("r\(round)_\(stage.rawValue)=\(value)") }
            }
        }
        return parts
    }

    /// `turn=ab12cd34 key_up=0 transcript=310 ... first_audio=1420 turn_end=4800 ttfa=1420 brain=... reason="..."`.
    /// A stage that never happened prints `-`.
    public var logDetail: String {
        var parts = ["turn=\(turnID)"]
        for stage in VoiceStage.voiceStages {
            parts.append("\(stage.rawValue)=\(marks[stage].map(String.init) ?? "-")")
        }
        parts.append("ttfa=\(keyUpToFirstAudioMs.map(String.init) ?? "-")")
        parts.append(contentsOf: desktopLogParts)
        parts.append("brain=\(Self.clean(brainEngine).replacingOccurrences(of: " ", with: "_"))")
        parts.append("model=\(Self.clean(model).replacingOccurrences(of: " ", with: "_"))")
        parts.append("tts=\(Self.clean(ttsEngine).replacingOccurrences(of: " ", with: "_"))")
        parts.append("voice=\(Self.clean(voice).replacingOccurrences(of: " ", with: "_"))")
        parts.append("effect=\(effectPercent.map(String.init) ?? "-")")
        parts.append("reason=\"\(Self.clean(reason))\"")
        return parts.joined(separator: " ")
    }
}

/// How fast a turn should be, per route. Used by the Settings "Test voice" button and by the docs.
public enum VoiceLatencyTargets {
    /// Key-up to first audio with a direct API brain and a cloud voice.
    public static let apiCloudVoiceMs = 1_200
    /// Key-up to first audio with only the CLI brains (and any voice).
    public static let cliOnlyMs = 2_500
    /// Scored first-audio p50. The API route stays at 1.2 s. A CLI log must also clear this ceiling.
    public static let firstAudioP50Ms = 2_000

    public static func targetMs(apiBrain: Bool, cloudVoice: Bool) -> Int {
        apiBrain && cloudVoice ? apiCloudVoiceMs : cliOnlyMs
    }

    /// The "Test voice" button measures only the voice leg (no brain), so it compares against this.
    public static let voiceLegMs = 600

    public static func voiceLegVerdict(ms: Int) -> String {
        ms <= voiceLegMs ? "fast (\(ms) ms)" : "slow (\(ms) ms, target \(voiceLegMs) ms)"
    }
}

/// Which warm-up the talk key press should trigger. Never at launch: the key going down is the signal that
/// a turn is about to happen, and the user is still speaking for a second or two.
public enum KeyDownWarm: Sendable, Equatable { case anthropicAPI, openAIAPI, claudeCLI }

public struct VoiceTurnKeys: Sendable, Equatable {
    public var anthropicKey: Bool
    public var openAIKey: Bool
    public var claudeCLI: Bool
    public var codexCLI: Bool

    public init(anthropicKey: Bool = false, openAIKey: Bool = false, claudeCLI: Bool = false, codexCLI: Bool = false) {
        self.anthropicKey = anthropicKey
        self.openAIKey = openAIKey
        self.claudeCLI = claudeCLI
        self.codexCLI = codexCLI
    }
}

public enum VoiceTurnRoute {
    public struct Brain: Sendable, Equatable {
        public var path: String
        public var model: String
        public var reason: String
        public var warm: [KeyDownWarm]
    }

    /// The fastest brain for a spoken answer given what is saved. API first (direct streaming, one warm
    /// connection), then the CLIs (a persistent lean process), nothing when none is installed.
    public static func brain(_ keys: VoiceTurnKeys) -> Brain {
        if keys.anthropicKey {
            return Brain(path: "anthropic-api", model: ModelCap.httpModel(.anthropic, tier: .fast) ?? "-",
                         reason: "Anthropic key saved: direct streaming", warm: [.anthropicAPI])
        }
        if keys.openAIKey {
            return Brain(path: "openai", model: ModelCap.httpModel(.openAI, tier: .fast) ?? "-",
                         reason: "OpenAI key saved: direct streaming", warm: [.openAIAPI])
        }
        if keys.claudeCLI {
            return Brain(path: "claude-cli", model: ModelCap.model(for: .claude, tier: .fast) ?? "-",
                         reason: "no API key: persistent lean Claude CLI", warm: [.claudeCLI])
        }
        if keys.codexCLI {
            return Brain(path: "codex-cli", model: "-", reason: "no API key and no Claude CLI: Codex CLI", warm: [])
        }
        return Brain(path: "none", model: "-", reason: "no API key and no CLI installed", warm: [])
    }

    /// Both the brain and the voice have a direct cloud route, so the 1.2 s target applies.
    public static func targetMs(_ keys: VoiceTurnKeys, cloudVoice: Bool) -> Int {
        VoiceLatencyTargets.targetMs(apiBrain: keys.anthropicKey || keys.openAIKey, cloudVoice: cloudVoice)
    }
}

/// When a persistent `claude` process can serve the next turn, and when it is replaced. A long-lived
/// process keeps its own conversation, so it is recycled every few turns to keep prompts small, and
/// whenever the wanted launch flags change (fast and deep tiers use different models).
public enum PersistentCLIPolicy {
    public static let maxTurns = 5
    public static let maxAgeSeconds: TimeInterval = 20 * 60

    public struct Slot: Sendable, Equatable {
        public var launchKey: String
        public var turnsServed: Int
        public var startedAt: Date
        public var alive: Bool
        /// The process served a turn that carried a screenshot, so its context holds the image.
        public var carriedImage: Bool

        public init(launchKey: String, turnsServed: Int, startedAt: Date, alive: Bool, carriedImage: Bool = false) {
            self.carriedImage = carriedImage
            self.launchKey = launchKey
            self.turnsServed = turnsServed
            self.startedAt = startedAt
            self.alive = alive
        }
    }

    public enum Action: Sendable, Equatable { case reuse, respawn }

    public static func action(existing: Slot?, wantedKey: String, now: Date) -> Action {
        guard let slot = existing, slot.alive, !slot.carriedImage, slot.launchKey == wantedKey,
              slot.turnsServed < maxTurns, now.timeIntervalSince(slot.startedAt) < maxAgeSeconds else { return .respawn }
        return .reuse
    }
}
