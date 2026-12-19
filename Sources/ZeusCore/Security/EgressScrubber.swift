import Foundation

// Translated from OpenUltron (Apache 2.0) server/ultron_safety.py `redact()` and modified for Zeus:
// it returns the number of hidden items, never the values, and replaces each with one stable marker.

/// Hides secrets in text before it goes to a cloud model, a log or a bug report.
public enum EgressScrubber {
    /// The one replacement text. It matches none of the patterns, so scrubbing twice changes nothing more.
    public static let marker = "[hidden secret]"

    /// What replaces a chat message that could not be scrubbed.
    public static let withheld = "[message withheld: it could not be checked for secrets]"

    /// The text with every secret replaced by `marker`, and how many were hidden.
    public static func scrub(_ text: String, skipLongHex: Bool = false) -> (text: String, hiddenCount: Int) {
        let spans = SecretPatterns.spans(in: text, skipLongHex: skipLongHex)
        guard !spans.isEmpty else { return (text, 0) }
        let result = NSMutableString(string: text)
        for span in spans.reversed() {
            result.replaceCharacters(in: span.range, with: marker)
        }
        return (result as String, spans.count)
    }

    /// The scrubbed text only, for callers that report nothing.
    public static func scrubbed(_ text: String) -> String { scrub(text).text }

    /// Scrubs one outgoing text and notes the hidden count with the privacy ledger (a number, never a value).
    /// For payload builders that have no request object, such as a live voice session's tool result.
    public static func outbound(_ text: String) -> String {
        let result = scrub(text)
        if result.hiddenCount > 0 { EgressLedger.shared.record(hidden: result.hiddenCount) }
        return result.text
    }

    /// `outbound` for an optional text.
    public static func outbound(_ text: String?) -> String? { text.map { outbound($0) } }

    /// Scrubs every string inside a JSON-shaped value (chat messages, tool-call arguments, tool results).
    /// Keys are kept and numbers, booleans and null are unchanged. A value of any other type is turned into
    /// text and scrubbed, so nothing unknown passes through unchecked. Only a base64 `data:` payload (an inline
    /// image) is skipped, and only when the whole string is that payload.
    private static let protocolKeys: Set<String> = ["id", "tool_call_id", "call_id", "role", "type"]

    public static func scrubJSON(_ value: Any) -> (value: Any, hiddenCount: Int) {
        switch value {
        case let text as String:
            if isBase64DataURL(text) { return (text, 0) }
            let result = scrub(text)
            return (result.text, result.hiddenCount)
        case let array as [Any]:
            var hidden = 0
            let cleaned = array.map { item -> Any in
                let result = scrubJSON(item)
                hidden += result.hiddenCount
                return result.value
            }
            return (cleaned, hidden)
        case let dictionary as [String: Any]:
            var hidden = 0
            var cleaned: [String: Any] = [:]
            for (key, item) in dictionary {
                // Protocol ids (tool-call ids, role, type) are still scrubbed, except for the long-hex rule: a 32-hex
                // tool-call id is an identifier the provider must get back unchanged, not a credential.
                if protocolKeys.contains(key), let text = item as? String {
                    let result = scrub(text, skipLongHex: true)
                    hidden += result.hiddenCount
                    cleaned[key] = result.text
                    continue
                }
                let result = scrubJSON(item)
                hidden += result.hiddenCount
                cleaned[key] = result.value
            }
            return (cleaned, hidden)
        case is NSNumber, is NSNull:
            return (value, 0)
        default:
            let result = scrub(String(describing: value))
            return (result.text, result.hiddenCount)
        }
    }

    /// Chat messages ready for a model gateway. A message that does not come back as a dictionary is replaced by a
    /// placeholder: the scrubber fails closed, never open.
    public static func scrubChatMessages(_ messages: [[String: Any]]) -> (messages: [[String: Any]], hiddenCount: Int) {
        var hidden = 0
        let cleaned = messages.map { message -> [String: Any] in
            let result = scrubJSON(message)
            hidden += result.hiddenCount
            return (result.value as? [String: Any]) ?? ["role": "user", "content": withheld]
        }
        return (cleaned, hidden)
    }

    /// `data:<type>;base64,<payload>` and nothing else: the payload is not text, and scanning megabytes of it
    /// would cost time for nothing. Anything after the payload, or a different shape, is scanned.
    static func isBase64DataURL(_ text: String) -> Bool {
        guard text.hasPrefix("data:"),
              let header = text.range(of: #"^data:[\w/+.\-]+;base64,"#, options: .regularExpression) else { return false }
        return text[header.upperBound...].utf8.allSatisfy { byte in
            (65...90).contains(byte) || (97...122).contains(byte) || (48...57).contains(byte)
                || byte == 43 || byte == 47 || byte == 61 || byte == 10 || byte == 13 || byte == 32
        }
    }
}
