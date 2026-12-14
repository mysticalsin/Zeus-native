import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Cohere Transcribe 2 API wire contract (`POST https://api.cohere.com/v2/audio/transcriptions`).
///
/// Supports `cohere-transcribe-2.0` (2B, highest open-weight accuracy) and `cohere-transcribe-2.0-nano`
/// (450M, lowest latency) across 14 languages with automatic language detection (`language=auto`)
/// and clean disfluency removal (`transcript_mode=clean`).
public enum CohereTranscription {
    public static let provider = "Cohere"
    public static let endpoint = URL(string: "https://api.cohere.com/v2/audio/transcriptions")!
    public static let model2 = "cohere-transcribe-2.0"
    public static let model2Nano = "cohere-transcribe-2.0-nano"
    public static let maxFileBytes = 25_000_000

    /// The 14 ISO-639-1 languages supported natively by Cohere Transcribe 2 and 2 Nano.
    public static let supportedLanguages: Set<String> = [
        "en", "fr", "de", "it", "es", "pt", "el", "nl", "pl", "zh", "ja", "ko", "vi", "ar",
    ]

    public enum TranscriptMode: String, Sendable {
        case clean
        case verbatim
    }

    /// Maps an optional Zeus BCP-47 language code to Cohere's required `language` form field (`auto` or ISO-639-1).
    public static func resolvedLanguage(_ language: String?) -> String {
        guard let code = DictationLanguage.engineLanguageCode(for: language)?.lowercased(),
              supportedLanguages.contains(code) else {
            return "auto"
        }
        return code
    }

    /// Builds a single pre-sized multipart/form-data POST request for Cohere Audio Transcriptions v2.
    public static func request(
        wav: Data,
        apiKey: String,
        model: String = model2,
        language: String? = nil,
        transcriptMode: TranscriptMode = .clean,
        boundary: String = "zeus-cohere-\(UUID().uuidString)"
    ) -> URLRequest {
        var request = URLRequest(url: endpoint, timeoutInterval: 30)
        request.httpMethod = "POST"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        var body = Data(capacity: wav.count + 512)
        func field(_ name: String, _ value: String) {
            body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n".utf8))
        }
        field("model", model)
        field("language", resolvedLanguage(language))
        field("transcript_mode", transcriptMode.rawValue)
        body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"speech.wav\"\r\nContent-Type: audio/wav\r\n\r\n".utf8))
        body.append(wav)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))
        request.httpBody = body
        return request
    }

    private struct Success: Decodable {
        let text: String
    }

    private struct Failure: Decodable {
        let message: String?
        let error: String?
    }

    public static func parse(data: Data, status: Int) throws -> String {
        switch status {
        case 200..<300:
            guard let success = try? JSONDecoder().decode(Success.self, from: data) else {
                throw CloudTranscriptionError.server(provider, "Unexpected answer.")
            }
            return success.text.trimmingCharacters(in: .whitespacesAndNewlines)
        case 401, 403:
            throw CloudTranscriptionError.rejectedKey(provider)
        case 429:
            throw CloudTranscriptionError.quota(provider)
        default:
            let decoded = try? JSONDecoder().decode(Failure.self, from: data)
            let message = decoded?.message ?? decoded?.error ?? "HTTP \(status)"
            throw CloudTranscriptionError.server(provider, CloudTranscriptionError.oneLine(message))
        }
    }
}
