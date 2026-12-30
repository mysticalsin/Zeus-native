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
RESEARCH = ROOT / "Sources/Zeus/Research/ResearchRunner.swift"
CLOUD_SPEECH = ROOT / "Sources/Zeus/Dictation/CloudSpeechEngines.swift"
SOURCES = ROOT / "Sources"

# Every Swift file that opens a socket, spawns a process, sets an HTTP body or calls `oneShot(` must be listed here,
# so a new raw send fails this lint until someone decides whether it can carry user text.
#   scrubbed   the file itself calls the scrubber (the marker must appear in it)
#   upstream   its input is scrubbed by the named caller before it gets here
#   local      stays on this Mac (a local server, a local tool) or carries no user text
#   known-limit audio or speech that leaves the Mac and is out of this lane
SCRUBBED, UPSTREAM, LOCAL, LIMIT = "scrubbed", "upstream", "local", "known-limit"
SEND_SITES = {
    "Zeus/Brain/Providers/AnthropicAPIProvider.swift": (SCRUBBED, "EgressGuard.clean("),
    "Zeus/Brain/Providers/ClaudeCLIProvider.swift": (SCRUBBED, "EgressGuard.clean("),
    "Zeus/Brain/Providers/OpenAICompatProvider.swift": (SCRUBBED, "EgressGuard.clean("),
    "Zeus/Brain/Router.swift": (SCRUBBED, "EgressGuard.clean("),
    "Zeus/Brain/Providers/PersistentClaudeSession.swift": (UPSTREAM, "ClaudeCLIProvider.send cleans the request first"),
    "Zeus/BrowserAgent/BrowserAgentRunner.swift": (SCRUBBED, ".egressScrubbed()"),
    "Zeus/DesktopCopilot/DesktopCopilotAgent.swift": (SCRUBBED, "EgressGuard.cleanChatMessages("),
    "Zeus/Dictation/ClaudeRewriter.swift": (SCRUBBED, "EgressGuard.cleanText("),
    "Zeus/Dictation/CloudSpeechEngines.swift": (SCRUBBED, "EgressScrubber.outbound("),
    "Zeus/Explanation/ExplanationProvider.swift": (SCRUBBED, "EgressGuard.cleanText("),
    "Zeus/Pointing/PointingProviders.swift": (UPSTREAM, "builds its text with ExplanationHTTPProvider.prompt"),
    "Zeus/Research/ResearchRunner.swift": (SCRUBBED, "EgressGuard.cleanText("),
    "ZeusCore/Decision/DecisionProvider.swift": (SCRUBBED, "EgressScrubber.scrubJSON"),
    "ZeusCore/Voice/GeminiAudioStudio.swift": (SCRUBBED, "EgressScrubber.outbound("),
    "Zeus/Voice/GeminiLiveSession.swift": (UPSTREAM, "payloads come from the scrubbing ZeusCore protocol builders"),
    "Zeus/Voice/OpenAILiveSession.swift": (UPSTREAM, "payloads come from the scrubbing ZeusCore protocol builders"),
    "Zeus/Affordance/ScriptRunner.swift": (LOCAL, "runs a reviewed AppleScript with osascript on this Mac"),
    "Zeus/Affordance/ShortcutsBridge.swift": (LOCAL, "runs the user's own Shortcut by name on this Mac"),
    "Zeus/Brain/SpotlightClient.swift": (LOCAL, "mdfind on this Mac"),
    "Zeus/Brain/CLILocator.swift": (LOCAL, "locates installed CLIs"),
    "Zeus/App/PermissionSweepRunner.swift": (LOCAL, "permission probes"),
    "Zeus/BrowserAgent/BrowserUseSetup.swift": (LOCAL, "installs the browser tool"),
    "Zeus/BrowserAgent/MCPStdioClient.swift": (LOCAL, "local MCP child; its calls come from the scrubbed brain"),
    "Zeus/DesktopCopilot/DesktopCopilotExecutor+Input.swift": (LOCAL, "local input events"),
    "Zeus/Integrations/AIConnectActions.swift": (LOCAL, "sign-in helpers"),
    "Zeus/Integrations/Beamer/BeamerService.swift": (LOCAL, "local helper process"),
    "Zeus/Intelligence/KevSidecarController.swift": (LOCAL, "local Kev sidecar"),
    "Zeus/Intent/SpotifyPlayer.swift": (LOCAL, "local player control"),
    "Zeus/Prompter/PresenterNotesController.swift": (LOCAL, "osascript and unzip on local files"),
    "Zeus/Terminal/TerminalLauncher.swift": (LOCAL, "opens a local terminal"),
    "Zeus/TopBar/CommandBarController.swift": (LOCAL, "runs the user's own local script"),
    "Zeus/TopBar/FanControlController.swift": (LOCAL, "local hardware"),
    "Zeus/TopBar/KeyboardUtilityController.swift": (LOCAL, "local hardware"),
    "Zeus/TopBar/SystemTelemetrySampler.swift": (LOCAL, "local telemetry"),
    "Zeus/TopBar/TopBarProcessRunner.swift": (LOCAL, "local tools"),
    "Zeus/TopBar/WindowUtilitiesController.swift": (LOCAL, "local windows"),
    "Zeus/Watch/ZeusWatchRunner.swift": (LOCAL, "local test runner"),
    "Zeus/Voice/KokoroWorkerSession.swift": (LOCAL, "local speech worker"),
    "Zeus/Voice/ElevenLabsVoice.swift": (LIMIT, "TTS"),
    "Zeus/Voice/GoogleCloudTTSVoice.swift": (LIMIT, "TTS"),
    "Zeus/Voice/VoiceDesigner.swift": (LIMIT, "TTS voice design"),
    "ZeusCore/Voice/GeminiTTSRequest.swift": (LIMIT, "TTS"),
    "ZeusCore/Voice/OpenAITTSRequest.swift": (LIMIT, "TTS"),
    "ZeusCore/Dictation/CloudTranscription.swift": (LIMIT, "speech audio"),
    "ZeusCore/Dictation/CohereTranscription.swift": (LIMIT, "speech audio"),
    "ZeusCore/Providers/ProviderHTTP.swift": (LIMIT, "generic HTTP used by the TTS adapters"),
    "ZeusCore/Connections/AIProviders.swift": (LOCAL, "key validation calls, no user text"),
    "ZeusCore/Decision/OllamaDecision.swift": (LOCAL, "loopback Ollama"),
    "ZeusCore/Diagnostics/FlightRecorder.swift": (LOCAL, "local log and process probes; holds the redactor"),
    "ZeusCore/BoundedSubprocess.swift": (LOCAL, "bounded local subprocess helper"),
    "Zeus/Brain/CLIHelpProbe.swift": (LOCAL, "runs a CLI's --help and --version; no person text"),
    "Zeus/Agents/AgentCardsUI.swift": (LOCAL, "NSAppleScript on local apps"),
    "Zeus/Agents/AgentHub.swift": (LOCAL, "NSAppleScript on local apps"),
    "Zeus/TopBar/ArtworkStore.swift": (LOCAL, "NSAppleScript reading local artwork"),
    "Zeus/Dictation/CohereSpeechEngines.swift": (LIMIT, "speech audio"),
    "Zeus/Integrations/AIConnections.swift": (LOCAL, "sign-in and endpoint probes, no user text"),
    "Zeus/TopBar/CaptureEditorController.swift": (LIMIT, "user-started upload of a capture file (screenshots are out of scope)"),
    "Zeus/Voice/GeminiTTSVoice.swift": (LIMIT, "TTS"),
    "Zeus/Voice/GeminiVoiceStudio.swift": (LIMIT, "TTS voice studio"),
    "Zeus/Voice/LocalPython.swift": (LOCAL, "local speech worker"),
    "Zeus/Voice/OpenAITTSVoice.swift": (LIMIT, "TTS"),
    "Zeus/Voice/Speaker.swift": (LIMIT, "TTS"),
    "Zeus/Voice/TTSHTTP.swift": (LIMIT, "TTS reachability"),
    "Zeus/Voice/VoicePreview.swift": (LIMIT, "TTS preview"),
    "Zeus/Voice/VoiceSettings.swift": (LIMIT, "TTS settings and voice lists"),
    "ZeusCore/Brain/OllamaHTTPProbe.swift": (LOCAL, "loopback Ollama probe"),
    "ZeusCore/Connections/AnyLLMEndpointPolicy.swift": (LOCAL, "the no-redirect transport helper itself"),
    "ZeusCore/Decision/KevDecision.swift": (UPSTREAM, "its transport serves SystemOneClient.decide, which scrubs the body"),
    "ZeusCore/Providers/VoiceQualityPreset.swift": (LIMIT, "TTS"),
    "ZeusCore/Updates/UpdateAvailability.swift": (LOCAL, "update check, no user text"),
    "ZeusFling/FlingChannel.swift": (LOCAL, "Mac-to-Mac peer transfer on the local network"),
    "ZeusFling/FlingEndpoint.swift": (LOCAL, "Mac-to-Mac peer transfer on the local network"),
    "ZeusFling/FlingPairSession.swift": (LOCAL, "Mac-to-Mac peer transfer on the local network"),
    "ZeusFling/FlingSendSession.swift": (LOCAL, "Mac-to-Mac peer transfer on the local network"),
    "ZeusCore/Insomnia/InsomniaCommands.swift": (LOCAL, "local power commands"),
    "ZeusCore/License/LicenseServerClient.swift": (LOCAL, "licence key exchange, no user text"),
}
SEND_PATTERN = re.compile(r"httpBody|Process\(\)|webSocketTask|oneShot\(|posix_spawn|upload\(for:|\.data\(for:|NWConnection|NSAppleScript|\b\w*(?:[pP]rocess|proc|child)\.run\(")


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
        # The process is configured in `launch`, which runs after the help probe: it is handed the scrubbed request.
        self.assertLess(guard, send.index("launch(request,"), "scrub must come before the launch")
        launch = body(text, r"private func launch\(_ request: BrainRequest[^{]*\{")
        self.assertIn("process.arguments", launch)
        self.assertNotRegex(launch, r"\boriginal\b", "the launch reads the unscrubbed request")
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

    def test_the_research_question_is_scrubbed_before_it_reaches_a_cli(self):
        research = body(code(RESEARCH), r"private func research\(question: String, depth: ResearchDepth, restricted: Bool\)[^{]*\{")
        self.assertIn("EgressGuard.cleanText(", research, "the research question goes to Claude or Gemini as an argument")
        self.assertLess(research.index("EgressGuard.cleanText("), research.index("oneShot("))

    def test_a_dictation_prompt_with_a_secret_is_not_rewritten(self):
        rewrite = body(code(REWRITER), r"static func rewrite\(_ prompt: String[^{]*\{")
        self.assertIn("withholds(prompt)", rewrite, "a hidden secret must never be pasted into the user's document")
        self.assertLess(rewrite.index("withholds(prompt)"), rewrite.index("rewriteWith"))

    def test_the_cloud_dictation_vocabulary_is_scrubbed(self):
        self.assertGreaterEqual(code(CLOUD_SPEECH).count("EgressScrubber.outbound("), 2)

    def test_a_loopback_desktop_copilot_gateway_is_not_scrubbed(self):
        send = body(code(COPILOT), r"private func sendChatCompletion\([^{]*\{")
        self.assertIn("isLoopback", send)
        self.assertLess(send.index("isLoopback"), send.index("cleanChatMessages("))

    def test_every_raw_send_site_is_listed_and_every_scrubbed_one_still_scrubs(self):
        found = set()
        for path in SOURCES.rglob("*.swift"):
            if SEND_PATTERN.search(code(path)):
                found.add(path.relative_to(SOURCES).as_posix())
        self.assertEqual(sorted(found - set(SEND_SITES)), [],
                         "new file sends text out: add it to SEND_SITES as scrubbed, upstream, local or known-limit")
        self.assertEqual(sorted(set(SEND_SITES) - found), [], "listed file no longer sends anything: remove it from SEND_SITES")
        for name, (kind, marker) in SEND_SITES.items():
            if kind == SCRUBBED:
                self.assertIn(marker, code(SOURCES / name), f"{name} no longer scrubs")

    def test_a_loopback_gateway_call_never_follows_a_redirect(self):
        live = body(code(COPILOT), r"static func liveTransport\([^{]*\{")
        self.assertIn("AnyLLMHTTPTransport.data(for:", live, "a 307 would carry the unscrubbed body off this Mac")
        perform = body(code(COPILOT), r"private func performHTTP\([^{]*\{")
        self.assertNotIn("URLSession.shared", perform)
        self.assertIn("liveTransport(", perform)


if __name__ == "__main__":
    unittest.main()
