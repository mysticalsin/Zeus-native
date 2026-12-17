import Foundation

// Translated from OpenUltron (Apache 2.0) server/ultron_safety.py `redact()` and modified for Zeus:
// it returns the number of hidden items, never the values, and replaces each with one stable marker.

/// Hides secrets in text before it goes to a cloud model, a log or a bug report.
public enum EgressScrubber {
    /// The one replacement text. It matches none of the patterns, so scrubbing twice changes nothing more.
    public static let marker = "[hidden secret]"

    /// The text with every secret replaced by `marker`, and how many were hidden.
    public static func scrub(_ text: String) -> (text: String, hiddenCount: Int) {
        let spans = SecretPatterns.spans(in: text)
        guard !spans.isEmpty else { return (text, 0) }
        let result = NSMutableString(string: text)
        for span in spans.reversed() {
            result.replaceCharacters(in: span.range, with: marker)
        }
        return (result as String, spans.count)
    }

    /// The scrubbed text only, for callers that report nothing.
    public static func scrubbed(_ text: String) -> String { scrub(text).text }

    /// Scrubs every string inside a JSON-shaped value (chat messages, tool-call arguments, tool results).
    /// Keys are kept, non-strings are unchanged, and inline `data:` payloads (images) are skipped.
    public static func scrubJSON(_ value: Any) -> (value: Any, hiddenCount: Int) {
        switch value {
        case let text as String:
            if text.hasPrefix("data:") { return (text, 0) }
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
                let result = scrubJSON(item)
                hidden += result.hiddenCount
                cleaned[key] = result.value
            }
            return (cleaned, hidden)
        default:
            return (value, 0)
        }
    }
}
