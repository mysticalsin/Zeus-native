import Foundation

// Translated from OpenUltron (Apache 2.0) server/ultron_safety.py and security/credential_stripper.py,
// and modified for Zeus: Swift, more provider key formats, a Luhn check shared with SensitiveInfoScanner,
// issuer-prefix gating for card numbers, and span merging so every secret counts once.

/// What kind of secret a span is. Never carries the value.
public enum SecretKind: String, Sendable, CaseIterable {
    case apiKey, token, privateKey, labelledSecret, oneTimeCode, cardNumber
}

/// One hidden span: its kind and its UTF-16 range in the scanned text.
public struct SecretSpan: Equatable, Sendable {
    public let kind: SecretKind
    public let range: NSRange
}

/// The shapes of things that must never leave the Mac: provider keys and tokens, labelled passwords and PINs,
/// one-time codes next to the words that name them, and Luhn-valid card numbers.
public enum SecretPatterns {
    private struct Rule: @unchecked Sendable {
        let kind: SecretKind
        let regex: NSRegularExpression
        /// Capture group that holds the secret; 0 is the whole match.
        let group: Int
        let accepts: (@Sendable (String) -> Bool)?
    }

    private static func rule(_ kind: SecretKind, _ pattern: String, group: Int = 0, insensitive: Bool = false,
                             accepts: (@Sendable (String) -> Bool)? = nil) -> Rule {
        do {
            let options: NSRegularExpression.Options = insensitive ? [.caseInsensitive] : []
            return Rule(kind: kind, regex: try NSRegularExpression(pattern: pattern, options: options), group: group, accepts: accepts)
        } catch {
            preconditionFailure("Invalid secret pattern \(pattern): \(error)")
        }
    }

    // Marker texts a second pass must not treat as a value.
    private static let notAMarker = #"(?!\[hidden secret\]|\[redacted\])"#

    private static let labels = #"(?:password|passcode|passwd|pwd|passphrase|(?:client[ _-]?)?secret|api[ _-]?key|apikey|(?:access|auth|refresh)[ _-]?token|private[ _-]?key)"#
    private static let otpWords = #"(?:otp|one[- ]time[ -](?:code|password|passcode|pin)|verification[ -]code|security[ -]code|login[ -]code|sign[- ]?in[ -]code|auth(?:entication)?[ -]code|confirmation[ -]code|2fa[ -]code|mfa[ -]code|authenticator[ -]code|passcode)"#
    private static let otpDigits = #"(\d(?:[ -]?\d){3,7})"#
    private static let value = #""[^"\n]{1,200}"|'[^'\n]{1,200}'"#

    private static let rules: [Rule] = [
        // Provider keys and tokens, in each provider's documented format.
        rule(.apiKey, #"\bsk-(?:ant-|proj-)?[A-Za-z0-9_\-]{20,}"#),
        rule(.apiKey, #"\b(?:sk|rk)_(?:live|test)_[A-Za-z0-9]{16,}"#),
        rule(.apiKey, #"\bAIza[0-9A-Za-z_\-]{35}"#),
        rule(.apiKey, #"\b(?:AKIA|ASIA)[0-9A-Z]{16}\b"#),
        rule(.token, #"\bgh[pousr]_[A-Za-z0-9]{30,}"#),
        rule(.token, #"\bgithub_pat_[A-Za-z0-9_]{22,}"#),
        rule(.token, #"\bxox[abeprs]-[A-Za-z0-9\-]{10,}"#),
        rule(.token, #"\bhf_[A-Za-z0-9]{30,}"#),
        rule(.token, #"\beyJ[A-Za-z0-9_\-]{8,}\.[A-Za-z0-9_\-]{8,}\.[A-Za-z0-9_\-]{4,}"#),
        rule(.token, #"\bbearer[ \t]+([A-Za-z0-9._~+/=\-]{20,})"#, group: 1, insensitive: true),
        rule(.privateKey, #"-----BEGIN [A-Z ]*PRIVATE KEY-----[\s\S]*?(?:-----END [A-Z ]*PRIVATE KEY-----|\z)"#),
        // Labelled values: "password: x", "api key = x", and "the password is x2" (a value with a digit).
        rule(.labelledSecret, #"\b"# + labels + #"\b["']?[ \t]*[:=][ \t]*"# + notAMarker + "(" + value + #"|[^\s"',;]+)"#, group: 1, insensitive: true),
        rule(.labelledSecret, #"\b"# + labels + #"\b[ \t]+is[ \t]+"# + notAMarker + "(" + value + #"|[^\s"',;]*\d[^\s"',;]*)"#, group: 1, insensitive: true),
        rule(.labelledSecret, #"\b(?:pin|cvv2?|cvc2?)\b[ \t]*(?:[:=]|is)?[ \t]*(\d{3,8})\b"#, group: 1, insensitive: true),
        // One-time codes: the digits after the naming words, or before them ("482913 is your security code").
        rule(.oneTimeCode, #"\b"# + otpWords + #"\b[^\d\n]{0,30}?(?<!\d)"# + otpDigits + #"(?!\d|[-/.:]\d)"#, group: 1, insensitive: true),
        rule(.oneTimeCode, #"(?<![\d.])"# + otpDigits + #"(?!\d|[-/.:]\d)(?=[ \t]+(?:(?:is|was)[ \t]+)?(?:(?:your|the|my)[ \t]+)?"# + otpWords + #"\b)"#, group: 1, insensitive: true),
        // Card numbers: whole candidates only (contiguous, grouped 4-4-4-4, or 4-6-5), a known issuer prefix, then Luhn.
        rule(.cardNumber, #"(?<!\d)(?:\d{13,19}|\d{4}(?:[ \-]\d{4}){2,3}(?:[ \-]\d{1,3})?|\d{4}[ \-]\d{6}[ \-]\d{5})(?!\d)"#, accepts: isCardNumber),
    ]

    /// 13 to 19 digits, an issuer-style first digit (so a millisecond timestamp is not a card), and a valid Luhn sum.
    static func isCardNumber(_ candidate: String) -> Bool {
        let digits = String(String.UnicodeScalarView(candidate.unicodeScalars.filter { (48...57).contains($0.value) }))
        guard (13...19).contains(digits.count), let first = digits.first, "3456".contains(first) || digits.hasPrefix("2") else { return false }
        if digits.hasPrefix("2") {
            guard let prefix = Int(digits.prefix(4)), (2221...2720).contains(prefix) else { return false }
        }
        return SensitiveInfoScanner.isLuhnValid(digits)
    }

    /// Every secret in the text, sorted, with overlapping spans merged so each secret counts once.
    public static func spans(in text: String) -> [SecretSpan] {
        guard !text.isEmpty else { return [] }
        let ns = text as NSString
        let whole = NSRange(location: 0, length: ns.length)
        var found: [SecretSpan] = []
        for rule in rules {
            for match in rule.regex.matches(in: text, options: [], range: whole) {
                let range = match.range(at: rule.group)
                guard range.location != NSNotFound, range.length > 0 else { continue }
                if let accepts = rule.accepts, !accepts(ns.substring(with: range)) { continue }
                found.append(SecretSpan(kind: rule.kind, range: range))
            }
        }
        found.sort { ($0.range.location, $0.range.length) < ($1.range.location, $1.range.length) }
        var merged: [SecretSpan] = []
        for span in found {
            if let last = merged.last, span.range.location < last.range.location + last.range.length {
                let end = max(last.range.location + last.range.length, span.range.location + span.range.length)
                merged[merged.count - 1] = SecretSpan(kind: last.kind, range: NSRange(location: last.range.location, length: end - last.range.location))
            } else {
                merged.append(span)
            }
        }
        return merged
    }
}
