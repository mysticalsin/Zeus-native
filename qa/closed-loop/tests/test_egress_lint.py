"""Source lint: every path that sends a request to a cloud model passes through the egress scrubber.

The behaviour of the scrubber is proved in Tests/ZeusCoreTests. This file proves the wiring, so that deleting
one call site (a provider's `send`, the Desktop Copilot gateway) fails a test instead of silently leaking.
Live-session payloads are scrubbed inside the ZeusCore protocol builders and have behaviour tests there.
"""
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[3]
BRAIN = ROOT / "Sources/Zeus/Brain"
ROUTER = BRAIN / "Router.swift"
PROVIDERS = BRAIN / "Providers"
COPILOT = ROOT / "Sources/Zeus/DesktopCopilot/DesktopCopilotAgent.swift"
DIAGNOSTICS = ROOT / "Sources/ZeusCore/Diagnostics/FlightRecorder.swift"
BROWSER_AGENT = ROOT / "Sources/Zeus/BrowserAgent/BrowserAgentRunner.swift"
REWRITER = ROOT / "Sources/Zeus/Dictation/ClaudeRewriter.swift"
EXPLANATION = ROOT / "Sources/Zeus/Explanation/ExplanationProvider.swift"
POINTING = ROOT / "Sources/Zeus/Pointing/PointingProviders.swift"
DECISION = ROOT / "Sources/ZeusCore/Decision/DecisionProvider.swift"


def code(path):
    """Source text without full-line comments, so a call that only appears in a comment does not count."""
    lines = path.read_text(encoding="utf-8").splitlines()
    return "\n".join(line for line in lines if not line.lstrip().startswith("//"))


def body(text, signature):
    """The brace-balanced body that follows the first match of `signature`."""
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


class EgressCallSiteLint(unittest.TestCase):
    def test_every_brain_provider_send_runs_the_request_through_the_guard(self):
        sources = [path for path in [ROUTER, *sorted(PROVIDERS.glob("*.swift"))]
                   if re.search(r":\s*BrainProvider\b", path.read_text(encoding="utf-8"))]
        self.assertEqual(sorted(path.name for path in sources),
                         ["AnthropicAPIProvider.swift", "ClaudeCLIProvider.swift", "OpenAICompatProvider.swift", "Router.swift"],
                         "a new BrainProvider must be added here and call EgressGuard.clean")
        for path in sources:
            send = body(code(path), r"func send\(_ \w+: BrainRequest\)[^{]*\{")
            self.assertIn("EgressGuard.clean(", send, f"{path.name}: send does not call EgressGuard.clean")

    def test_the_cli_engine_provider_scrubs_before_the_prompt_is_written(self):
        text = code(ROUTER)
        send = body(text, r"func send\(_ \w+: BrainRequest\)[^{]*\{")
        guard = send.index("EgressGuard.clean(")
        self.assertLess(guard, send.index("process.arguments"), "scrub must come before the process is configured")
        # The only request an engine process may read is the scrubbed one: the raw parameter is not used after the guard.
        parameter = re.search(r"func send\(_ (\w+): BrainRequest\)", text).group(1)
        after = send[guard:]
        self.assertNotRegex(after.replace("EgressGuard.clean(" + parameter, ""), r"\b" + parameter + r"\.(transcript|systemPrompt|history|activeTab|axSummary)\b",
                            "the unscrubbed parameter is read after the guard")
        # Only a local engine may skip the guard.
        self.assertRegex(send, r"\.ollama")

    def test_the_desktop_copilot_gateway_scrubs_chat_messages_before_the_http_body(self):
        send = body(code(COPILOT), r"func sendChatCompletion\([^{]*\{")
        self.assertIn("EgressGuard.cleanChatMessages(", send, "Desktop Copilot posts tool results and screen text unscrubbed")
        self.assertLess(send.index("EgressGuard.cleanChatMessages("), send.index("JSONSerialization.data("),
                        "the scrub must come before the body is built")

    def test_openai_compat_skips_the_guard_only_for_a_loopback_endpoint(self):
        send = body(code(PROVIDERS / "OpenAICompatProvider.swift"), r"func send\(_ \w+: BrainRequest\)[^{]*\{")
        self.assertIn("isLoopback", send, "the skip must follow the endpoint's address, not a provider id")

    def test_diagnostics_redactor_shares_the_scrubbers_key_and_hex_patterns(self):
        text = DIAGNOSTICS.read_text(encoding="utf-8")
        self.assertIn("SecretPatterns.", text, "the redactor must build its key and hex rules from SecretPatterns")
        self.assertNotIn("access[_-]?token|refresh[_-]?token", text, "a private copy of the key-name rule is back")

    def test_the_browser_agent_scrubs_one_prompt_for_every_brain(self):
        think = body(code(BROWSER_AGENT), r"func think\(_ \w+: BrowserAgentPrompt\)[^{]*\{")
        self.assertIn(".egressScrubbed()", think, "page text reaches a CLI or endpoint brain unscrubbed")
        self.assertLess(think.index(".egressScrubbed()"), think.index("brain.call("))

    def test_the_claude_rewriter_cli_scrubs_what_it_writes_to_stdin(self):
        text = code(REWRITER)
        cli = body(text, r"func rewriteWithCLI\([^{]*\{")
        self.assertRegex(cli, r"Data\(EgressGuard\.cleanText\(prompt")
        self.assertNotRegex(cli, r"Data\(prompt\.utf8\)")

    def test_explanation_and_pointing_requests_share_one_scrubbed_prompt_builder(self):
        builder = body(code(EXPLANATION), r"static func prompt\(for \w+: ExplanationModelRequest\)[^{]*\{")
        self.assertIn("EgressGuard.cleanText(", builder)
        pointing = body(code(POINTING), r"static func request\(_ input: ExplanationModelRequest, key: String, model: String\)[^{]*\{")
        self.assertIn("ExplanationHTTPProvider.prompt(for:", pointing, "the pointing request must use the scrubbed builder")

    def test_the_jev_request_body_is_scrubbed_before_it_is_sent(self):
        decide = body(code(DECISION), r"public func decide\(_ body: SystemOneRequest\)[^{]*\{")
        self.assertIn("EgressScrubber.scrubJSON", decide)
        self.assertLess(decide.index("EgressScrubber.scrubJSON"), decide.index("transport(request)"))


if __name__ == "__main__":
    unittest.main()
