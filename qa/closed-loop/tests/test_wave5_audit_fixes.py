#!/usr/bin/env python3
"""Closed-loop regression guards for Wave 5 deep-audit fixes."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[3]


def read(rel: str) -> str:
    return (ROOT / rel).read_text(encoding="utf-8")


class Wave5AuditFixTests(unittest.TestCase):
    def test_openai_keychain_account_uses_canonical_case(self):
        for rel in ("Sources/Zeus/Brain/Router.swift", "Sources/Zeus/Brain/KeyDownWarmer.swift"):
            text = read(rel)
            self.assertNotIn('"assistant.key.openai"', text, rel)
            self.assertIn("AssistantAccount.Provider.openAI.account", text, rel)
        self.assertIn('nonisolated var account: String', read("Sources/Zeus/App/Licensing.swift"))

    def test_voice_speak_replies_gates_model_and_explain_paths(self):
        vtc = read("Sources/Zeus/App/VoiceTurnController.swift")
        self.assertGreaterEqual(vtc.count('SettingsStore.shared.bool("voice.speakReplies")'), 7)
        self.assertIn('let shouldSpeak = SettingsStore.shared.bool("voice.speakReplies")', vtc)
        self.assertIn('guard SettingsStore.shared.bool("voice.speakReplies") else { onStart?(); return true }', vtc)

    def test_kokoro_voice_and_speed_honored_in_automatic_mode(self):
        speaker = read("Sources/Zeus/Voice/Speaker.swift")
        self.assertIn("settings.kokoroVoice.isEmpty ? UltronCloudVoice.kokoroVoice : settings.kokoroVoice", speaker)
        self.assertIn("let speed = settings.kokoroSpeed", speaker)

    def test_voice_providers_card_falls_back_to_selected_provider(self):
        card = read("Sources/Zeus/Settings/VoiceProvidersCard.swift")
        self.assertIn("private var activeProviderID: String?", card)
        self.assertIn("guard let id = activeProviderID else { return }", card)

    def test_wake_word_pauses_during_live_voice_sessions(self):
        wake = read("Sources/Zeus/Voice/WakeWordController.swift")
        self.assertIn("OpenAILiveController.shared.isRunning", wake)
        self.assertIn("GeminiLiveController.shared.isRunning", wake)

    def test_claude_hooks_include_post_tool_use_and_notification(self):
        installer = read("Sources/Zeus/Agents/ClaudeHookInstaller.swift")
        self.assertIn('("PostToolUse", "*", false)', installer)
        self.assertIn('("Notification", "", false)', installer)

    def test_entitlements_declare_calendars_and_location(self):
        ent = read("Resources/Zeus.entitlements")
        self.assertIn("com.apple.security.personal-information.calendars", ent)
        self.assertIn("com.apple.security.personal-information.location", ent)

    def test_integrations_disconnect_reachable_and_gemini_mcp_guarded(self):
        page = read("Sources/Zeus/Settings/GSAIConnectionsPage.swift")
        self.assertIn("let geminiMissing = !AgentHookInstaller.isAvailable(.gemini)", page)
        self.assertIn(".disabled(geminiMissing)", page)
        self.assertIn("if model.canDisconnect(provider)", page)
        self.assertNotIn("else if model.canDisconnect(provider)", page)

    def test_settings_store_proactive_and_todo_import_guards(self):
        store = read("Sources/Zeus/App/SettingsStore.swift")
        self.assertIn('"proactive.brief", "proactive.nudges"', store)
        self.assertNotIn('"proactive.morningBrief"', store)
        self.assertIn('"todo.reminders"', store)
        self.assertNotIn("OB.denied", read("Sources/Zeus/Settings/GSExtraFeatureCards.swift"))

    def test_codex_home_and_launch_hook_refresh_for_all_agents(self):
        self.assertIn('environment["CODEX_HOME"]', read("Sources/Zeus/Agents/OtherAgents.swift"))
        app = read("Sources/Zeus/App/AppDelegate.swift")
        self.assertIn("AgentHookConfig.Agent.allCases.contains(where: AgentHookInstaller.isInstalled)", app)
        self.assertIn("Preferences.shared.onMenuBarIconChange", app)

    def test_quick_todo_default_does_not_collide_with_polyglot(self):
        extra = read("Sources/Zeus/App/ExtraPreferences.swift")
        self.assertNotIn("?? .controlOptionT", extra)
        self.assertIn("?? .optionCommandT", extra)
        self.assertIn('label: "Quick to-do shortcut"', read("Sources/Zeus/Settings/GlanceSettingsPages.swift"))

    def test_restored_settings_cards_and_no_stale_memory_references(self):
        features = read("Sources/Zeus/Settings/GSFeaturesPage.swift")
        for card in ("GSModelRouterCard()", "GSRoutinesCard()", "GSProactiveCard()", "GSTodoSettingsCard()", "GSStickiesQuickCard()"):
            self.assertIn(card, features)
        self.assertIn("GSAgentBehaviorCard()", read("Sources/Zeus/Settings/GSAIConnectionsPage.swift"))
        self.assertIn("Restore clipboard after pasting", read("Sources/Zeus/Settings/GSDictationPage.swift"))
        self.assertIn("Search settings", read("Sources/Zeus/Settings/GlanceSettingsWindow.swift"))
        for rel in (
            "Sources/ZeusCore/BrainCapture.swift",
            "Sources/ZeusCore/Wiki/WikiExportModels.swift",
            "Sources/Zeus/Stickies/BrainCaptureWindow.swift",
            "Sources/Zeus/TopBar/TodoPage.swift",
            "Sources/Zeus/Wiki/WikiMCPExport.swift",
        ):
            text = read(rel)
            self.assertNotIn("Settings › Memory", text, rel)
            self.assertNotIn("Settings > Memory", text, rel)

    def test_extension_chrome_audio_and_packaging_guards(self):
        self.assertIn("detachDevice()", read("Sources/Zeus/Chrome/ChromeOutputActivity.swift"))
        sw = read("extension/src/sw.ts")
        self.assertIn(".catch(done)", sw)
        self.assertIn("(!port || !hostInfo)", sw)
        self.assertIn("crates/zeus-utils/Cargo.lock", read("scripts/build-visual-lib.sh"))
        self.assertIn("npm is required to build extension/dist", read("scripts/bundle.sh"))
        self.assertIn('SetFile -a C "$STAGE/image"', read("scripts/package.sh"))


if __name__ == "__main__":
    unittest.main()
