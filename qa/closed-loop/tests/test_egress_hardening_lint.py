"""Method-scoped egress & affordance security hardening lint.

Complements test_egress_lint.py without modifying it: enforces invariants closed by the
security hardening pass (GeminiTranscribeEngine sourceText withholding, no-redirect
DecisionProvider transport, escape-before-scrub in UntrustedEnvelope, quoted passphrase
masking in DiagnosticsRedactor, count-prefixed plan.v2 Affordance digests, and coverage
of additional URLSession streaming/GET/download/dataTask send primitives).
"""
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[3]
SOURCES = ROOT / "Sources"
CLOUD_SPEECH = SOURCES / "Zeus/Dictation/CloudSpeechEngines.swift"
DECISION = SOURCES / "ZeusCore/Decision/DecisionProvider.swift"
ENVELOPE = SOURCES / "ZeusCore/Security/UntrustedEnvelope.swift"
DIAGNOSTICS = SOURCES / "ZeusCore/Diagnostics/FlightRecorder.swift"
AFFORDANCE_APPROVAL = SOURCES / "ZeusCore/Affordance/AffordanceApproval.swift"

# Additional URLSession send/fetch primitives beyond test_egress_lint.py's SEND_PATTERN.
EXTRA_SEND_PATTERN = re.compile(
    r"\.bytes\(for:|\.data\(from:|\.download\(from:|\bdataTask\(|httpBodyStream"
)

# Every Swift file in Sources/ matching EXTRA_SEND_PATTERN must be explicitly audited here.
EXTRA_SEND_SITES = {
    "Zeus/Brain/Providers/AnthropicAPIProvider.swift": "scrubbed via EgressGuard.clean before stream",
    "Zeus/Brain/Providers/OpenAICompatProvider.swift": "scrubbed via EgressGuard.clean before stream",
    "Zeus/Brain/SpotlightClient.swift": "fetches user-requested web page with PageFetchRedirectGuard",
    "Zeus/BrowserAgent/BrowserPageWatchController.swift": "fetches watched URL with redirect guard",
    "Zeus/Explanation/ExplanationProvider.swift": "scrubbed via ExplanationHTTPProvider.prompt -> EgressGuard.cleanText",
    "Zeus/Pointing/PointingProviders.swift": "scrubbed via ExplanationHTTPProvider.prompt",
    "Zeus/TopBar/ArtworkStore.swift": "fetches album artwork image with PageRedirectGuard",
    "Zeus/TopBar/LyricsViews.swift": "fetches track lyrics for currently playing song title",
    "Zeus/TopBar/MaintenanceController.swift": "update check / maintenance metadata fetch",
    "Zeus/TopBar/TopBarServices.swift": "public weather/location API calls, no user secrets",
    "Zeus/Voice/KokoroWorker.swift": "local/model weight download",
    "Zeus/Voice/LocalWhisper.swift": "Whisper model weight download",
    "Zeus/Voice/Speaker.swift": "TTS streaming synthesis",
    "Zeus/Voice/VoiceSample.swift": "TTS voice sample playback",
    "ZeusCore/Decision/DecisionProvider.swift": "Linux FoundationNetworking dataTask bridge after EgressScrubber.scrubJSON",
    "ZeusCore/Providers/ProviderHTTP.swift": "Linux FoundationNetworking dataTask bridge for TTS adapters",
    "ZeusCore/Voice/PersonaSpeakRoute.swift": "local persona speaker ping",
}


def code(path: Path) -> str:
    lines = path.read_text(encoding="utf-8").splitlines()
    return "\n".join(line for line in lines if not line.lstrip().startswith("//"))


def body(text: str, signature: str) -> str:
    match = re.search(signature, text)
    if not match:
        raise AssertionError(f"declaration not found: {signature}")
    start = text.index("{", match.end() - 1) if text[match.end() - 1] == "{" else text.index("{", match.end())
    depth = 0
    for index in range(start, len(text)):
        if text[index] == "{":
            depth += 1
        elif text[index] == "}":
            depth -= 1
            if depth == 0:
                return text[start:index + 1]
    raise AssertionError(f"unbalanced braces after: {signature}")


class EgressAndAffordanceHardeningLint(unittest.TestCase):
    def test_gemini_transcribe_withholds_source_text_when_secrets_present(self):
        text = code(CLOUD_SPEECH)
        helper = body(text, r"static func safeSourceText\([^{]*\{")
        self.assertIn("EgressScrubber.scrub(", helper, "safeSourceText must inspect sourceText for secrets")
        self.assertIn("ledger.record(", helper, "withheld sourceText secrets must be recorded in EgressLedger")
        method = body(text, r"func transcribe\([^)]*sourceText: String\? = nil[^)]*\)[^{]*\{")
        self.assertIn("Self.safeSourceText(sourceText)", method, "transcribe must route sourceText through safeSourceText")
        self.assertLess(
            method.index("Self.safeSourceText(sourceText)"),
            method.index("GeminiTranscription.makeRequest("),
            "sourceText check must run before building the Gemini request",
        )
        self.assertNotIn(
            ".smart(sourceText: sourceText)",
            method,
            "raw unscrubbed sourceText must never be passed directly to .smart(sourceText:)",
        )

    def test_decision_provider_uses_no_redirect_transport_on_apple_sdks(self):
        text = code(DECISION)
        fn = body(text, r"func decisionURLSessionData\(for request: URLRequest\)[^{]*\{")
        self.assertIn("AnyLLMHTTPTransport.data(for:", fn, "SystemOneClient must use no-redirect AnyLLMHTTPTransport on Apple SDKs")
        apple_branch = fn.split("#else")[0]
        self.assertNotIn("URLSession.shared", apple_branch, "Apple SDK path must not use redirecting URLSession.shared")

    def test_untrusted_envelope_escapes_delimiters_before_scrubbing(self):
        text = code(ENVELOPE)
        wrap = body(text, r"public static func wrap\([^{]*\{")
        self.assertIn("escapeDelimiters(", wrap)
        self.assertIn("EgressScrubber.scrub(", wrap)
        self.assertLess(
            wrap.index("escapeDelimiters("),
            wrap.index("EgressScrubber.scrub("),
            "delimiter escaping must precede scrubbing so forged nonces cannot abuse the longHex lookbehind",
        )

    def test_diagnostics_redactor_masks_quoted_values_before_unquoted_rule(self):
        text = code(DIAGNOSTICS)
        patterns = body(text, r"private static let patterns:[^{]*\{")
        quoted_idx = patterns.index("(?!\\\\3)")
        unquoted_idx = patterns.index("((?:Bearer|Basic)")
        self.assertLess(
            quoted_idx,
            unquoted_idx,
            "quoted multi-word assignment rule must precede the unquoted token rule",
        )

    def test_affordance_plan_digest_uses_v2_count_prefixed_canonicalization(self):
        text = code(AFFORDANCE_APPROVAL)
        self.assertIn('"plan.v2"', text)
        self.assertIn("String(steps.count)", text)
        self.assertIn("String(hint.count)", text)
        self.assertIn("String(path.count)", text)
        self.assertIn("String(keys.count)", text)

    def test_every_extra_urlsession_send_primitive_is_audited(self):
        found = set()
        for path in SOURCES.rglob("*.swift"):
            if EXTRA_SEND_PATTERN.search(code(path)):
                found.add(path.relative_to(SOURCES).as_posix())
        self.assertEqual(
            sorted(found - set(EXTRA_SEND_SITES)),
            [],
            "new file uses bytes(for:)/data(from:)/download(from:)/dataTask/httpBodyStream: audit and register in EXTRA_SEND_SITES",
        )
        self.assertEqual(
            sorted(set(EXTRA_SEND_SITES) - found),
            [],
            "listed file no longer uses extra send primitives: remove it from EXTRA_SEND_SITES",
        )


if __name__ == "__main__":
    unittest.main()
