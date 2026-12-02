import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Builds the Gemini text-to-speech request and reads its reply.
///
/// Source (read 2026-11-16): https://ai.google.dev/gemini-api/docs/speech-generation, which redirects to
/// https://aistudio.google.com/docs/speech-generation. The current Gemini 3.8 TTS models
/// (`gemini-3.8-flash-tts`, `gemini-3.8-flash-lite-tts`) use the Interactions API:
/// `POST https://generativelanguage.googleapis.com/v1beta/interactions`, header `x-goog-api-key`,
/// `generation_config.speech_config[{voice}]`, `response_format{type:audio, mime_type:audio/l16, sample_rate:24000}`.
/// The audio comes back base64 in `steps[].content[].data` (the last audio block). The default for a unary request
/// is a WAV file, so raw 16-bit 24 kHz mono PCM is requested explicitly. Older preview models used
/// `generateContent` with `responseModalities: ["AUDIO"]`; the page lists them as superseded.
/// The reply shape of this exact call was read from the docs, not exercised with a live key here.
/// Selectable Gemini 3.8 text-to-speech models on the Interactions API.
public enum GeminiTTSModel: String, CaseIterable, Identifiable, Codable, Sendable {
    case flashLite = "gemini-3.8-flash-lite-tts"
    case flash = "gemini-3.8-flash-tts"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .flashLite: "Gemini 3.8 Flash-Lite TTS"
        case .flash: "Gemini 3.8 Flash TTS"
        }
    }

    public var detail: String {
        switch self {
        case .flashLite: "Fast, low-latency speech for everyday replies and streaming audio (103 languages)."
        case .flash: "Studio fidelity, deeper acting nuance, regional dialects, and voice design (132 languages)."
        }
    }

    public static func resolve(stored: String?) -> GeminiTTSModel {
        guard let stored = stored?.trimmingCharacters(in: .whitespacesAndNewlines), !stored.isEmpty else {
            return .flashLite
        }
        return GeminiTTSModel(rawValue: stored) ?? .flashLite
    }
}

public enum GeminiTTSRequest {
    public static let defaultModel = GeminiTTSModel.flashLite.rawValue
    public static let studioModel = GeminiTTSModel.flash.rawValue
    public static let endpoint = URL(string: "https://generativelanguage.googleapis.com/v1beta/interactions")!
    public static let sampleRate = 24_000

    public struct Config: Sendable, Equatable {
        public var model: String
        public var voice: String
        public var apiKey: String
        /// Sustained turn-level delivery cues passed via `speech_metadata.style` (never read aloud).
        public var style: String?
        /// When true, sets `"stream": true` on the Interactions API for incremental raw PCM SSE deltas.
        public var stream: Bool

        public init(
            model: String = GeminiTTSRequest.defaultModel,
            voice: String = GeminiVoiceCatalog.defaultVoice,
            apiKey: String,
            style: String? = nil,
            stream: Bool = false
        ) {
            self.model = model
            self.voice = voice
            self.apiKey = apiKey
            self.style = style
            self.stream = stream
        }
    }

    /// One turn in a multi-speaker Gemini 3.8 TTS script.
    public struct SpeakerTurn: Sendable, Equatable {
        public var speaker: String
        public var text: String
        public var style: String?

        public init(speaker: String, text: String, style: String? = nil) {
            self.speaker = speaker
            self.text = text
            self.style = style
        }
    }

    public static func body(text: String, config: Config) -> [String: Any] {
        var contentItem: [String: Any] = ["type": "text", "text": text]
        if let style = config.style?.trimmingCharacters(in: .whitespacesAndNewlines), !style.isEmpty {
            contentItem["annotations"] = [[
                "type": "speech_metadata",
                "style": style,
            ]]
        }
        var payload: [String: Any] = [
            "model": config.model,
            "input": [[
                "type": "user_input",
                "content": [contentItem],
            ]],
            "response_format": ["type": "audio", "mime_type": "audio/l16", "sample_rate": sampleRate],
            "generation_config": ["speech_config": [["voice": config.voice]]],
        ]
        if config.stream {
            payload["stream"] = true
        }
        return payload
    }

    /// Multi-speaker Interactions API body pairing per-turn `speech_metadata` with `speech_config`.
    public static func multiSpeakerBody(
        turns: [SpeakerTurn],
        speakerVoices: [(speaker: String, voice: String)],
        model: String = GeminiTTSRequest.studioModel,
        stream: Bool = false
    ) -> [String: Any] {
        let content: [[String: Any]] = turns.map { turn in
            var metadata: [String: Any] = [
                "type": "speech_metadata",
                "speaker": turn.speaker,
            ]
            if let style = turn.style?.trimmingCharacters(in: .whitespacesAndNewlines), !style.isEmpty {
                metadata["style"] = style
            }
            return [
                "type": "text",
                "text": turn.text,
                "annotations": [metadata],
            ]
        }
        let speechConfig: [[String: Any]] = speakerVoices.map {
            ["speaker": $0.speaker, "voice": $0.voice]
        }
        var payload: [String: Any] = [
            "model": model,
            "input": [[
                "type": "user_input",
                "content": content,
            ]],
            "response_format": ["type": "audio", "mime_type": "audio/l16", "sample_rate": sampleRate],
            "generation_config": ["speech_config": speechConfig],
        ]
        if stream { payload["stream"] = true }
        return payload
    }

    public static func makeRequest(text: String, config: Config, timeout: TimeInterval = 30) -> URLRequest? {
        guard !config.apiKey.isEmpty, !text.isEmpty else { return nil }
        var request = URLRequest(url: endpoint, timeoutInterval: timeout)
        request.httpMethod = "POST"
        request.setValue(config.apiKey, forHTTPHeaderField: "x-goog-api-key")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if config.stream {
            request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        }
        request.httpBody = try? JSONSerialization.data(withJSONObject: body(text: text, config: config))
        return request
    }

    /// A line for voice.log. It never holds the key.
    public static func logSummary(config: Config) -> String {
        let styleTag = config.style?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false ? " styled=true" : ""
        let streamTag = config.stream ? " stream=true" : ""
        return "gemini model=\(config.model) voice=\(config.voice)\(styleTag)\(streamTag)"
    }

    /// The raw 16-bit 24 kHz mono PCM in a reply, or nil when there is no audio. A WAV reply loses its header.
    public static func pcm(fromResponse data: Data) -> Data? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let steps = root["steps"] as? [[String: Any]] else { return nil }
        var last: String?
        for step in steps where step["type"] as? String == "model_output" {
            for block in step["content"] as? [[String: Any]] ?? [] where block["type"] as? String == "audio" {
                if let encoded = block["data"] as? String { last = encoded }
            }
        }
        guard let last, let audio = Data(base64Encoded: last), !audio.isEmpty else { return nil }
        return stripWAVHeader(audio)
    }

    public static func stripWAVHeader(_ data: Data) -> Data {
        let bytes = data.startIndex == 0 ? data : Data(data)
        guard bytes.count >= 44, bytes.prefix(4) == Data("RIFF".utf8), bytes[8..<12] == Data("WAVE".utf8) else { return bytes }
        var at = 12
        while at + 8 <= bytes.count {
            let size = Int(bytes[at + 4]) | Int(bytes[at + 5]) << 8 | Int(bytes[at + 6]) << 16 | Int(bytes[at + 7]) << 24
            if bytes[at..<(at + 4)] == Data("data".utf8) {
                let start = at + 8
                let end = size == 0 ? bytes.count : min(bytes.count, start + size)
                return Data(bytes[start..<end])
            }
            at += 8 + size + (size & 1)
        }
        return bytes
    }

    /// A WAV file around 24 kHz mono 16-bit PCM, so a preview can play from a temporary file.
    public static func wav(fromPCM pcm: Data) -> Data {
        func le32(_ value: Int) -> [UInt8] { (0..<4).map { UInt8((value >> (8 * $0)) & 0xFF) } }
        func le16(_ value: Int) -> [UInt8] { (0..<2).map { UInt8((value >> (8 * $0)) & 0xFF) } }
        var header = Data("RIFF".utf8)
        header.append(contentsOf: le32(36 + pcm.count))
        header.append(Data("WAVEfmt ".utf8))
        header.append(contentsOf: le32(16) + le16(1) + le16(1) + le32(sampleRate) + le32(sampleRate * 2) + le16(2) + le16(16))
        header.append(Data("data".utf8))
        header.append(contentsOf: le32(pcm.count))
        return header + pcm
    }
}

/// Incremental Server-Sent Events parser for Gemini 3.8 TTS Interactions API streaming (`stream: true`).
///
/// Handles both the current `step.delta` schema (`delta.type == "audio"`, `delta.data`) and legacy
/// `content.delta` frames, stripping a WAV header only if the first chunk arrives wrapped.
public struct GeminiTTSStreamParser: Sendable {
    public enum Event: Equatable, Sendable {
        case audio(Data)
        case completed
        case error(String)
    }

    private static let maxBufferedBytes = 4 * 1024 * 1024
    private var dataLines: [String] = []
    private var bufferedBytes = 0
    private var strippedInitialHeader = false

    public init() {}

    /// Feeds one line (without trailing `\r`/`\n`) from an SSE stream. Returns an event on blank-line boundaries.
    public mutating func feedLine(_ rawLine: String) -> Event? {
        let line = rawLine.hasSuffix("\r") ? String(rawLine.dropLast()) : rawLine
        if line.isEmpty {
            return flushEvent()
        }
        if line.hasPrefix("data:") {
            var payload = String(line.dropFirst(5))
            if payload.hasPrefix(" ") { payload.removeFirst() }
            bufferedBytes += payload.utf8.count
            if bufferedBytes > Self.maxBufferedBytes {
                dataLines.removeAll(keepingCapacity: false)
                bufferedBytes = 0
                return .error("Gemini audio frame exceeded size limit")
            }
            dataLines.append(payload)
        }
        return nil
    }

    /// Flushes any trailing buffered SSE frame when the stream reaches EOF.
    public mutating func finish() -> Event? {
        flushEvent()
    }

    private mutating func flushEvent() -> Event? {
        guard !dataLines.isEmpty else { return nil }
        let joined = dataLines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        dataLines.removeAll(keepingCapacity: true)
        bufferedBytes = 0
        guard !joined.isEmpty else { return nil }
        if joined == "[DONE]" { return .completed }
        guard let root = try? JSONSerialization.jsonObject(with: Data(joined.utf8)) as? [String: Any] else {
            return nil
        }
        if let err = root["error"] as? [String: Any] {
            let message = (err["message"] as? String) ?? "Gemini audio stream error"
            return .error(message)
        }
        let eventType = root["event_type"] as? String
        if eventType == "interaction.completed" || eventType == "interaction.complete" {
            return .completed
        }
        if let delta = root["delta"] as? [String: Any],
           delta["type"] as? String == "audio",
           let encoded = delta["data"] as? String,
           let raw = Data(base64Encoded: encoded), !raw.isEmpty {
            let pcm: Data
            if !strippedInitialHeader {
                strippedInitialHeader = true
                pcm = GeminiTTSRequest.stripWAVHeader(raw)
            } else {
                pcm = raw
            }
            return pcm.isEmpty ? nil : .audio(pcm)
        }
        return nil
    }
}
