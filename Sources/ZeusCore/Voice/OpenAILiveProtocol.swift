import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Which realtime voice backend handles an opt-in live conversation.
public enum LiveVoiceProvider: String, CaseIterable, Identifiable, Codable, Sendable {
    case openAI = "openai"
    case gemini = "gemini"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .openAI: "OpenAI Live"
        case .gemini: "Gemini Live"
        }
    }
}

/// Canonical server events shared across OpenAI Live and Gemini Live sessions.
public enum LiveVoiceServerEvent: Equatable, Sendable {
    case ready
    case responseStarted
    case audioPCM24k(Data)
    case inputTranscript(text: String, isFinal: Bool)
    case outputTranscript(String)
    case outputText(String)
    case interrupted
    case turnComplete
    case toolCall(id: String, name: String, argsJSON: String)
    case notice(String)
    case error(String)
    case unknown
}

/// Exact drift-free 3:2 rational resampler from 16 kHz mic samples to 24 kHz PCM16
/// required by the OpenAI Realtime API (`audio/pcm`, rate 24000).
///
/// Maintains boundary sample and rational phase numerator in `{-2, -1, 0}` across chunks so
/// arbitrary buffer splits produce bit-for-bit identical output with zero boundary clicks.
public struct PCM24kResampler: Sendable, Equatable {
    private var hasPrevious = false
    private var previous: Float = 0
    /// Position in thirds of a 16 kHz sample relative to the start of the next input chunk.
    /// Always stays in `{-2, -1, 0}` between chunks.
    private var numerator = 0

    public init() {}

    public mutating func reset() {
        hasPrevious = false
        previous = 0
        numerator = 0
    }

    private static func finiteClamped(_ value: Float) -> Float {
        guard value.isFinite else { return 0 }
        return min(1, max(-1, value))
    }

    public mutating func resample16kTo24k(_ samples16k: [Float]) -> [Float] {
        guard !samples16k.isEmpty else { return [] }
        let count = samples16k.count
        if !hasPrevious {
            numerator = 0
            previous = Self.finiteClamped(samples16k[0])
            hasPrevious = true
        }
        let limit = (count - 1) * 3
        var out: [Float] = []
        out.reserveCapacity((count * 3) / 2 + 2)

        while numerator <= limit {
            let idx = numerator >= 0 ? (numerator / 3) : -1
            let rem = numerator - idx * 3
            let s0 = idx < 0 ? previous : Self.finiteClamped(samples16k[idx])
            let s1 = (idx + 1 < count) ? Self.finiteClamped(samples16k[idx + 1]) : s0
            let sample = rem == 0 ? s0 : (s0 + (s1 - s0) * (Float(rem) / 3.0))
            out.append(Self.finiteClamped(sample))
            numerator += 2
        }

        previous = Self.finiteClamped(samples16k[count - 1])
        numerator -= count * 3
        return out
    }

    public mutating func encodePCM16From16k(_ samples16k: [Float]) -> Data {
        let resampled = resample16kTo24k(samples16k)
        guard !resampled.isEmpty else { return Data() }
        return PCM16.encode(resampled)
    }
}

/// Pure wire protocol for OpenAI's GA Realtime API (`wss://api.openai.com/v1/realtime`).
///
/// Supports both native speech-to-speech (`output_modalities: ["audio"]`) and text-only
/// realtime output (`output_modalities: ["text"]`) for local Kokoro speech synthesis, with
/// 24 kHz mono PCM16 audio, semantic/server VAD, barge-in cancellation, and tool calls.
public enum OpenAILiveProtocol {
    public enum Model: String, CaseIterable, Identifiable, Codable, Sendable {
        case realtime21 = "gpt-realtime-2.1"
        case realtime21Mini = "gpt-realtime-2.1-mini"
        case realtime = "gpt-realtime"

        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .realtime21: "GPT Realtime 2.1"
            case .realtime21Mini: "GPT Realtime 2.1 Mini"
            case .realtime: "GPT Realtime"
            }
        }

        public var detail: String {
            switch self {
            case .realtime21: "Flagship speech-to-speech realtime model with low-latency barge-in."
            case .realtime21Mini: "Faster, lower-cost realtime speech-to-speech model."
            case .realtime: "Legacy realtime snapshot for compatible deployments."
            }
        }
    }

    public enum OutputMode: String, CaseIterable, Identifiable, Codable, Sendable {
        case nativeAudio = "audio"
        case kokoro = "kokoro"

        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .nativeAudio: "OpenAI Realtime voice"
            case .kokoro: "Local Kokoro voice"
            }
        }
    }

    public enum TurnDetection: String, CaseIterable, Codable, Sendable {
        case semanticVAD = "semantic_vad"
        case serverVAD = "server_vad"
    }

    public struct VoiceOption: Equatable, Identifiable, Sendable {
        public let id: String
        public let title: String
        public let detail: String

        public init(id: String, title: String, detail: String) {
            self.id = id
            self.title = title
            self.detail = detail
        }
    }

    /// The 10 built-in voices accepted by OpenAI GA Realtime sessions (`gpt-realtime-2.1` / `2.1-mini`).
    /// TTS-only voices such as `onyx`, `nova`, or `fable` are rejected by Realtime and sanitized to `defaultVoice`.
    public static let defaultVoice = "marin"
    public static let defaultTranscriptionModel = "gpt-4o-mini-transcribe"
    public static let defaultEndpointBase = "wss://api.openai.com/v1/realtime"

    public static let voices: [VoiceOption] = [
        VoiceOption(id: "marin", title: "Marin", detail: "Natural, recommended"),
        VoiceOption(id: "cedar", title: "Cedar", detail: "Warm, recommended"),
        VoiceOption(id: "ash", title: "Ash", detail: "Clear and grounded"),
        VoiceOption(id: "ballad", title: "Ballad", detail: "Expressive"),
        VoiceOption(id: "coral", title: "Coral", detail: "Bright and warm"),
        VoiceOption(id: "echo", title: "Echo", detail: "Steady baritone"),
        VoiceOption(id: "sage", title: "Sage", detail: "Calm and measured"),
        VoiceOption(id: "shimmer", title: "Shimmer", detail: "Crisp and light"),
        VoiceOption(id: "verse", title: "Verse", detail: "Conversational"),
        VoiceOption(id: "alloy", title: "Alloy", detail: "Balanced neutral"),
    ]

    public static let validVoiceIDs: Set<String> = Set(voices.map(\.id))

    /// Ensures only a valid Realtime voice ID reaches `session.update`.
    public static func sanitizedVoice(_ raw: String?) -> String {
        let clean = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return validVoiceIDs.contains(clean) ? clean : defaultVoice
    }

    private static func isLoopbackHost(_ host: String) -> Bool {
        let lower = host.lowercased()
        return lower == "localhost" || lower == "127.0.0.1" || lower == "::1" || lower == "[::1]"
    }

    /// Builds a GA Realtime WebSocket request with `Authorization: Bearer <key>` (never in the URL query).
    /// Accepts optional custom base URLs (`https://...` or `wss://...`); plaintext `http://`/`ws://`
    /// is restricted strictly to loopback hosts so API keys never traverse a remote network unencrypted.
    public static func webSocketRequest(
        apiKey: String,
        model: Model = .realtime21,
        baseURL: String? = nil,
        timeout: TimeInterval = 30
    ) -> URLRequest? {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return nil }

        let targetURL: URL
        if let rawBase = baseURL?.trimmingCharacters(in: .whitespacesAndNewlines), !rawBase.isEmpty {
            guard var components = URLComponents(string: rawBase) else { return nil }
            guard let host = components.host, !host.isEmpty else { return nil }
            switch components.scheme?.lowercased() {
            case "https":
                components.scheme = "wss"
            case "wss":
                break
            case "http":
                guard isLoopbackHost(host) else { return nil }
                components.scheme = "ws"
            case "ws":
                guard isLoopbackHost(host) else { return nil }
            default:
                return nil
            }
            var trimmedPath = components.path
            while trimmedPath.hasSuffix("/") {
                trimmedPath.removeLast()
            }
            if !trimmedPath.hasSuffix("/realtime") {
                trimmedPath += "/realtime"
            }
            components.path = trimmedPath
            var items = components.queryItems ?? []
            items.removeAll { $0.name == "model" }
            items.append(URLQueryItem(name: "model", value: model.rawValue))
            components.queryItems = items
            guard let built = components.url else { return nil }
            targetURL = built
        } else {
            guard var components = URLComponents(string: defaultEndpointBase) else { return nil }
            components.queryItems = [URLQueryItem(name: "model", value: model.rawValue)]
            guard let built = components.url else { return nil }
            targetURL = built
        }

        var request = URLRequest(url: targetURL, timeoutInterval: timeout)
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        return request
    }

    /// GA `session.update` event configuring 24 kHz PCM16 audio, VAD, input transcription,
    /// optional function tools, and either native OpenAI Realtime audio output or text-only output.
    public static func sessionUpdateJSON(
        voice: String = defaultVoice,
        instructions: String? = nil,
        outputMode: OutputMode = .nativeAudio,
        turnDetection: TurnDetection = .semanticVAD,
        transcriptionModel: String? = defaultTranscriptionModel,
        tools: [[String: Any]]? = nil,
        reasoningEffort: String? = nil,
        silenceDurationMs: Int? = nil
    ) -> String {
        var vadConfig: [String: Any] = ["type": turnDetection.rawValue]
        if turnDetection == .serverVAD, let silenceDurationMs, silenceDurationMs > 0 {
            vadConfig["silence_duration_ms"] = silenceDurationMs
            vadConfig["prefix_padding_ms"] = 300
        }
        var inputAudio: [String: Any] = [
            "format": ["type": "audio/pcm", "rate": 24_000],
            "turn_detection": vadConfig,
        ]
        if let transcriptionModel = transcriptionModel?.trimmingCharacters(in: .whitespacesAndNewlines),
           !transcriptionModel.isEmpty {
            inputAudio["transcription"] = ["model": transcriptionModel]
        }

        var audioConfig: [String: Any] = ["input": inputAudio]
        if outputMode == .nativeAudio {
            audioConfig["output"] = [
                "format": ["type": "audio/pcm", "rate": 24_000],
                "voice": sanitizedVoice(voice),
            ]
        }

        var session: [String: Any] = [
            "type": "realtime",
            "output_modalities": outputMode == .nativeAudio ? ["audio"] : ["text"],
            "audio": audioConfig,
        ]
        if let instructions = instructions?.trimmingCharacters(in: .whitespacesAndNewlines),
           !instructions.isEmpty {
            session["instructions"] = instructions
        }
        if let tools, !tools.isEmpty {
            session["tools"] = tools
        }
        if let reasoningEffort, !reasoningEffort.isEmpty {
            session["reasoning"] = ["effort": reasoningEffort]
        }
        return encodeJSON([
            "type": "session.update",
            "session": session,
        ])
    }

    /// Drops audio the server has buffered but not yet turned into an utterance.
    public static func audioBufferClearJSON() -> String {
        encodeJSON(["type": "input_audio_buffer.clear"])
    }

    /// Appends one chunk of 24 kHz mono PCM16 audio to the live input buffer.
    public static func audioAppendJSON(pcm24k: Data) -> String {
        encodeJSON([
            "type": "input_audio_buffer.append",
            "audio": pcm24k.base64EncodedString(),
        ])
    }

    /// Sends a user text message followed by `response.create`.
    public static func clientTextTurnEvents(_ text: String) -> [String] {
        let itemCreate = encodeJSON([
            "type": "conversation.item.create",
            "item": [
                "type": "message",
                "role": "user",
                "content": [
                    ["type": "input_text", "text": text],
                ],
            ],
        ])
        let responseCreate = encodeJSON(["type": "response.create"])
        return [itemCreate, responseCreate]
    }

    /// Adds one screenshot frame as a user `input_image` item without triggering a response on its own,
    /// so the model has live screen context when the user speaks or sends a message.
    /// Supply `itemID` to replace previous screen frames via `deleteItemJSON(itemID:)`.
    public static func imageFrameJSON(jpeg: Data, label: String? = nil, itemID: String? = nil) -> String {
        var content: [[String: Any]] = []
        if let label = label?.trimmingCharacters(in: .whitespacesAndNewlines), !label.isEmpty {
            content.append(["type": "input_text", "text": "Current screen: \(label)"])
        }
        content.append([
            "type": "input_image",
            "image_url": "data:image/jpeg;base64,\(jpeg.base64EncodedString())",
        ])
        var item: [String: Any] = [
            "type": "message",
            "role": "user",
            "content": content,
        ]
        if let itemID = itemID?.trimmingCharacters(in: .whitespacesAndNewlines), !itemID.isEmpty {
            item["id"] = itemID
        }
        return encodeJSON([
            "type": "conversation.item.create",
            "item": item,
        ])
    }

    /// Removes a previous conversation item (for example, an older screen frame) so context stays bounded.
    public static func deleteItemJSON(itemID: String) -> String {
        encodeJSON([
            "type": "conversation.item.delete",
            "item_id": itemID,
        ])
    }

    /// Cancels an in-flight model response (barge-in).
    public static func cancelResponseJSON() -> String {
        encodeJSON(["type": "response.cancel"])
    }

    /// Returns a completed function tool result and asks the model to continue.
    public static func toolOutputEvents(callID: String, output: String) -> [String] {
        let itemCreate = encodeJSON([
            "type": "conversation.item.create",
            "item": [
                "type": "function_call_output",
                "call_id": callID,
                "output": output,
            ],
        ])
        let responseCreate = encodeJSON(["type": "response.create"])
        return [itemCreate, responseCreate]
    }

    /// Returns a completed tool result followed by a fresh post-action screenshot before requesting the next response.
    public static func toolOutputWithImageEvents(
        callID: String,
        output: String,
        jpeg: Data?,
        label: String? = nil,
        itemID: String? = nil
    ) -> [String] {
        var events: [String] = [
            encodeJSON([
                "type": "conversation.item.create",
                "item": [
                    "type": "function_call_output",
                    "call_id": callID,
                    "output": output,
                ],
            ]),
        ]
        if let jpeg, !jpeg.isEmpty {
            events.append(imageFrameJSON(jpeg: jpeg, label: label, itemID: itemID))
        }
        events.append(encodeJSON(["type": "response.create"]))
        return events
    }

    /// Parses one OpenAI Realtime server JSON message (supports both GA and legacy beta event names).
    public static func parseServerEvents(_ rawMessage: String) -> [LiveVoiceServerEvent] {
        guard let root = try? JSONSerialization.jsonObject(with: Data(rawMessage.utf8)) as? [String: Any],
              let type = root["type"] as? String else {
            return [.unknown]
        }

        switch type {
        case "session.created", "session.updated":
            return [.ready]

        case "response.created":
            return [.responseStarted]

        case "response.output_audio.delta", "response.audio.delta":
            if let b64 = root["delta"] as? String, let pcm = Data(base64Encoded: b64), !pcm.isEmpty {
                return [.audioPCM24k(pcm)]
            }
            return []

        case "response.output_audio_transcript.delta", "response.audio_transcript.delta":
            if let delta = root["delta"] as? String, !delta.isEmpty {
                return [.outputTranscript(delta)]
            }
            return []

        case "response.output_text.delta", "response.text.delta":
            if let delta = root["delta"] as? String, !delta.isEmpty {
                return [.outputText(delta)]
            }
            return []

        case "conversation.item.input_audio_transcription.delta":
            if let delta = root["delta"] as? String, !delta.isEmpty {
                return [.inputTranscript(text: delta, isFinal: false)]
            }
            return []

        case "conversation.item.input_audio_transcription.completed":
            if let transcript = root["transcript"] as? String, !transcript.isEmpty {
                return [.inputTranscript(text: transcript, isFinal: true)]
            }
            return []

        case "input_audio_buffer.speech_started":
            return [.interrupted]

        case "response.done":
            if let response = root["response"] as? [String: Any],
               let status = response["status"] as? String,
               status == "failed" {
                let details = response["status_details"] as? [String: Any]
                let err = details?["error"] as? [String: Any]
                let message = (err?["message"] as? String) ?? "OpenAI Live response failed."
                return [.error(message), .turnComplete]
            }
            return [.turnComplete]

        case "response.function_call_arguments.done":
            let callID = (root["call_id"] as? String) ?? ""
            let name = (root["name"] as? String) ?? ""
            let arguments = (root["arguments"] as? String) ?? "{}"
            guard !name.isEmpty else { return [.unknown] }
            return [.toolCall(id: callID, name: name, argsJSON: arguments)]

        case "error":
            if let err = root["error"] as? [String: Any] {
                if (err["code"] as? String) == "response_cancel_not_active" {
                    return []
                }
                if let message = err["message"] as? String, !message.isEmpty {
                    return [.error(message)]
                }
            }
            return [.error("OpenAI Live session error.")]

        default:
            return [.unknown]
        }
    }

    private static func encodeJSON(_ object: [String: Any]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]),
              let text = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return text
    }
}

public extension GeminiLiveProtocol.ServerEvent {
    /// Adapts Gemini Live server events into the shared `LiveVoiceServerEvent` stream.
    var liveEvent: LiveVoiceServerEvent {
        switch self {
        case .setupComplete: .ready
        case .audioPCM24k(let pcm): .audioPCM24k(pcm)
        case .inputTranscript(let text, let isFinal): .inputTranscript(text: text, isFinal: isFinal)
        case .outputTranscript(let text, _): .outputTranscript(text)
        case .interrupted: .interrupted
        case .turnComplete: .turnComplete
        case .toolCall(let id, let name, let args): .toolCall(id: id, name: name, argsJSON: args)
        case .goAway(let timeLeft):
            .notice("Gemini Live session ending\(timeLeft.map { " in \($0)" } ?? "").")
        case .error(let msg): .error(msg)
        case .unknown: .unknown
        }
    }
}
