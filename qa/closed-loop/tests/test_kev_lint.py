"""Source and lifecycle lint for local/self-hosted Kev integration."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[3]
CORE_KEV = ROOT / "Sources/ZeusCore/Decision/KevDecision.swift"
DECISION = ROOT / "Sources/ZeusCore/Decision/DecisionProvider.swift"
SIDECAR = ROOT / "Sources/Zeus/Intelligence/KevSidecarController.swift"
CENTER = ROOT / "Sources/Zeus/Intelligence/IntelligenceCenter.swift"
LEGACY_SETTINGS = ROOT / "Sources/Zeus/Intelligence/IntelligenceSettings.swift"
ENGINE_PAGE = ROOT / "Sources/Zeus/Settings/GSEnginePage.swift"
APP_DELEGATE = ROOT / "Sources/Zeus/App/AppDelegate.swift"


def strip_trailing_comment(line):
    if "//" not in line:
        return line
    in_string = False
    escaped = False
    for index, char in enumerate(line):
        if in_string:
            if escaped:
                escaped = False
            elif char == "\\":
                escaped = True
            elif char == '"':
                in_string = False
        elif char == '"':
            in_string = True
        elif char == "/" and line[index + 1:index + 2] == "/":
            return line[:index]
    return line


def code_lines(path):
    return [
        (n, line)
        for n, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1)
        if not line.lstrip().startswith("//")
    ]


class KevIntegrationLint(unittest.TestCase):
    def test_kev_defaults_disabled_and_never_runs_at_launch(self):
        # Kev must stay opt-in: default false, and IntelligenceCenter.init never probes, installs, or starts Kev.
        core_text = CORE_KEV.read_text(encoding="utf-8")
        self.assertIn("enabled: Bool = false", core_text)
        center_text = CENTER.read_text(encoding="utf-8")
        init_start = center_text.index("private init()")
        init_end = center_text.index("#if DEBUG", init_start)
        init_body = center_text[init_start:init_end]
        for forbidden in ("refreshStatus(", "probeNow(", "install(", ".start(", "KevDecision.probe"):
            self.assertNotIn(forbidden, init_body, f"{forbidden} must not run during app launch")

    def test_kev_never_installs_from_pypi_or_binds_all_interfaces(self):
        # `pip install kev` installs an unrelated PyPI package, and the local sidecar must bind only 127.0.0.1.
        for path in (CORE_KEV, SIDECAR):
            code = "\n".join(line for _, line in code_lines(path))
            self.assertNotRegex(code, r"pip\s+install\s+kev\b", str(path))
            self.assertNotIn('"0.0.0.0"', code, str(path))
        core_code = "\n".join(line for _, line in code_lines(CORE_KEV))
        self.assertIn('"--host", "127.0.0.1"', core_code)
        self.assertIn("AnyLLMEndpointPolicy.permits", core_code)

    def test_sidecar_uses_safe_pipe_tail_nonisolated_handlers_and_clean_quit_hook(self):
        # Swift 6 traps if Process/FileHandle background callbacks inherit @MainActor isolation,
        # and closing a FileHandle across threads against a live readabilityHandler can raise ObjC exceptions.
        sidecar_text = SIDECAR.read_text(encoding="utf-8")
        self.assertIn("private nonisolated static func attachProcessHandlers(", sidecar_text)
        self.assertIn("withTaskCancellationHandler", sidecar_text)
        self.assertNotIn("fileHandleForReading.close()", sidecar_text)
        self.assertIn("KevSidecarController.shared.shutdown()", APP_DELEGATE.read_text(encoding="utf-8"))
        # No em dashes in user-facing Kev strings (preserving URL literals containing `//`).
        for path in (CORE_KEV, SIDECAR, CENTER, LEGACY_SETTINGS, ENGINE_PAGE):
            for n, line in code_lines(path):
                code = strip_trailing_comment(line)
                self.assertNotIn("\u2014", code, f"{path.name}:{n} contains em dash")

    def test_router_order_puts_kev_before_paid_jev_and_guards_post_timeout_billing(self):
        decision_code = "\n".join(line for _, line in code_lines(DECISION))
        decide_body = decision_code[decision_code.index("public func decide("):]
        self.assertIn("(constrained && kevIsLocal) ? nil : kev", decide_body)
        self.assertIn("guard !expired.isExpired else { return nil }", decide_body)
        self.assertLess(decide_body.index("if let kev,"), decide_body.index("if let paid ="))
        self.assertLess(decide_body.index("if let paid ="), decide_body.index("if let ollama,"))

    def test_engine_page_preserves_jev_voice_hooks_and_snapshot_safe_fields(self):
        page_text = ENGINE_PAGE.read_text(encoding="utf-8")
        for token in (
            "JevSetupVoice",
            "JevButtonVoice",
            "JevKeyVoice",
            "LimitButtonVoice",
            'accessibilityIdentifier("settings.engine.jevLimit")',
            'accessibilityIdentifier("settings.engine.kevEnabled")',
            'accessibilityIdentifier("settings.engine.kevEndpoint")',
            ".snapshotSafeText(page.kevEndpointDraft",
            ".snapshotSafeText(page.kevKeyDraft",
        ):
            self.assertIn(token, page_text)


if __name__ == "__main__":
    unittest.main()
