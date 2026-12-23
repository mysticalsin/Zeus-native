import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Structured voice delivery factors for Gemini 3.8 TTS (`speech_metadata.style`).
///
/// Gemini 3.8 treats `text` strictly as a verbatim transcript; sustained emotional tone, pace,
/// accent, and situational acting belong in `speech_metadata.style` so instructions are never spoken aloud.
public struct GeminiVoiceFactors: Codable, Equatable, Sendable {
    public enum Tone: String, CaseIterable, Identifiable, Codable, Sendable {
        case auto
        case calm
        case warm
        case crisp
        case playful
        case whispered
        case authoritative
        case reflective
        case energetic

        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .auto: "Match personality"
            case .calm: "Calm"
            case .warm: "Warm"
            case .crisp: "Crisp"
            case .playful: "Playful"
            case .whispered: "Whispered"
            case .authoritative: "Authoritative"
            case .reflective: "Reflective"
            case .energetic: "Energetic"
            }
        }

        public var promptPhrase: String? {
            switch self {
            case .auto: nil
            case .calm: "calm and composed"
            case .warm: "warm and conversational"
            case .crisp: "crisp and articulate"
            case .playful: "lightly amused and playful"
            case .whispered: "softly whispered and intimate"
            case .authoritative: "steady, confident, and authoritative"
            case .reflective: "thoughtful and reflective"
            case .energetic: "bright and energetic"
            }
        }
    }

    public enum Pace: String, CaseIterable, Identifiable, Codable, Sendable {
        case auto
        case slower
        case measured
        case brisk

        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .auto: "Automatic"
            case .slower: "Slower"
            case .measured: "Measured"
            case .brisk: "Brisk"
            }
        }

        public var promptPhrase: String? {
            switch self {
            case .auto: nil
            case .slower: "unhurried, slightly slower pace"
            case .measured: "even, measured cadence"
            case .brisk: "crisp, brisk pace"
            }
        }
    }

    public enum Situation: String, CaseIterable, Codable, Sendable {
        case standard
        case greeting
        case guiding
        case alert
        case lateNight
        case thinking

        public var promptPhrase: String? {
            switch self {
            case .standard: nil
            case .greeting: "welcoming"
            case .guiding: "patient and clear, guiding step by step"
            case .alert: "focused and attentive"
            case .lateNight: "quiet and low-voiced"
            case .thinking: "brief and unhurried"
            }
        }
    }

    public static let knownInlineTags: Set<String> = [
        "laugh", "chuckle", "sigh", "gasp", "cough", "yawn", "whisper",
        "short pause", "long pause", "pause", "clear throat",
    ]

    public var tone: Tone
    public var pace: Pace
    public var accent: String
    public var customStyle: String
    public var allowInlineVocalTags: Bool

    public init(
        tone: Tone = .auto,
        pace: Pace = .auto,
        accent: String = "",
        customStyle: String = "",
        allowInlineVocalTags: Bool = false
    ) {
        self.tone = tone
        self.pace = pace
        self.accent = accent
        self.customStyle = customStyle
        self.allowInlineVocalTags = allowInlineVocalTags
    }

    /// Builds a single bounded `speech_metadata.style` phrase combining Zeus's personality,
    /// selected voice factors, and optional situational cue.
    public func composedStyle(
        personalityIsWry: Bool,
        situation: Situation = .standard
    ) -> String? {
        var parts: [String] = []
        if let explicit = tone.promptPhrase {
            parts.append(explicit)
        } else {
            parts.append(personalityIsWry
                ? "calm, articulate, subtly wry, and composed"
                : "clear, concise, and natural")
        }
        if let paceCue = pace.promptPhrase {
            parts.append(paceCue)
        }
        let trimmedAccent = Self.sanitizeClause(accent, maxLength: 60)
        if !trimmedAccent.isEmpty {
            parts.append("\(trimmedAccent) accent")
        }
        if let cue = situation.promptPhrase {
            parts.append(cue)
        }
        let custom = Self.sanitizeClause(customStyle, maxLength: 140)
        if !custom.isEmpty {
            parts.append(custom)
        }
        let joined = parts.joined(separator: ", ")
        return joined.isEmpty ? nil : joined
    }

    /// Prepares the literal transcript for Gemini 3.8 TTS. When `allowInlineVocalTags` is false,
    /// strips known inline vocal tags (such as `<sigh>` or `<short pause>`) so they are never read literally.
    public func preparedTranscript(_ raw: String) -> String {
        guard !allowInlineVocalTags else { return raw }
        var output = raw
        for tag in Self.knownInlineTags {
            let pattern = "<\(tag)>"
            while let range = output.range(of: pattern, options: .caseInsensitive) {
                output.removeSubrange(range)
            }
        }
        return output
            .replacingOccurrences(of: "  ", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func sanitizeClause(_ raw: String, maxLength: Int) -> String {
        let cleaned = raw
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard cleaned.count > maxLength else { return cleaned }
        return String(cleaned.prefix(maxLength)).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// REST request builders and response decoders for the Gemini 3.8 Voices API (`/v1beta/voices`):
/// Extended Voice Library listing/filtering, Voice Design (`type: "prompted"`),
/// Voice Remixing (`prompted.base_voice`), and Voice Deletion.
public enum GeminiVoicesAPI {
    public static let endpoint = URL(string: "https://generativelanguage.googleapis.com/v1beta/voices")!

    public enum VoiceSourceType: String, CaseIterable, Codable, Sendable {
        case prebuilt
        case prompted
        case replicated
    }

    public struct ListFilter: Equatable, Sendable {
        public var search: String?
        public var languageCode: String?
        public var gender: String?
        public var pitch: String?
        public var context: String?
        public var types: [VoiceSourceType]
        public var pageSize: Int
        public var pageToken: String?

        public init(
            search: String? = nil,
            languageCode: String? = nil,
            gender: String? = nil,
            pitch: String? = nil,
            context: String? = nil,
            types: [VoiceSourceType] = [],
            pageSize: Int = 50,
            pageToken: String? = nil
        ) {
            self.search = search
            self.languageCode = languageCode
            self.gender = gender
            self.pitch = pitch
            self.context = context
            self.types = types
            self.pageSize = min(1000, max(1, pageSize))
            self.pageToken = pageToken
        }
    }

    public struct VoiceRecord: Identifiable, Equatable, Sendable {
        public var id: String
        public var displayName: String
        public var sourceType: String
        public var description: String
        public var languageCode: String?
        public var accent: String?
        public var gender: String?
        public var pitch: String?
        public var baseVoice: String?
        public var promptInput: String?
        public var expireTime: String?
        public var sampleAudioWAV: Data?

        public init(
            id: String,
            displayName: String,
            sourceType: String = "prebuilt",
            description: String = "",
            languageCode: String? = nil,
            accent: String? = nil,
            gender: String? = nil,
            pitch: String? = nil,
            baseVoice: String? = nil,
            promptInput: String? = nil,
            expireTime: String? = nil,
            sampleAudioWAV: Data? = nil
        ) {
            self.id = id
            self.displayName = displayName
            self.sourceType = sourceType
            self.description = description
            self.languageCode = languageCode
            self.accent = accent
            self.gender = gender
            self.pitch = pitch
            self.baseVoice = baseVoice
            self.promptInput = promptInput
            self.expireTime = expireTime
            self.sampleAudioWAV = sampleAudioWAV
        }

        public var summaryLine: String {
            let bits = [accent, gender, pitch].compactMap { $0 }.filter { !$0.isEmpty }
            if !description.isEmpty { return description }
            if !bits.isEmpty { return bits.joined(separator: ", ") }
            if let base = baseVoice, !base.isEmpty { return "Remix of \(base)" }
            return sourceType.capitalized
        }
    }

    public struct ListResponse: Equatable, Sendable {
        public var voices: [VoiceRecord]
        public var nextPageToken: String?

        public init(voices: [VoiceRecord], nextPageToken: String? = nil) {
            self.voices = voices
            self.nextPageToken = nextPageToken
        }
    }

    /// `GET /v1beta/voices` for browsing the 2,000+ Extended Voice Library and project custom voices.
    public static func listRequest(apiKey: String, filter: ListFilter = ListFilter(), timeout: TimeInterval = 20) -> URLRequest? {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return nil }
        var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false)!
        var items: [URLQueryItem] = [URLQueryItem(name: "page_size", value: String(filter.pageSize))]
        if let q = filter.search?.trimmingCharacters(in: .whitespacesAndNewlines), !q.isEmpty {
            items.append(URLQueryItem(name: "search", value: q))
        }
        if let lang = filter.languageCode?.trimmingCharacters(in: .whitespacesAndNewlines), !lang.isEmpty {
            items.append(URLQueryItem(name: "language_code", value: lang))
        }
        if let gender = filter.gender?.trimmingCharacters(in: .whitespacesAndNewlines), !gender.isEmpty {
            items.append(URLQueryItem(name: "gender", value: gender))
        }
        if let pitch = filter.pitch?.trimmingCharacters(in: .whitespacesAndNewlines), !pitch.isEmpty {
            items.append(URLQueryItem(name: "pitch", value: pitch))
        }
        if let context = filter.context?.trimmingCharacters(in: .whitespacesAndNewlines), !context.isEmpty {
            items.append(URLQueryItem(name: "context", value: context))
        }
        for kind in filter.types {
            items.append(URLQueryItem(name: "type", value: kind.rawValue))
        }
        if let token = filter.pageToken?.trimmingCharacters(in: .whitespacesAndNewlines), !token.isEmpty {
            items.append(URLQueryItem(name: "page_token", value: token))
        }
        components.queryItems = items
        guard let url = components.url else { return nil }
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.httpMethod = "GET"
        request.setValue(key, forHTTPHeaderField: "x-goog-api-key")
        return request
    }

    /// `POST /v1beta/voices` (Voice Design): creates a persistent custom `voice_...` persona from a description.
    public static func designRequest(
        apiKey: String,
        prompt: String,
        displayName: String? = nil,
        languageCode: String? = nil,
        gender: String? = nil,
        model: String = GeminiTTSRequest.studioModel,
        timeout: TimeInterval = 45
    ) -> URLRequest? {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanPrompt = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, !cleanPrompt.isEmpty else { return nil }
        var voice: [String: Any] = [
            "model": model,
            "type": "prompted",
            "prompted": ["input": cleanPrompt],
        ]
        if let name = displayName?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
            voice["display_name"] = name
        }
        if let lang = languageCode?.trimmingCharacters(in: .whitespacesAndNewlines), !lang.isEmpty {
            voice["language_code"] = lang
        }
        if let gender = gender?.trimmingCharacters(in: .whitespacesAndNewlines), !gender.isEmpty {
            voice["gender"] = gender
        }
        let body: [String: Any] = ["store": true, "voice": voice]
        var request = URLRequest(url: endpoint, timeoutInterval: timeout)
        request.httpMethod = "POST"
        request.setValue(key, forHTTPHeaderField: "x-goog-api-key")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        return request
    }

    /// `POST /v1beta/voices` (Voice Remixing): modifies an existing prebuilt, library, or custom `base_voice`.
    public static func remixRequest(
        apiKey: String,
        baseVoice: String,
        instruction: String,
        displayName: String? = nil,
        model: String = GeminiTTSRequest.studioModel,
        timeout: TimeInterval = 45
    ) -> URLRequest? {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanBase = baseVoice.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanInstruction = instruction.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, !cleanBase.isEmpty, !cleanInstruction.isEmpty else { return nil }
        var voice: [String: Any] = [
            "model": model,
            "type": "prompted",
            "prompted": [
                "base_voice": cleanBase,
                "input": cleanInstruction,
            ],
        ]
        if let name = displayName?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
            voice["display_name"] = name
        }
        let body: [String: Any] = ["store": true, "voice": voice]
        var request = URLRequest(url: endpoint, timeoutInterval: timeout)
        request.httpMethod = "POST"
        request.setValue(key, forHTTPHeaderField: "x-goog-api-key")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        return request
    }

    /// `DELETE /v1beta/voices/{id}`: deletes a stored custom voice from the project's 200-voice quota.
    public static func deleteRequest(apiKey: String, voiceID: String, timeout: TimeInterval = 20) -> URLRequest? {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanID = voiceID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, cleanID.hasPrefix("voice_"), GeminiVoiceCatalog.isCustomVoiceID(cleanID) else { return nil }
        let url = endpoint.appendingPathComponent(cleanID)
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.httpMethod = "DELETE"
        request.setValue(key, forHTTPHeaderField: "x-goog-api-key")
        return request
    }

    public static func parseList(data: Data) -> ListResponse? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let items = (root["voices"] as? [[String: Any]]) ?? []
        let records = items.compactMap(parseVoiceObject)
        let nextToken = root["next_page_token"] as? String ?? root["nextPageToken"] as? String
        return ListResponse(voices: records, nextPageToken: nextToken)
    }

    public static func parseVoice(data: Data) -> VoiceRecord? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        if let nested = root["voice"] as? [String: Any] {
            return parseVoiceObject(nested)
        }
        return parseVoiceObject(root)
    }

    private static func parseVoiceObject(_ obj: [String: Any]) -> VoiceRecord? {
        guard let id = obj["id"] as? String, !id.isEmpty else { return nil }
        let display = (obj["display_name"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? id
        let prompted = obj["prompted"] as? [String: Any]
        var sampleWAV: Data?
        if let sample = obj["sample_audio"] as? [String: Any],
           let encoded = sample["data"] as? String {
            sampleWAV = Data(base64Encoded: encoded)
        }
        return VoiceRecord(
            id: id,
            displayName: display,
            sourceType: (obj["type"] as? String) ?? "prebuilt",
            description: (obj["description"] as? String) ?? "",
            languageCode: obj["language_code"] as? String,
            accent: obj["accent"] as? String,
            gender: obj["gender"] as? String,
            pitch: obj["pitch"] as? String,
            baseVoice: prompted?["base_voice"] as? String,
            promptInput: prompted?["input"] as? String,
            expireTime: obj["expire_time"] as? String,
            sampleAudioWAV: sampleWAV
        )
    }
}

/// Gemini 3.5 Transcribe (`gemini-3.5-transcribe`) request builder and response parser
/// over `POST /v1beta/interactions`.
///
/// Enforces Google's documented mutual-exclusivity rules:
/// - `smart` mode (disfluency cleanup + voice editing) cannot combine with `diarization_mode` or `timestamp_granularities`.
/// - `custom_vocabulary` cannot combine with `diarization_mode` or `timestamp_granularities`.
/// - `diarization_mode: "speaker"` always pairs with `timestamp_granularities: ["word"]` so speaker labels are emitted.
public enum GeminiTranscription {
    public static let provider = "Google Gemini"
    public static let model = "gemini-3.5-transcribe"
    public static let liveModel = "gemini-3.5-transcribe-live"
    public static let endpoint = URL(string: "https://generativelanguage.googleapis.com/v1beta/interactions")!
    public static let maxSourceTextBytes = 65_536

    public enum Mode: Equatable, Sendable {
        case smart(sourceText: String? = nil)
        case verbatim(diarize: Bool = false, wordTimestamps: Bool = false)
    }

    public struct DiarizedSegment: Equatable, Sendable {
        public var speaker: String
        public var text: String

        public init(speaker: String, text: String) {
            self.speaker = speaker
            self.text = text
        }
    }

    public static func body(
        wav: Data,
        language: String? = nil,
        vocabulary: [String] = [],
        mode: Mode = .smart(sourceText: nil)
    ) -> [String: Any] {
        var config: [String: Any] = [:]
        if let lang = language?.trimmingCharacters(in: .whitespacesAndNewlines),
           !lang.isEmpty,
           lang.caseInsensitiveCompare("automatic") != .orderedSame {
            config["language_codes"] = [lang]
        } else {
            config["language_codes"] = [] as [String]
        }

        let cleanVocab = vocabulary
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let cappedVocab = Array(cleanVocab.prefix(100))

        switch mode {
        case .smart(let sourceText):
            if let sourceText, !sourceText.isEmpty {
                let bounded = Self.boundedUTF8(sourceText, maxBytes: maxSourceTextBytes)
                config["mode"] = ["type": "smart", "source_text": bounded]
            } else {
                config["mode"] = "smart"
            }
            if !cappedVocab.isEmpty {
                config["custom_vocabulary"] = cappedVocab
            }

        case .verbatim(let diarize, let wordTimestamps):
            var modeObject: [String: Any] = ["type": "verbatim"]
            let needsTimestamps = wordTimestamps || diarize
            if diarize {
                modeObject["diarization_mode"] = "speaker"
            }
            if needsTimestamps {
                modeObject["timestamp_granularities"] = ["word"]
            }
            config["mode"] = modeObject
            if !needsTimestamps, !cappedVocab.isEmpty {
                config["custom_vocabulary"] = cappedVocab
            }
        }

        return [
            "model": model,
            "input": [[
                "type": "user_input",
                "content": [[
                    "type": "audio",
                    "mime_type": "audio/wav",
                    "data": wav.base64EncodedString(),
                ]],
            ]],
            "generation_config": [
                "transcription_config": config,
            ],
        ]
    }

    public static func makeRequest(
        wav: Data,
        apiKey: String,
        language: String? = nil,
        vocabulary: [String] = [],
        mode: Mode = .smart(sourceText: nil),
        timeout: TimeInterval = 45
    ) -> URLRequest? {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, !wav.isEmpty else { return nil }
        var request = URLRequest(url: endpoint, timeoutInterval: timeout)
        request.httpMethod = "POST"
        request.setValue(key, forHTTPHeaderField: "x-goog-api-key")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: body(wav: wav, language: language, vocabulary: vocabulary, mode: mode))
        return request
    }

    public static func parseText(data: Data, status: Int) throws -> String {
        switch status {
        case 200..<300:
            guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                throw CloudTranscriptionError.server(provider, "Unexpected answer.")
            }
            if let steps = root["steps"] as? [[String: Any]] {
                var fragments: [String] = []
                for step in steps where (step["type"] as? String) == "model_output" || step["type"] == nil {
                    for block in step["content"] as? [[String: Any]] ?? [] where block["type"] as? String == "text" {
                        if let text = block["text"] as? String, !text.isEmpty {
                            fragments.append(text)
                        }
                    }
                }
                return fragments.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if let outputText = root["output_text"] as? String {
                return outputText.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            throw CloudTranscriptionError.server(provider, "No transcript returned.")
        case 401, 403:
            throw CloudTranscriptionError.rejectedKey(provider)
        case 429:
            throw CloudTranscriptionError.quota(provider)
        default:
            let message = ((try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["error"] as? [String: Any])?["message"] as? String ?? "HTTP \(status)"
            throw CloudTranscriptionError.server(provider, CloudTranscriptionError.oneLine(message))
        }
    }

    /// Parses speaker-diarized `word_info` annotations from an Interactions API response,
    /// joining Latin words with spaces while keeping punctuation and CJK tokens tight.
    public static func parseDiarizedSegments(data: Data) -> [DiarizedSegment] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let steps = root["steps"] as? [[String: Any]] else { return [] }
        var segments: [DiarizedSegment] = []
        for step in steps where step["type"] as? String == "model_output" {
            for block in step["content"] as? [[String: Any]] ?? [] {
                for note in block["annotations"] as? [[String: Any]] ?? [] {
                    guard let word = (note["word"] as? String) ?? (note["text"] as? String), !word.isEmpty else { continue }
                    let speaker = (note["speaker"] as? String)
                        ?? (note["speaker_tag"] as? String)
                        ?? (note["speaker_tag"] as? Int).map { "Speaker \($0)" }
                        ?? "Speaker 1"
                    if let last = segments.last, last.speaker == speaker {
                        segments[segments.count - 1].text = joinToken(last.text, with: word)
                    } else {
                        segments.append(DiarizedSegment(speaker: speaker, text: word))
                    }
                }
            }
        }
        return segments
    }

    private static func joinToken(_ existing: String, with token: String) -> String {
        guard !existing.isEmpty else { return token }
        if let first = token.unicodeScalars.first {
            let tightPunct: Set<Unicode.Scalar> = [".", ",", "!", "?", ";", ":", ")", "]", "}", "'", "\u{2019}"]
            if tightPunct.contains(first) || isCJK(first) {
                return existing + token
            }
        }
        if let last = existing.unicodeScalars.last, isCJK(last) {
            return existing + token
        }
        return existing + " " + token
    }

    private static func isCJK(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x3000...0x30FF, 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xAC00...0xD7AF, 0xFF00...0xFFEF:
            return true
        default:
            return false
        }
    }

    private static func boundedUTF8(_ text: String, maxBytes: Int) -> String {
        if text.utf8.count <= maxBytes { return text }
        var bytes = 0
        var end = text.startIndex
        for idx in text.indices {
            let charBytes = String(text[idx]).utf8.count
            if bytes + charBytes > maxBytes { break }
            bytes += charBytes
            end = text.index(after: idx)
        }
        return String(text[..<end])
    }
}

/// Pure wire protocol for Google's Gemini 3.8 Live API (`BidiGenerateContent` WebSocket):
/// real-time bidirectional 16 kHz audio/vision input and 24 kHz native audio output with barge-in.
public enum GeminiLiveProtocol {
    public enum Model: String, CaseIterable, Identifiable, Codable, Sendable {
        case live4 = "gemini-4-live"
        case live = "gemini-3.8-live"
        case liveExtendedThinking = "gemini-3.8-live-extended-thinking"

        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .live4: "Gemini 4 Live"
            case .live: "Gemini 3.8 Live"
            case .liveExtendedThinking: "Gemini 3.8 Live Extended Thinking"
            }
        }

        public var detail: String {
            switch self {
            case .live4: "Fastest native audio, 1 fps live screen vision, and non-blocking desktop actions."
            case .live: "Sub-second native speech-to-speech with barge-in and vision."
            case .liveExtendedThinking: "Adds deeper background reasoning during live voice turns."
            }
        }
    }

    public static let endpoint = URL(
        string: "wss://generativelanguage.googleapis.com/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContent"
    )!

    public enum ServerEvent: Equatable, Sendable {
        case setupComplete
        case audioPCM24k(Data)
        case inputTranscript(text: String, isFinal: Bool)
        case outputTranscript(text: String, isFinal: Bool)
        case interrupted
        case turnComplete
        case toolCall(id: String, name: String, argsJSON: String)
        case goAway(timeLeft: String?)
        case error(String)
        case unknown
    }

    /// WebSocket URLRequest passing the API key in the `x-goog-api-key` header (never in the URL query).
    public static func webSocketRequest(apiKey: String, timeout: TimeInterval = 30) -> URLRequest? {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return nil }
        var request = URLRequest(url: endpoint, timeoutInterval: timeout)
        request.setValue(key, forHTTPHeaderField: "x-goog-api-key")
        return request
    }

    public static func setupJSON(
        model: Model = .live,
        voiceName: String = GeminiVoiceCatalog.defaultVoice,
        systemInstruction: String? = nil,
        transcribeAudio: Bool = true,
        tools: [[String: Any]]? = nil,
        silenceDurationMs: Int? = nil,
        resumptionHandle: String? = nil,
        slidingWindowCompression: Bool = false
    ) -> String {
        var generationConfig: [String: Any] = [
            "responseModalities": ["AUDIO"],
            "speechConfig": [
                "voiceConfig": [
                    "prebuiltVoiceConfig": ["voiceName": voiceName],
                ],
            ],
        ]
        if model == .liveExtendedThinking {
            generationConfig["thinkingConfig"] = ["includeThoughts": false]
        }
        var setup: [String: Any] = [
            "model": "models/\(model.rawValue)",
            "generationConfig": generationConfig,
        ]
        if let systemInstruction = systemInstruction?.trimmingCharacters(in: .whitespacesAndNewlines),
           !systemInstruction.isEmpty {
            setup["systemInstruction"] = [
                "parts": [["text": systemInstruction]],
            ]
        }
        if transcribeAudio {
            setup["inputAudioTranscription"] = [:] as [String: Any]
            setup["outputAudioTranscription"] = [:] as [String: Any]
        }
        if let silenceDurationMs, silenceDurationMs > 0 {
            setup["realtimeInputConfig"] = [
                "automaticActivityDetection": ["silenceDurationMs": silenceDurationMs],
            ]
        }
        if slidingWindowCompression {
            setup["contextWindowCompression"] = ["slidingWindow": [:] as [String: Any]]
        }
        if let resumptionHandle, !resumptionHandle.isEmpty {
            setup["sessionResumption"] = ["handle": resumptionHandle]
        }
        if let tools, !tools.isEmpty {
            setup["tools"] = tools
        }
        return encodeJSON(["setup": setup])
    }

    public static func audioChunkJSON(pcm16k: Data) -> String {
        encodeJSON([
            "realtimeInput": [
                "audio": [
                    "mimeType": "audio/pcm;rate=16000",
                    "data": pcm16k.base64EncodedString(),
                ],
            ],
        ])
    }

    /// Tells the server the microphone stream ended, so its voice detection closes the turn it was hearing.
    public static func audioStreamEndJSON() -> String {
        encodeJSON(["realtimeInput": ["audioStreamEnd": true]])
    }

    public static func imageFrameJSON(jpeg: Data) -> String {
        encodeJSON([
            "realtimeInput": [
                "video": [
                    "mimeType": "image/jpeg",
                    "data": jpeg.base64EncodedString(),
                ],
            ],
        ])
    }

    public static func clientTextJSON(_ text: String, endOfTurn: Bool = true) -> String {
        encodeJSON([
            "clientContent": [
                "turns": [[
                    "role": "user",
                    "parts": [["text": text]],
                ]],
                "turnComplete": endOfTurn,
            ],
        ])
    }

    /// Delivers a typed prompt and exact screen frame together in one ordered user turn.
    public static func clientTextWithImageJSON(_ text: String, jpeg: Data, endOfTurn: Bool = true) -> String {
        var parts: [[String: Any]] = []
        if !jpeg.isEmpty {
            parts.append([
                "inlineData": [
                    "mimeType": "image/jpeg",
                    "data": jpeg.base64EncodedString(),
                ],
            ])
        }
        parts.append(["text": text])
        return encodeJSON([
            "clientContent": [
                "turns": [[
                    "role": "user",
                    "parts": parts,
                ]],
                "turnComplete": endOfTurn,
            ],
        ])
    }

    /// Sends a tool result back to Gemini Live, optionally attaching the fresh post-action JPEG inline
    /// so the model never evaluates an outdated frame.
    public static func toolResponseJSON(
        id: String,
        name: String,
        output: String,
        inlineJPEG: Data? = nil,
        silent: Bool = false
    ) -> String {
        var responseEntry: [String: Any] = [
            "id": id,
            "name": name,
            "response": ["output": output],
        ]
        if silent {
            responseEntry["scheduling"] = "SILENT"
        } else if let inlineJPEG, !inlineJPEG.isEmpty {
            responseEntry["parts"] = [[
                "inlineData": [
                    "mimeType": "image/jpeg",
                    "data": inlineJPEG.base64EncodedString(),
                ],
            ]]
        }
        return encodeJSON([
            "toolResponse": [
                "functionResponses": [responseEntry],
            ],
        ])
    }

    public static func parseServerEvents(_ rawMessage: String) -> [ServerEvent] {
        guard let root = try? JSONSerialization.jsonObject(with: Data(rawMessage.utf8)) as? [String: Any] else {
            return [.unknown]
        }
        var events: [ServerEvent] = []
        if let err = root["error"] as? [String: Any] {
            events.append(.error((err["message"] as? String) ?? "Live session error"))
            return events
        }
        if root["setupComplete"] != nil {
            events.append(.setupComplete)
        }
        if let goAway = root["goAway"] as? [String: Any] {
            events.append(.goAway(timeLeft: goAway["timeLeft"] as? String))
        }
        if let toolCall = root["toolCall"] as? [String: Any],
           let calls = toolCall["functionCalls"] as? [[String: Any]] {
            for call in calls {
                let id = (call["id"] as? String) ?? ""
                let name = (call["name"] as? String) ?? ""
                let rawArgs = call["args"]
                let validArgs: Any = (rawArgs != nil && JSONSerialization.isValidJSONObject(rawArgs!)) ? rawArgs! : ([String: Any]())
                let argsData = (try? JSONSerialization.data(withJSONObject: validArgs, options: [.sortedKeys])) ?? Data("{}".utf8)
                events.append(.toolCall(id: id, name: name, argsJSON: String(decoding: argsData, as: UTF8.self)))
            }
        }
        if let serverContent = root["serverContent"] as? [String: Any] {
            if serverContent["interrupted"] as? Bool == true {
                events.append(.interrupted)
            }
            if let inputObj = serverContent["inputTranscription"] as? [String: Any],
               let inputT = inputObj["text"] as? String, !inputT.isEmpty {
                events.append(.inputTranscript(text: inputT, isFinal: inputObj["finished"] as? Bool ?? false))
            }
            var sawOutputTranscription = false
            if let outputObj = serverContent["outputTranscription"] as? [String: Any],
               let outputT = outputObj["text"] as? String, !outputT.isEmpty {
                sawOutputTranscription = true
                events.append(.outputTranscript(text: outputT, isFinal: outputObj["finished"] as? Bool ?? false))
            }
            if let modelTurn = serverContent["modelTurn"] as? [String: Any],
               let parts = modelTurn["parts"] as? [[String: Any]] {
                for part in parts {
                    if let inline = part["inlineData"] as? [String: Any],
                       let mime = inline["mimeType"] as? String,
                       mime.lowercased().hasPrefix("audio/"),
                       let encoded = inline["data"] as? String,
                       let pcm = Data(base64Encoded: encoded), !pcm.isEmpty {
                        events.append(.audioPCM24k(pcm))
                    } else if !sawOutputTranscription, let text = part["text"] as? String, !text.isEmpty {
                        events.append(.outputTranscript(text: text, isFinal: false))
                    }
                }
            }
            if serverContent["turnComplete"] as? Bool == true {
                events.append(.turnComplete)
            }
        }
        return events.isEmpty ? [.unknown] : events
    }

    private static func encodeJSON(_ object: [String: Any]) -> String {
        let data = (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes])) ?? Data()
        return String(decoding: data, as: UTF8.self)
    }
}
