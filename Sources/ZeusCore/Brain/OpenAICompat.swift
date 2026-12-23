import Foundation

/// Server-sent events from an OpenAI-compatible chat completion (`stream: true`).
public enum OpenAICompat {
    public enum Piece: Equatable, Sendable {
        case delta(String)
        case done
        case failure(String)
    }

    /// One chunk, which may hold several lines and a partial event is not assumed: callers pass complete lines.
    public static func parse(chunk: String) -> [Piece] {
        var pieces: [Piece] = []
        for raw in chunk.split(separator: "\n", omittingEmptySubsequences: true) {
            let line = OpenAICompatLineBox.trimmedLine(String(raw))
            if line.isEmpty || line.hasPrefix(":") { continue }
            if !line.hasPrefix("data:") {
                if let message = errorMessage(in: line) { pieces.append(.failure(message)) }
                continue
            }
            let payload = OpenAICompatLineBox.trimmedLine(String(line.dropFirst(5)))
            if payload == "[DONE]" {
                pieces.append(.done)
                continue
            }
            guard let data = payload.data(using: .utf8),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
            if let message = errorMessage(json: json) {
                pieces.append(.failure(message))
                continue
            }
            if let choices = json["choices"] as? [[String: Any]],
               let delta = choices.first?["delta"] as? [String: Any],
               let content = delta["content"] as? String, !content.isEmpty {
                pieces.append(.delta(content))
            }
        }
        return pieces
    }

    /// True when this line says the whole answer arrived: the `[DONE]` marker, or a `finish_reason` from a server
    /// that sends no marker. A connection that closes without either has cut the answer off.
    public static func marksEnd(_ line: String) -> Bool {
        if parse(chunk: line).contains(.done) { return true }
        let trimmed = OpenAICompatLineBox.trimmedLine(line)
        guard trimmed.hasPrefix("data:"),
              let data = OpenAICompatLineBox.trimmedLine(String(trimmed.dropFirst(5))).data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = json["choices"] as? [[String: Any]],
              let reason = choices.first?["finish_reason"] as? String else { return false }
        return !reason.isEmpty
    }

    public static func body(model: String, prompt: String, system: String? = nil, keepAlive: String? = nil, maxTokens: Int = 512) -> [String: Any] {
        var messages: [[String: Any]] = []
        if let system, !system.isEmpty { messages.append(["role": "system", "content": system]) }
        messages.append(["role": "user", "content": prompt])
        return body(model: model, messages: messages, keepAlive: keepAlive, maxTokens: maxTokens)
    }

    public static func body(model: String, messages: [[String: Any]], keepAlive: String? = nil, maxTokens: Int = 512) -> [String: Any] {
        var body: [String: Any] = ["model": model, "messages": messages, "stream": true, "max_tokens": maxTokens]
        if let keepAlive { body["keep_alive"] = keepAlive }
        return body
    }

    /// Builds OpenAI-compatible chat messages including system prompt, recent (user, assistant) history,
    /// user text, and optional JPEG payloads.
    public static func messages(
        system: String?,
        history: [(user: String, assistant: String)],
        userText: String,
        jpegImages: [Data]
    ) -> [[String: Any]] {
        var result: [[String: Any]] = []
        if let system, !system.isEmpty {
            result.append(["role": "system", "content": system])
        }
        for exchange in history {
            result.append(["role": "user", "content": exchange.user])
            result.append(["role": "assistant", "content": exchange.assistant])
        }
        result.append(["role": "user", "content": userContent(text: userText, jpegImages: jpegImages)])
        return result
    }

    /// Plain string when text-only; multimodal `text` + `image_url` blocks when JPEG payloads are attached.
    public static func userContent(text: String, jpegImages: [Data]) -> Any {
        guard !jpegImages.isEmpty else { return text }
        var blocks: [[String: Any]] = [["type": "text", "text": text]]
        for jpeg in jpegImages {
            blocks.append([
                "type": "image_url",
                "image_url": [
                    "url": "data:image/jpeg;base64,\(jpeg.base64EncodedString())",
                    "detail": "high",
                ],
            ])
        }
        return blocks
    }

    private static func errorMessage(in line: String) -> String? {
        guard let data = line.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return errorMessage(json: json)
    }

    private static func errorMessage(json: [String: Any]) -> String? {
        if let error = json["error"] as? [String: Any], let message = error["message"] as? String, !message.isEmpty {
            return message
        }
        if let message = json["error"] as? String, !message.isEmpty { return message }
        return nil
    }
}
