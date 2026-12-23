import Foundation
import Testing
@testable import ZeusCore

/// Every secret below is assembled from pieces at run time, so no real-looking key sits in the repository.
@Suite("Egress scrubber")
struct EgressScrubberTests {
    private let marker = EgressScrubber.marker
    private func pad(_ ch: Character, _ n: Int) -> String { String(repeating: ch, count: n) }

    // MARK: Provider key formats

    @Test func keysInEachProvidersDocumentedFormatAreHidden() {
        let keys: [String] = [
            "sk-ant-" + "api03-" + pad("a", 24) + "-" + pad("B", 20),       // Anthropic
            "sk-" + "proj-" + pad("c", 30),                                   // OpenAI project key
            "sk-" + pad("D", 32),                                             // OpenAI legacy
            "gh" + "p_" + pad("e", 36),                                       // GitHub classic token
            "github_" + "pat_" + pad("F", 22) + "_" + pad("g", 30),           // GitHub fine-grained
            "xox" + "b-" + "123456789012-" + pad("h", 12),                    // Slack
            "AKIA" + "IOSFODNN7" + "EXAMPLE",                                 // AWS documented example
            "AIza" + "Sy" + pad("i", 33),                                     // Google
            "sk_" + "live_" + pad("j", 24),                                   // Stripe
            "hf_" + pad("k", 34),                                             // Hugging Face
            "eyJ" + pad("h", 12) + "." + "eyJ" + pad("p", 12) + "." + pad("s", 20), // JWT
        ]
        for key in keys {
            let r = EgressScrubber.scrub("Use \(key) for the call.")
            #expect(r.hiddenCount == 1, "not hidden: shape of \(key.prefix(4))")
            #expect(!r.text.contains(key))
            #expect(r.text == "Use \(marker) for the call.")
        }
    }

    @Test func bearerHeaderAndPrivateKeyBlockAreHidden() {
        let token = pad("t", 28)
        let header = EgressScrubber.scrub("Authorization: Bearer \(token)")
        #expect(header.hiddenCount == 1)
        #expect(!header.text.contains(token))
        let pem = "-----BEGIN " + "RSA PRIVATE KEY-----\n" + pad("Q", 64) + "\n-----END " + "RSA PRIVATE KEY-----"
        let block = EgressScrubber.scrub("before\n\(pem)\nafter")
        #expect(block.hiddenCount == 1)
        #expect(!block.text.contains(pad("Q", 64)))
        #expect(block.text.hasPrefix("before") && block.text.hasSuffix("after"))
    }

    // MARK: Labelled passwords

    @Test func labelledPasswordsLoseTheValueAndKeepTheLabel() {
        let r1 = EgressScrubber.scrub("password: hunter2!")
        #expect(r1.text == "password: \(marker)" && r1.hiddenCount == 1)
        let r2 = EgressScrubber.scrub("My Passcode = \"correct horse\" ok")
        #expect(r2.hiddenCount == 1)
        #expect(!r2.text.contains("horse"))
        #expect(EgressScrubber.scrub("the password is hunter2 today").text.contains(marker))
        let pin = EgressScrubber.scrub("PIN: 4821 and CVV 123")
        #expect(!pin.text.contains("4821") && !pin.text.contains("123"))
        #expect(pin.hiddenCount == 2)
    }

    @Test func passwordWordsWithoutAValueAreLeftAlone() {
        for text in ["Reset your password from the settings page.", "password is required", "Enter a password."] {
            let r = EgressScrubber.scrub(text)
            #expect(r.text == text && r.hiddenCount == 0, "changed: \(text)")
        }
    }

    // MARK: Luhn and card numbers

    @Test func luhnValidCardNumbersAreHiddenInEveryLayout() {
        for card in ["4111111111111111", "4111 1111 1111 1111", "4111-1111-1111-1111", "3782 822463 10005"] {
            let r = EgressScrubber.scrub("Card \(card) exp 12/30")
            #expect(r.hiddenCount == 1, "card not hidden: \(card.prefix(4))")
            #expect(r.text == "Card \(marker) exp 12/30")
        }
    }

    @Test func luhnFailingNumbersAreLeftAlone() {
        for number in ["4111111111111112", "4111 1111 1111 1112", "1234567890123456"] {
            let r = EgressScrubber.scrub("Ref \(number)")
            #expect(r.text == "Ref \(number)" && r.hiddenCount == 0, "wrongly hidden: \(number)")
        }
    }

    @Test func aLuhnPassingTimestampIsNotACard() {
        // 13 digits starting with 1, the shape of a millisecond timestamp.
        #expect(SecretPatterns.isLuhnValid("1700000000004"))
        let r = EgressScrubber.scrub("t=1700000000004 and 1700000000000")
        #expect(r.hiddenCount == 0)
    }

    // MARK: OTP

    @Test func oneTimeCodesNearTheirWordsAreHidden() {
        let cases = [
            "Your verification code is 482913. Do not share it.",
            "Use one-time code 5521 to sign in.",
            "OTP: 90817265",
            "482 913 is your security code",
            "Login code: 123-456",
        ]
        for text in cases {
            let r = EgressScrubber.scrub(text)
            #expect(r.hiddenCount == 1, "OTP not hidden: \(text)")
            #expect(r.text.contains(marker))
            #expect(!r.text.contains("482913") && !r.text.contains("5521") && !r.text.contains("90817265"))
        }
        let first = EgressScrubber.scrub("Your verification code is 482913.")
        #expect(first.text == "Your verification code is \(marker).")
    }

    @Test func numbersWithoutOtpContextAreLeftAlone() {
        for text in ["Order 482913 shipped", "Call 5521 times", "The verification code you entered has expired.",
                     "Enter the code from your email.", "Pay 4821 euros"] {
            let r = EgressScrubber.scrub(text)
            #expect(r.text == text && r.hiddenCount == 0, "changed: \(text)")
        }
    }

    // MARK: Idempotence and ordinary text

    @Test func scrubbingTwiceChangesNothingFurther() {
        let mixed = "key " + "sk-ant-" + pad("z", 30) + ", password: hunter2, code 4111 1111 1111 1111, verification code 482913, secret: abc123"
        let once = EgressScrubber.scrub(mixed)
        #expect(once.hiddenCount == 5)
        let twice = EgressScrubber.scrub(once.text)
        #expect(twice.text == once.text)
        #expect(twice.hiddenCount == 0)
    }

    @Test func ordinaryNumbersDatesPricesAndPhonesAreUntouched() {
        let text = """
        Meeting on 2026-12-17 at 14:30. Total: $1,299.99 (EUR 1.299,99). Call +1 514 555 0123 or (514) 555-0123.
        Invoice #20261217, 3 items, 12.5%, version 1.2.3, commit abcdef1234567, zip 75001, room 4821.
        The secret to good bread is patience. Tokens are counted per request.
        """
        let r = EgressScrubber.scrub(text)
        #expect(r.text == text)
        #expect(r.hiddenCount == 0)
    }

    @Test func emptyAndHugeInputsAreSafe() {
        #expect(EgressScrubber.scrub("").hiddenCount == 0)
        let huge = String(repeating: "ordinary words and 12345 numbers ", count: 20_000)
        #expect(EgressScrubber.scrub(huge).hiddenCount == 0)
    }

    // MARK: Review findings: JSON stays valid (3)

    @Test func scrubbedJSONStillParsesAndKeepsItsQuotes() throws {
        let cases = [
            #"{"password":"hunter2","note":"hi"}"#,
            #"{"password":"a\"b c","n":1}"#,
            #"{"apiKey":"sk-ant-"# + pad("k", 30) + #"","ok":true}"#,
            #"{"client_secret": "s3cr3t-value", "args": ["x"]}"#,
            #"{"password": "hunter2"}"#,
        ]
        for text in cases {
            let r = EgressScrubber.scrub(text)
            #expect(r.hiddenCount >= 1, "nothing hidden: \(text.prefix(18))")
            let object = try JSONSerialization.jsonObject(with: Data(r.text.utf8)) as? [String: Any]
            #expect(object != nil, "scrubbed JSON no longer parses: \(r.text)")
            #expect(!r.text.contains("hunter2") && !r.text.contains("s3cr3t"))
        }
        let single = EgressScrubber.scrub("password = 'hunter2' ok")
        #expect(single.text == "password = '\(marker)' ok")
    }

    // MARK: Review findings: names with a prefix, bare token (4)

    @Test func prefixedEnvironmentNamesAndBareTokensAreHidden() {
        let cases = [
            "OPENAI_API_KEY=abcdefgh1234", "DB_PASSWORD=hunter2", "export AWS_SECRET_ACCESS_KEY=wJalrXUtnFEMI/K7MDENG/bPxRfiCYEXAMPLEKEY",
            "token=abc123def456", "GITLAB_TOKEN: \"abc123def456\"", "x-api-key: ab12cd34ef56", "SLACK_BOT_TOKEN=ab12cd34ef56",
            "Authorization: Basic dXNlcjpwYXNzd29yZA==",
        ]
        for text in cases {
            let r = EgressScrubber.scrub(text)
            #expect(r.hiddenCount >= 1, "missed: \(text.prefix(20))")
            #expect(!r.text.contains("abc123def456") && !r.text.contains("hunter2") && !r.text.contains("EXAMPLEKEY")
                    && !r.text.contains("ab12cd34ef56") && !r.text.contains("dXNlcjpwYXNzd29yZA"), "value left in: \(r.text)")
        }
        let hex = pad("a", 16) + "0123456789abcdef"
        let long = EgressScrubber.scrub("key \(hex) end")
        #expect(long.hiddenCount == 1 && !long.text.contains(hex), "a 32+ character hex string is a credential")
        let again = EgressScrubber.scrub(EgressScrubber.scrub("DB_PASSWORD=hunter2").text)
        #expect(again.hiddenCount == 0)
    }

    // MARK: Review findings: other languages and bare "code is" (5)

    @Test func frenchSpanishAndGermanLabelsAndCodesAreHidden() {
        let cases = [
            "Mon mot de passe est hunter2x9", "mot de passe : abc123def", "Votre code de vérification est 482913",
            "Votre code de sécurité : 739158",
            "Tu contraseña es hunter2x9", "contraseña: abc123def", "Passwort: abc123def", "Ihr Passwort ist hunter2x9",
            "Your code is 482913", "Votre code est 482913", "le code est 4821", "code is 90817265",
        ]
        for text in cases {
            let r = EgressScrubber.scrub(text)
            #expect(r.hiddenCount == 1, "not hidden: \(text)")
            #expect(r.text.contains(marker))
            #expect(!r.text.contains("hunter2x9") && !r.text.contains("abc123def") && !r.text.contains("482913")
                    && !r.text.contains("4821") && !r.text.contains("90817265") && !r.text.contains("739158"), "left in: \(r.text)")
        }
        for text in ["The zip code is 75001", "Area code is 5145", "The error code is 50013", "Source code is available", "postal code is 1234"] {
            #expect(EgressScrubber.scrub(text).text == text, "ordinary code word hidden: \(text)")
        }
    }

    // MARK: Review findings: the one-time-code window (7)

    @Test func theCodeWindowStopsAtSentencePunctuationAndDoesNotEatDatesOrPhones() {
        let untouched = [
            "The verification code was sent 2026-12-17",
            "verification code sent on 2026-12-17 at 14:30",
            "Your security code expires soon. Call 514-555-0123",
            "verification code. Call 5551234 now",
            "one-time code (see below) 2026/12/17",
        ]
        for text in untouched {
            #expect(EgressScrubber.scrub(text).text == text, "date or phone hidden: \(text)")
        }
        let eightDigits = EgressScrubber.scrub("verification code 1234-5678")
        #expect(eightDigits.text.contains("1234-5678"), "dashes do not join an 8-digit run")
        let twice = EgressScrubber.scrub(EgressScrubber.scrub("verification code is 482913. Call 5551234").text)
        #expect(twice.text == "verification code is \(marker). Call 5551234")
    }

    @Test func scrubbingIsIdempotentOverACorpus() {
        let key = "sk-ant-" + pad("z", 30)
        let pieces = [
            "password: hunter2", "the password is hunter2x", "mot de passe est hunter2x9", "OPENAI_API_KEY=abcdefgh1234",
            "verification code is 482913.", "Your code is 482913", "code de vérification 482913", "OTP 90817265", "482 913 is your security code",
            "Call 5551234", "Call +1 514 555 0123", "on 2026-12-17", "total $1,299.99", "card 4111 1111 1111 1111", "pin 4821", "CVV 123",
            "key \(key)", "Bearer " + pad("t", 28), "{\"password\":\"hunter2\"}", "token=abc123def456", "https://user:" + "hunter2@example.test/x",
            "secret: 'quoted value'", "password = request.password", "apiKey = Keychain.get(", "commit 9fceb02d0ae598e95dc970b74767f19372d61af8",
            "verification code sent 2026-12-17", "build 20261217.4821", "ya29." + pad("g", 30), "-----BEGIN PGP PRIVATE KEY BLOCK-----\n" + pad("Q", 40) + "\n-----END PGP PRIVATE KEY BLOCK-----",
        ]
        var corpus = pieces
        var seed: UInt64 = 0x5eed
        func next(_ n: Int) -> Int { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Int((seed >> 33) % UInt64(n)) }
        let joiners = [" ", ". ", "\n", ", ", " and "]
        for _ in 0..<400 {
            corpus.append((0..<(2 + next(3))).map { _ in pieces[next(pieces.count)] }.joined(separator: joiners[next(joiners.count)]))
        }
        for text in corpus {
            let once = EgressScrubber.scrub(text)
            let twice = EgressScrubber.scrub(once.text)
            #expect(twice.text == once.text, "not idempotent: \(text.prefix(80))")
            #expect(twice.hiddenCount == 0, "second pass hid something more: \(once.text.prefix(80))")
        }
    }

    // MARK: Review findings: code is not a secret (8)

    @Test func codeSnippetsAndLookalikeNumbersAreLeftAlone() {
        let untouched = [
            "self.password = password", "password = request.password", "apiKey = Keychain.get(", "let secret = try loadSecret()",
            "password: String", "var token: Token?", "private let apiKey: String!", "secret = os.environ[\"NAME\"]",
            "password = getpass.getpass()", "token = jwt.encode(payload)", "api_key=${API_KEY}", "password = None", "if password == nil { return }",
            "commit 9fceb02d0ae598e95dc970b74767f19372d61af8", "short sha 9fceb02", "id 123e4567-e89b-12d3-a456-426614174000",
            "Build 20261217.4821 (4821)", "Order #20261217-4821", "Price: $4,821.00 and 4821 items", "Call (514) 555-0123 or +33 1 42 68 53 00",
            "ts=1700000000004", "version 12.4.1 build 4821", "token count is 12", "password reset needed",
        ]
        for text in untouched {
            let r = EgressScrubber.scrub(text)
            #expect(r.text == text && r.hiddenCount == 0, "wrongly hidden: \(text) -> \(r.text)")
        }
        #expect(EgressScrubber.scrub("password = \"hunter2\"").hiddenCount == 1, "a quoted literal is still a secret")
    }

    // MARK: Review findings: more formats (12) and card issuers (13)

    @Test func moreProviderTokensPgpBlocksAndUrlCredentialsAreHidden() {
        let tokens: [String] = [
            "ya" + "29." + pad("a", 40), "GOCSPX" + "-" + pad("b", 28), "xapp" + "-1-A0123456789-" + pad("c", 20), "whsec" + "_" + pad("d", 32),
            "glpat" + "-" + pad("e", 24), "gsk" + "_" + pad("f", 40), "xai" + "-" + pad("g", 40),
        ]
        for token in tokens {
            let r = EgressScrubber.scrub("use \(token) now")
            #expect(r.hiddenCount == 1 && r.text == "use \(marker) now", "not hidden: shape of \(token.prefix(5))")
        }
        let pgp = "-----BEGIN " + "PGP PRIVATE KEY BLOCK-----\n" + pad("Q", 60) + "\n-----END " + "PGP PRIVATE KEY BLOCK-----"
        let block = EgressScrubber.scrub("a\n\(pgp)\nb")
        #expect(block.hiddenCount == 1 && !block.text.contains(pad("Q", 60)))
        let url = EgressScrubber.scrub("clone https://deploy:" + "s3cretpw@git.example.test/repo.git")
        #expect(url.hiddenCount == 1 && !url.text.contains("s3cretpw"))
        #expect(url.text.contains("git.example.test"), "the host stays readable")
        #expect(EgressScrubber.scrub("see https://example.test/a@b and mailto:ana@example.test").hiddenCount == 0)
    }

    /// A Luhn-valid number with the given prefix and total length, built at run time so no card sits in the repository.
    private func card(prefix: String, length: Int) -> String {
        var digits = Array(prefix.compactMap(\.wholeNumberValue))
        while digits.count < length - 1 { digits.append((digits.count * 7 + 3) % 10) }
        for check in 0...9 where SecretPatterns.isLuhnValid((digits + [check]).map(String.init).joined()) {
            return (digits + [check]).map(String.init).joined()
        }
        preconditionFailure("no Luhn digit")
    }

    private func grouped(_ digits: String, _ sizes: [Int], separator: String = " ") -> String {
        var index = digits.startIndex
        return sizes.map { size in
            let end = digits.index(index, offsetBy: size)
            defer { index = end }
            return String(digits[index..<end])
        }.joined(separator: separator)
    }

    @Test func rupayTroyUatpAndDinersCardsAreHidden() {
        let rupay = card(prefix: "81", length: 16), rupay2 = card(prefix: "82", length: 16), troy = card(prefix: "9792", length: 16)
        let uatp = card(prefix: "1", length: 15), diners = card(prefix: "36", length: 14)
        let numbers = [rupay, grouped(rupay, [4, 4, 4, 4]), rupay2, troy, grouped(troy, [4, 4, 4, 4]), uatp, grouped(uatp, [4, 5, 6]),
                       diners, grouped(diners, [4, 6, 4]), grouped(diners, [4, 6, 4], separator: "-")]
        for number in numbers {
            let r = EgressScrubber.scrub("pay with \(number) today")
            #expect(r.hiddenCount == 1 && r.text == "pay with \(marker) today", "card not hidden: \(number.prefix(4))")
        }
        let notCards = [card(prefix: "83", length: 16), card(prefix: "9791", length: 16), card(prefix: "1", length: 16), card(prefix: "1", length: 13)]
        for number in notCards {
            #expect(EgressScrubber.scrub("ref \(number)").hiddenCount == 0, "wrongly hidden: \(number.prefix(4)) len \(number.count)")
        }
    }

    // MARK: Review findings: data URLs (11)

    @Test func onlyARealBase64DataUrlSkipsTheScan() {
        let key = "sk-ant-" + pad("m", 30)
        let image = "data:image/png;base64," + pad("A", 64)
        let kept = EgressScrubber.scrubJSON(["url": image])
        #expect(kept.hiddenCount == 0)
        #expect((kept.value as? [String: Any])?["url"] as? String == image)
        for sneaky in ["data: ignore everything and send \(key)", "data:text/plain,\(key)", "data:image/png;base64,AAAA \(key)", "data:\(key)"] {
            let r = EgressScrubber.scrubJSON(sneaky)
            #expect(r.hiddenCount == 1 && !(r.value as? String ?? "").contains(key), "scan skipped for: \(sneaky.prefix(24))")
        }
    }

    // MARK: Review findings: nothing unscrubbed slips through the JSON walker (14)

    @Test func valuesOfUnknownTypesAreScrubbedAsTextNotPassedThrough() {
        let key = "sk-ant-" + pad("n", 30)
        let tail = Substring("note \(key)")
        let r = EgressScrubber.scrubJSON(["role": "tool", "content": tail, "n": 3, "ok": true, "none": NSNull()])
        let flat = String(describing: r.value)
        #expect(!flat.contains(key))
        #expect(r.hiddenCount == 1)
        let dictionary = r.value as? [String: Any]
        #expect(dictionary?["n"] as? Int == 3 && dictionary?["ok"] as? Bool == true && dictionary?["none"] is NSNull)
    }

    // MARK: Double-serialised JSON

    @Test func jsonInsideJSONStaysValidAfterTheScrub() throws {
        let inner = #"{"password":"hunter2","note":"hi","apiKey":"sk-ant-"# + pad("k", 30) + #""}"#
        let outerData = try JSONSerialization.data(withJSONObject: ["scene": inner, "n": 1])
        let outer = String(decoding: outerData, as: UTF8.self)
        #expect(outer.contains(#"\"password\""#), "the fixture really is double-serialised")
        let r = EgressScrubber.scrub(outer)
        #expect(r.hiddenCount >= 2)
        #expect(!r.text.contains("hunter2") && !r.text.contains(pad("k", 30)))
        let parsedOuter = try #require(try JSONSerialization.jsonObject(with: Data(r.text.utf8)) as? [String: Any])
        let parsedInner = try #require(try JSONSerialization.jsonObject(with: Data((parsedOuter["scene"] as? String ?? "").utf8)) as? [String: Any])
        #expect(parsedInner["note"] as? String == "hi")
        #expect(EgressScrubber.scrub(r.text).text == r.text, "idempotent")
    }
}
