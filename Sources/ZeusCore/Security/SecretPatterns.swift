import Foundation

// Translated from OpenUltron (Apache 2.0) server/ultron_safety.py and security/credential_stripper.py,
// and modified for Zeus: Swift, more provider key formats, a Luhn check, issuer-prefix gating for card numbers,
// and span merging so every secret counts once.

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
    // MARK: Shared with DiagnosticsRedactor (one source, so the two cannot drift)

    /// A name that marks the value after `:` or `=` as a secret. It may carry an identifier prefix (DUST_API_KEY,
    /// GITLAB_TOKEN, AWS_SECRET_ACCESS_KEY); the prefix is capped so a long run of word characters stays cheap.
    /// Use it case-insensitively.
    public static let assignmentKeyName = #"[A-Za-z0-9_]{0,40}?(?:api[_-]?key|apikey|access[_-]?token|refresh[_-]?token|token|secret[_-]?access[_-]?key|secret[_-]?key|secret|private[_-]?key|credentials?|password|passwd|passcode|passphrase|authorization|license[_-]?key|licence)"#

    /// A run of 32 or more hex digits: an MD5 or SHA digest used as a key, a session id, a webhook secret.
    /// The per-request envelope nonce is not a secret and is skipped, but only where it really is one: right after
    /// `<untrusted_data nonce="` or `</untrusted_data nonce="`, exactly 32 digits, then the closing quote.
    public static let longHex = #"(?:(?<!<untrusted_data nonce=")(?<!</untrusted_data nonce=")|(?![A-Fa-f0-9]{32}"))\b[A-Fa-f0-9]{32,}\b"#

    private static let secretFieldRegex: NSRegularExpression = try! NSRegularExpression(
        pattern: #"^(?:[A-Za-z0-9_-]{0,40}[_-])?(?:api[_-]?key|apikey|access[_-]?token|refresh[_-]?token|auth[_-]?token|id[_-]?token|bearer[_-]?token|bot[_-]?token|session[_-]?token|token|secret[_-]?access[_-]?key|secret[_-]?key|client[_-]?secret|secret|private[_-]?key|privatekey|credentials?|password|passwd|passcode|passphrase|pwd|authorization|license[_-]?key|licence|mot[_ -]?de[_ -]?passe|contrase[ñn]a|passwort|kennwort)$"#,
        options: [.caseInsensitive]
    )

    /// True when a structured JSON dictionary key names a secret field (`"password"`, `"client_secret"`,
    /// `"OPENAI_API_KEY"`), so its string value is redacted even if it contains plain prose words.
    public static func isSecretFieldName(_ key: String) -> Bool {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 80 else { return false }
        let ns = trimmed as NSString
        return secretFieldRegex.firstMatch(in: trimmed, options: [], range: NSRange(location: 0, length: ns.length)) != nil
    }

    /// Zero-width, bidirectional-control, variation-selector and invisible filler characters that can split a
    /// secret or delimiter past regex scanners while still being copied or read by a model.
    public static func isInvisible(_ scalar: Unicode.Scalar) -> Bool {
        if scalar.properties.generalCategory == .format { return true }
        switch scalar.value {
        case 0x034F, 0x115F, 0x1160, 0x180E, 0x3164, 0xFE00...0xFE0F, 0xFFA0, 0xE0100...0xE01EF:
            return true
        default:
            return false
        }
    }

    // MARK: Rules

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

    private static let labels = #"(?:password|passcode|passwd|pwd|passphrase|mot[ ]de[ ]passe|contrase[ñn]a|passwort|kennwort|(?:client[ _-]?)?secret|api[ _-]?key|apikey|(?:access|auth|refresh)[ _-]?token|private[ _-]?key)"#
    private static let otpWords = #"(?:otp|one[- ]time[ -](?:code|password|passcode|pin)|verification[ -]code|security[ -]code|login[ -]code|sign[- ]?in[ -]code|auth(?:entication)?[ -]code|confirmation[ -]code|2fa[ -]code|mfa[ -]code|authenticator[ -]code|passcode|code[ ]de[ ](?:v[ée]rification|s[ée]curit[ée]|confirmation|connexion)|c[óo]digo[ ]de[ ](?:verificaci[óo]n|seguridad|confirmaci[óo]n)|best[äa]tigungscode|sicherheitscode|verifizierungscode|einmalpasswort)"#
    /// Digits of a one-time code: 4 to 8 together, or the common 3-3 and 2-2-2 groupings, or 4-4 with a space.
    /// A dash never joins an 8-digit run, so a date (2026-12-17) or a phone number is not a code.
    private static let otpDigits = #"(\d{4}[ ]\d{4}|\d{3}[ -]\d{3}|\d{2}[ -]\d{2}[ -]\d{2}|\d{4,8})"#
    private static let otpEnd = #"(?!\d|[-/.:]\d)"#
    /// The window between the naming words and the digits: no digit, no sentence end, and never a hidden-secret marker.
    private static let otpGap = #"[^\d\n.!?;\[\]]{0,30}?"#
    /// Words before "code" that make "code is 5145" a postal, area or error code, not a one-time code.
    private static let notACodeOwner = #"(?<!(?:zip|postal|post|area|country|promo|promotion|discount|coupon|error|status|exit|return|response|source|dial|bar|qr|html|http|color|colour|tracking|invoice|order|product|item)[ \t\-])"#

    private static let quoted = #"(["'])(?!\[hidden secret\]|\[redacted\])((?:(?!\1)[^\\\n]|\\.){1,4096})\1"#
    private static let unquoted = #"([^\s"',;&})\]]+)"#
    private static let assignSeparator = #"(?:\\?["'])?[ \t]*[:=][ \t]*(?:(?:Bearer|Basic)[ \t]+)?"#
    /// A value in a JSON string that was serialised a second time: \"password\":\"x\".
    private static let escapedQuoted = #"\\"(?!\[hidden secret\]|\[redacted\])((?:[^"\\\n]|\\[^"\n]){1,4096})\\""#

    /// Quoted and unquoted forms of "name = value" for one kind of name. A quoted value is hidden inside its quotes,
    /// so `{"password":"x"}` stays valid JSON. An unquoted value must look like a secret, not like code.
    /// Accepted cost: a quoted value after a label is hidden with no shape check (`"password": "Mot de passe"` goes),
    /// because a real password can look like anything. Known limits: JSON serialised three times, and quoted values
    /// over 4096 characters, are not matched.
    private static func assignmentRules(name: String) -> [Rule] {
        [
            rule(.labelledSecret, name + assignSeparator + quoted, group: 2, insensitive: true),
            rule(.labelledSecret, name + assignSeparator + escapedQuoted, group: 1, insensitive: true),
            rule(.labelledSecret, name + assignSeparator + notAMarker + unquoted, group: 1, insensitive: true, accepts: looksLikeSecretValue),
        ]
    }

    private static let providerRules: [Rule] = [
        // Provider keys and tokens, in each provider's documented format.
        rule(.apiKey, #"\bsk-(?:ant-|proj-)?[A-Za-z0-9_\-]{20,}"#),
        rule(.apiKey, #"\b(?:sk|rk)_(?:live|test)_[A-Za-z0-9]{16,}"#),
        rule(.apiKey, #"\bsk_[A-Za-z0-9]{24,}\b"#, accepts: hasASCIIDigit),
        rule(.apiKey, #"\bAIza[0-9A-Za-z_\-]{35}"#),
        rule(.apiKey, #"\b(?:AKIA|ASIA)[0-9A-Z]{16}\b"#),
        rule(.apiKey, #"\bgsk_[A-Za-z0-9]{20,}"#),
        rule(.apiKey, #"\bxai-[A-Za-z0-9_\-]{20,}"#),
        rule(.apiKey, #"\bpplx-[A-Za-z0-9]{40,}"#),
        rule(.apiKey, #"\bSG\.[A-Za-z0-9_\-]{22}\.[A-Za-z0-9_\-]{43}\b"#),
        rule(.apiKey, #"\blin_api_[A-Za-z0-9]{40}\b"#),
        rule(.apiKey, #"\bSK[0-9a-f]{32}\b"#, accepts: isTwilioKey),
        rule(.token, #"\bgh[pousr]_[A-Za-z0-9]{30,}"#),
        rule(.token, #"\bgithub_pat_[A-Za-z0-9_]{22,}"#),
        rule(.token, #"\bglpat-[A-Za-z0-9_\-]{20,}"#),
        rule(.token, #"\bnpm_[A-Za-z0-9]{36}\b"#),
        rule(.token, #"\bpypi-[A-Za-z0-9_\-]{50,}"#),
        rule(.token, #"\bshp(?:at|ca|pa|ss)_[A-Fa-f0-9]{32}\b"#),
        rule(.token, #"\bdop_v1_[a-f0-9]{64}\b"#),
        rule(.token, #"\b(?:ntn_|secret_)[A-Za-z0-9]{40,}\b"#),
        rule(.token, #"\br8_[A-Za-z0-9]{36,}\b"#),
        rule(.token, #"\bxox[abeprs]-[A-Za-z0-9\-]{10,}"#),
        rule(.token, #"\bxapp-[A-Za-z0-9\-]{10,}"#),
        rule(.token, #"\bhf_[A-Za-z0-9]{30,}"#),
        rule(.token, #"\bya29\.[A-Za-z0-9_\-]{20,}"#),
        rule(.token, #"\bGOCSPX-[A-Za-z0-9_\-]{20,}"#),
        rule(.token, #"\bwhsec_[A-Za-z0-9]{16,}"#),
        // 3-part JWS/JWT and 5-part JWE (including alg:dir where encrypted key segment is empty).
        rule(.token, #"\beyJ[A-Za-z0-9_\-]{8,}\.[A-Za-z0-9_\-]{8,}\.[A-Za-z0-9_\-]{4,}"#),
        rule(.token, #"\beyJ[A-Za-z0-9_\-]{8,}\.[A-Za-z0-9_\-]*\.[A-Za-z0-9_\-]{8,}\.[A-Za-z0-9_\-]{8,}\.[A-Za-z0-9_\-]{8,}"#),
        rule(.token, #"\bbearer[ \t]+([A-Za-z0-9._~+/=\-]{20,})"#, group: 1, insensitive: true),
        rule(.token, #"\bbasic[ \t]+([A-Za-z0-9+/]{8,}={0,2})(?![A-Za-z0-9+/=])"#, group: 1, insensitive: true, accepts: isBasicAuthCredential),
        // user:password@host in a URL (supports empty username and `@` inside the password): only the password goes,
        // so the host stays readable.
        rule(.token, #"\b[A-Za-z][A-Za-z0-9+.\-]{0,20}://[^\s/:@"'\[\]]{0,256}:([^\s/?#"'\[\]]{1,512})@[^\s/@"'\[\]]+"#, group: 1),
        // Secret query parameters in URLs (e.g. `?key=...`, `?sig=...`, `?access_key=...`, `?auth=...`).
        rule(.token, #"[?&](?:api[_-]?key|apikey|access[_-]?token|refresh[_-]?token|auth[_-]?token|token|secret|key|auth|sig|signature|access_key|client_secret|password|passwd)=([^&\s"'<>#]{6,})"#,
             group: 1, insensitive: true, accepts: looksLikeURLQuerySecret),
        // A long hex string is a credential; a 40-digit one is far more often a git commit, and needs a digit and a letter.
        rule(.token, longHex, accepts: isHexCredential),
        // A key block goes whole when it ends (up to 32 KB for large RSA/OpenSSH/PGP keys); one that never ends
        // hides at most 4 KB, so a cut-off paste does not eat the document.
        rule(.privateKey, #"-----BEGIN [A-Z0-9 -]*PRIVATE KEY-----(?:[\s\S]{0,32768}?-----END [A-Z0-9 -]*PRIVATE KEY-----|[\s\S]{0,4096})"#),
        rule(.privateKey, #"-----BEGIN PGP PRIVATE KEY BLOCK-----(?:[\s\S]{0,32768}?-----END PGP PRIVATE KEY BLOCK-----|[\s\S]{0,4096})"#),
    ]

    // Names with an identifier prefix (OPENAI_API_KEY=, DB_PASSWORD=, bare token=) and the human labels (in four languages).
    private static let nameRules: [Rule] =
        assignmentRules(name: #"(?<![A-Za-z0-9_])"# + assignmentKeyName)
        + assignmentRules(name: #"\b"# + labels + #"\b"#)

    private static let contextRules: [Rule] = [
        // "the password is x2" or "the password is: x2" (a value with a digit), in English, French, Spanish and German.
        rule(.labelledSecret, #"\b"# + labels + #"\b[ \t]+(?:is|est|es|ist)[ \t]*[:=]?[ \t]+"# + notAMarker + #"([^\s"',;]*\d[^\s"',;]*)"#, group: 1, insensitive: true),
        rule(.labelledSecret, #"\b"# + labels + #"\b[ \t]+(?:is|est|es|ist)[ \t]*[:=]?[ \t]+"# + quoted, group: 2, insensitive: true),
        rule(.labelledSecret, #"\b(?:pin|cvv2?|cvc2?)\b[ \t]*(?:[:=]|is)?[ \t]*(\d{3,8})\b"#, group: 1, insensitive: true),
        // One-time codes: the digits after the naming words, or before them ("482913 is your security code").
        rule(.oneTimeCode, #"\b"# + otpWords + #"\b"# + otpGap + #"(?<!\d)"# + otpDigits + otpEnd, group: 1, insensitive: true),
        rule(.oneTimeCode, #"(?<![\d.])"# + otpDigits + otpEnd + #"(?=[ \t]+(?:(?:is|was)[ \t]+)?(?:(?:your|the|my)[ \t]+)?"# + otpWords + #"\b)"#, group: 1, insensitive: true),
        // "your code is 482913" / "le code est 482913", unless the code is a postal, area or error code.
        rule(.oneTimeCode, notACodeOwner + #"\bcode[ \t]+(?:is|was|est|es|ist)[ \t]+(\d{4,8})"# + otpEnd, group: 1, insensitive: true),
        // Card numbers: whole candidates only (contiguous, 4-4-4-4, 4-6-5, 4-6-4 or 4-5-6), a known issuer prefix, then Luhn.
        rule(.cardNumber, #"(?<!\d)(?:\d{13,19}|\d{4}(?:[ \-]\d{4}){2,3}(?:[ \-]\d{1,3})?|\d{4}[ \-]\d{6}[ \-]\d{5}|\d{4}[ \-]\d{6}[ \-]\d{4}|\d{4}[ \-]\d{5}[ \-]\d{6})(?!\d)"#, accepts: isCardNumber),
    ]

    private static let rules: [Rule] = providerRules + nameRules + contextRules

    private static func hasASCIIDigit(_ value: String) -> Bool {
        value.unicodeScalars.contains { (48...57).contains($0.value) }
    }

    private static func isTwilioKey(_ value: String) -> Bool {
        guard value.count == 34, value.hasPrefix("SK") else { return false }
        return isHexCredential(String(value.dropFirst(2)))
    }

    /// RFC 7617 HTTP Basic credentials are always base64(`userid:password`), avoiding false positives on ordinary
    /// prose such as "basic authentication".
    static func isBasicAuthCredential(_ value: String) -> Bool {
        guard value.count >= 8, value.count % 4 == 0,
              let decoded = Data(base64Encoded: value),
              let text = String(data: decoded, encoding: .utf8),
              text.contains(":") else { return false }
        return !text.unicodeScalars.contains { $0.value < 0x20 && $0.value != 0x09 }
    }

    private static func looksLikeURLQuerySecret(_ value: String) -> Bool {
        guard !value.hasPrefix("[hidden"), !value.hasPrefix("[redacted") else { return false }
        return looksLikeSecretValue(value)
    }

    /// Whether an unquoted value after a secret-looking name is itself shaped like a secret. Code that reads or builds
    /// a value (`password = request.password`, `apiKey = Keychain.get(`, `token: Token?`) is not.
    static func looksLikeSecretValue(_ value: String) -> Bool {
        guard value.count >= 3 else { return false }
        if value.hasPrefix("${") { return false }
        if value.range(of: #"^\$[A-Za-z_][A-Za-z0-9_]*$"#, options: .regularExpression) != nil { return false }
        if value.range(of: #"^@[A-Za-z_][A-Za-z0-9_]*$"#, options: .regularExpression) != nil { return false }
        if value.range(of: #"^%[0-9.]*[A-Za-z@]$"#, options: .regularExpression) != nil { return false }
        if let first = value.first, "{<[\\".contains(first) { return false }
        if value.contains(where: { "()[]{}<>".contains($0) }) { return false }
        if value.range(of: #"^[A-Za-z_][A-Za-z0-9_]*(?:\.[A-Za-z_][A-Za-z0-9_]*)+[?!]?$"#, options: .regularExpression) != nil { return false }
        let hasDigit = value.unicodeScalars.contains { (48...57).contains($0.value) }
        // A bare word with a Swift or sentence-ending "?" or "!" is a type or prose.
        if !hasDigit, value.range(of: #"^[A-Za-z_][A-Za-z0-9_]*[?!]$"#, options: .regularExpression) != nil { return false }
        let hasSymbol = value.contains { "!@#$%^&*~+=/\\|".contains($0) }
        let isHyphenatedPassphrase = !value.hasPrefix("-") && value.count >= 8 && value.filter({ $0 == "-" }).count >= 2
        return hasDigit || hasSymbol || isHyphenatedPassphrase
    }

    /// Hex of 32+ digits is a credential unless it is exactly 40 digits (a git commit) or has no letter or no digit.
    static func isHexCredential(_ value: String) -> Bool {
        guard value.count != 40 else { return false }
        let hasDigit = value.unicodeScalars.contains { (48...57).contains($0.value) }
        let hasLetter = value.unicodeScalars.contains { !(48...57).contains($0.value) }
        return hasDigit && hasLetter
    }

    /// 13 to 19 digits, an issuer-style prefix (so a millisecond timestamp is not a card), and a valid Luhn sum.
    /// Visa, Mastercard, Amex, Diners, Discover, JCB, UnionPay (3-6), Mastercard 2-series, RuPay (81, 82), Troy (9792)
    /// and UATP (1, 15 digits).
    static func isCardNumber(_ candidate: String) -> Bool {
        let digits = String(String.UnicodeScalarView(candidate.unicodeScalars.filter { (48...57).contains($0.value) }))
        guard (13...19).contains(digits.count), let first = digits.first else { return false }
        switch first {
        case "3", "4", "5", "6":
            break
        case "2":
            guard let prefix = Int(digits.prefix(4)), (2221...2720).contains(prefix) else { return false }
        case "1":
            guard digits.count == 15 else { return false }
        case "8":
            guard digits.hasPrefix("81") || digits.hasPrefix("82"), digits.count >= 16 else { return false }
        case "9":
            guard digits.hasPrefix("9792"), digits.count >= 16 else { return false }
        default:
            return false
        }
        return isLuhnValid(digits)
    }

    /// Luhn checksum over a string of ASCII digits. It gives the same answer as `SensitiveInfoScanner.isLuhnValid`
    /// (a test holds the two together) and lives here so this file, and the live voice protocols that use it,
    /// build without the wiki scanner.
    static func isLuhnValid(_ digits: String) -> Bool {
        let values = digits.unicodeScalars.compactMap { scalar -> Int? in
            (48...57).contains(scalar.value) ? Int(scalar.value) - 48 : nil
        }
        guard values.count == digits.unicodeScalars.count, values.count >= 2 else { return false }
        var sum = 0
        for (position, digit) in values.reversed().enumerated() {
            var value = digit
            if position % 2 == 1 {
                value *= 2
                if value > 9 { value -= 9 }
            }
            sum += value
        }
        return sum % 10 == 0
    }

    private static func rawSpans(in text: String, skipLongHex: Bool) -> [SecretSpan] {
        guard !text.isEmpty else { return [] }
        let ns = text as NSString
        let whole = NSRange(location: 0, length: ns.length)
        var found: [SecretSpan] = []
        for rule in rules {
            if skipLongHex, rule.regex.pattern == longHex { continue }
            for match in rule.regex.matches(in: text, options: [], range: whole) {
                let range = match.range(at: rule.group)
                guard range.location != NSNotFound, range.length > 0 else { continue }
                if let accepts = rule.accepts, !accepts(ns.substring(with: range)) { continue }
                found.append(SecretSpan(kind: rule.kind, range: range))
            }
        }
        return found
    }

    /// Every secret in the text, sorted, with overlapping spans merged so each secret counts once.
    /// When invisible format/zero-width/variation-selector characters are present, a shadow scan runs on the
    /// stripped text and maps spans back to the original UTF-16 coordinates so inserted invisible characters
    /// cannot split a secret past the scrubber.
    /// `skipLongHex` leaves out the long-hex rule only, for protocol ids such as a tool-call id.
    public static func spans(in text: String, skipLongHex: Bool = false) -> [SecretSpan] {
        guard !text.isEmpty else { return [] }
        var found = rawSpans(in: text, skipLongHex: skipLongHex)

        if text.unicodeScalars.contains(where: isInvisible) {
            var cleanedScalars = String.UnicodeScalarView()
            var utf16Map: [Int] = []
            var origUTF16 = 0
            for scalar in text.unicodeScalars {
                let width = scalar.utf16.count
                if !isInvisible(scalar) {
                    cleanedScalars.append(scalar)
                    for offset in 0..<width { utf16Map.append(origUTF16 + offset) }
                }
                origUTF16 += width
            }
            let cleaned = String(cleanedScalars)
            if !cleaned.isEmpty {
                for span in rawSpans(in: cleaned, skipLongHex: skipLongHex) {
                    let startIdx = span.range.location
                    let endIdx = span.range.location + span.range.length - 1
                    guard startIdx >= 0, endIdx >= startIdx, endIdx < utf16Map.count else { continue }
                    let origStart = utf16Map[startIdx]
                    let origEnd = utf16Map[endIdx] + 1
                    found.append(SecretSpan(kind: span.kind, range: NSRange(location: origStart, length: origEnd - origStart)))
                }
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
