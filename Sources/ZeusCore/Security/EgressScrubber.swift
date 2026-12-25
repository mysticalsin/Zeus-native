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

    /// Scrubs every string and key inside a JSON-shaped value (chat messages, tool-call arguments, tool results).
    /// Numbers, booleans and null are unchanged; a value of any other type is turned into text and scrubbed, so
    /// nothing unknown passes through unchecked. Dictionary keys that carry secrets are scrubbed, and values under
    /// secret-named keys (`"password"`, `"client_secret"`, ...) are hidden even when they look like ordinary words.
    /// Only a verified binary raster image `data:image/...;base64,...` payload is skipped.
    private static let protocolKeys: Set<String> = ["id", "tool_call_id", "call_id", "role", "type"]
    private static let protocolRoles: Set<String> = ["system", "user", "assistant", "tool", "developer", "function"]
    private static let protocolTypes: Set<String> = ["function", "tool_use", "tool_result", "function_call", "function_call_output"]

    private static func isProtocolFrame(_ dictionary: [String: Any]) -> Bool {
        if let role = dictionary["role"] as? String, protocolRoles.contains(role.lowercased()) { return true }
        if dictionary["tool_calls"] != nil || dictionary["function"] != nil { return true }
        if dictionary["tool_call_id"] != nil || dictionary["call_id"] != nil { return true }
        if let type = dictionary["type"] as? String, protocolTypes.contains(type.lowercased()) { return true }
        return false
    }

    private enum DataURLCheck {
        case safeBinaryImage
        case secretInEncodedPayload
        case notSafeDataURL
    }

    public static func scrubJSON(_ value: Any) -> (value: Any, hiddenCount: Int) {
        switch value {
        case let text as String:
            switch classifyBase64DataURL(text) {
            case .safeBinaryImage:
                return (text, 0)
            case .secretInEncodedPayload:
                return (marker, 1)
            case .notSafeDataURL:
                let result = scrub(text)
                return (result.text, result.hiddenCount)
            }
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
            let protocolFrame = isProtocolFrame(dictionary)
            for key in dictionary.keys.sorted() {
                guard let item = dictionary[key] else { continue }
                let keyResult = scrub(key)
                hidden += keyResult.hiddenCount
                var outputKey = keyResult.text
                if cleaned[outputKey] != nil {
                    var suffix = 2
                    while cleaned["\(outputKey)#\(suffix)"] != nil { suffix += 1 }
                    outputKey = "\(outputKey)#\(suffix)"
                }

                // Protocol ids (tool-call ids, role, type) inside an actual chat/tool-call frame are still
                // scrubbed, except for the long-hex rule so provider tool-call ids round-trip unchanged.
                if protocolFrame, protocolKeys.contains(key), let text = item as? String {
                    let result = scrub(text, skipLongHex: true)
                    hidden += result.hiddenCount
                    cleaned[outputKey] = result.text
                    continue
                }
                // A JSON field whose key explicitly names a secret hides any non-empty string value, closing
                // structural bypasses like `{"password": "plain words without digits"}`.
                if SecretPatterns.isSecretFieldName(key), let text = item as? String {
                    if text.isEmpty || text == marker || text == "[redacted]" {
                        cleaned[outputKey] = text
                    } else {
                        hidden += 1
                        cleaned[outputKey] = marker
                    }
                    continue
                }
                let result = scrubJSON(item)
                hidden += result.hiddenCount
                cleaned[outputKey] = result.value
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

    private static let rasterImageDataURLHeader = try! NSRegularExpression(
        pattern: #"^data:image/(?:png|jpeg|jpg|webp|gif);base64,"#,
        options: [.caseInsensitive]
    )
    private static let genericBase64DataURLHeader = try! NSRegularExpression(
        pattern: #"^data:[\w/+.\-]+;base64,"#,
        options: [.caseInsensitive]
    )

    private static func isStrictBase64(_ slice: Substring) -> (valid: Bool, stripped: String) {
        var cleaned = ""
        cleaned.reserveCapacity(slice.count)
        var seenPadding = false
        var paddingCount = 0
        for byte in slice.utf8 {
            if byte == 10 || byte == 13 { continue }
            if byte == 61 { // '='
                seenPadding = true
                paddingCount += 1
                if paddingCount > 2 { return (false, "") }
                cleaned.append("=")
                continue
            }
            if seenPadding { return (false, "") }
            let isBase64Char = (65...90).contains(byte) || (97...122).contains(byte)
                || (48...57).contains(byte) || byte == 43 || byte == 47
            guard isBase64Char else { return (false, "") }
            cleaned.unicodeScalars.append(Unicode.Scalar(byte))
        }
        guard cleaned.count >= 4, cleaned.count % 4 == 0 else { return (false, "") }
        return (true, cleaned)
    }

    /// Checks whether a base64 payload decodes to printable text containing a secret (e.g. a base64-encoded API
    /// key disguised inside a `data:image/png;base64,...` or `data:text/plain;base64,...` URL). Real binary images
    /// (PNG, JPEG, WebP, GIF) and NUL-padded fixtures fail the printable-text check in O(1) on the first 4 KB.
    private static func decodedPrefixContainsSecret(_ base64: String) -> Bool {
        let prefixLen = min(base64.count, 4096)
        let aligned = (prefixLen / 4) * 4
        guard aligned >= 4 else { return false }
        let sample = String(base64.prefix(aligned))
        guard let decoded = Data(base64Encoded: sample), !decoded.isEmpty else { return false }
        if decoded.contains(0) { return false }
        guard let text = String(data: decoded, encoding: .utf8) else { return false }
        var printable = 0
        var total = 0
        for scalar in text.unicodeScalars {
            total += 1
            if scalar.value >= 0x20 || scalar == "\n" || scalar == "\r" || scalar == "\t" {
                printable += 1
            }
        }
        guard total > 0, printable * 100 >= total * 85 else { return false }
        return !SecretPatterns.spans(in: text).isEmpty
    }

    private static func classifyBase64DataURL(_ text: String) -> DataURLCheck {
        guard text.prefix(5).lowercased() == "data:" else { return .notSafeDataURL }
        let ns = text as NSString
        let full = NSRange(location: 0, length: ns.length)
        let isRasterImage = rasterImageDataURLHeader.firstMatch(in: text, options: [], range: full) != nil
        guard let headerMatch = genericBase64DataURLHeader.firstMatch(in: text, options: [], range: full),
              let headerRange = Range(headerMatch.range, in: text) else {
            return .notSafeDataURL
        }
        let payload = text[headerRange.upperBound...]
        let check = isStrictBase64(payload)
        guard check.valid else { return .notSafeDataURL }
        if check.stripped.count <= 512, !SecretPatterns.spans(in: check.stripped).isEmpty {
            return .notSafeDataURL
        }
        if decodedPrefixContainsSecret(check.stripped) {
            return .secretInEncodedPayload
        }
        return isRasterImage ? .safeBinaryImage : .notSafeDataURL
    }

    /// True only for a strict raster-image `data:image/<fmt>;base64,<payload>` URL whose payload is valid RFC 4648
    /// base64 with no plaintext or decoded secrets.
    static func isBase64DataURL(_ text: String) -> Bool {
        classifyBase64DataURL(text) == .safeBinaryImage
    }
}
