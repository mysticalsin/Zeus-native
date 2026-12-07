#!/usr/bin/env python3
"""Closed-loop regression guards for Wave 7 (HeyClicky, Pointing, Walkthrough & Whiteboard)."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[3]


def read(rel: str) -> str:
    return (ROOT / rel).read_text(encoding="utf-8")


class Wave7HeyClickyPointingTests(unittest.TestCase):
    def test_pointing_probe_stays_on_main_actor_and_checks_live_secure_focus(self):
        probe = read("Sources/Zeus/Pointing/PointingTargetProbe.swift")
        self.assertIn("@MainActor static func focusedInputFrame()", probe)
        self.assertIn("@MainActor static func isFocusedElementSecure() -> Bool", probe)
        self.assertIn("DriveStep.looksSecret(", probe)

        controller = read("Sources/Zeus/Pointing/PointingController.swift")
        self.assertIn("await MainActor.run { PointingTargetProbe.focusedInputFrame() }", controller)
        self.assertNotIn("Task.detached(priority: .userInitiated) { PointingTargetProbe.focusedInputFrame() }", controller)
        self.assertIn("services.isFocusedSecure()", controller)
        self.assertIn("confirmationCard.showURLConfirmation(", controller)
        self.assertIn("undoClipboardWrite()", controller)
        self.assertIn("PointingSessionMemory(", controller)
        self.assertIn("GuidancePrivacyLog.entry(", controller)

        card = read("Sources/Zeus/Pointing/PointingConfirmationCard.swift")
        self.assertIn("func showURLConfirmation(", card)
        self.assertIn("!PointingTargetProbe.isFocusedElementSecure()", card)

    def test_heyclicky_overlays_registered_in_zeus_window_sharing(self):
        sharing = read("Sources/Zeus/App/ZeusWindowSharing.swift")
        self.assertIn("ExplanationSurfaceBridge.shared?.applyScreenSharePolicy(visibleInShare: visible)", sharing)
        self.assertIn("PointingSurfaceBridge.shared?.applyScreenSharePolicy(visibleInShare: visible)", sharing)
        self.assertIn("CursorPresenceController.shared.applyScreenSharePolicy(visibleInShare: visible)", sharing)
        self.assertIn("WhiteboardGlassOverlay.shared.applyScreenSharePolicy(visibleInShare: visible)", sharing)

    def test_whiteboard_glass_derives_real_display_frame_and_wires_scene_store(self):
        wb = read("Sources/Zeus/Whiteboard/WhiteboardGlassOverlay.swift")
        self.assertNotIn("displayID: 1, globalX: Double(panel.frame.origin.x), globalY: Double(panel.frame.origin.y),\n                               width: Double(panel.frame.width), height: Double(panel.frame.height), backingScale: 2", wb)
        self.assertIn("screenUnderPointer()", wb)
        self.assertIn("WhiteboardSceneStore.save(", wb)
        self.assertIn("WhiteboardSceneStore.load(", wb)
        self.assertIn("WhiteboardSceneLink.present(", wb)
        self.assertIn("WhiteboardSceneLink.sync(", wb)
        self.assertIn("func clearTurnMarks()", wb)

    def test_walkthrough_controller_wires_walkthrough_machine(self):
        wt = read("Sources/Zeus/Mac/WalkthroughController.swift")
        self.assertIn("WalkthroughMachine.State", wt)
        self.assertIn("WalkthroughMachine.reduce(", wt)
        self.assertIn("func pause()", wt)
        self.assertIn("func resume()", wt)
        self.assertIn("func skip()", wt)
        self.assertIn("func regroundCurrentStep()", wt)

        core_wt = read("Sources/ZeusCore/Mac/Walkthrough.swift")
        for cmd in ('"pause"', '"resume"', '"skip"'):
            self.assertIn(cmd, core_wt)

    def test_bounded_sse_speech_marker_alignment_and_output_recovery(self):
        provider = read("Sources/Zeus/Explanation/ExplanationProvider.swift")
        self.assertIn("ExplanationOffMainSSEReader(", provider)
        self.assertNotIn("bufferingPolicy: .unbounded", provider)

        pointing_providers = read("Sources/Zeus/Pointing/PointingProviders.swift")
        self.assertNotIn("bufferingPolicy: .unbounded", pointing_providers)
        self.assertIn("ExplanationProviderError.localEndpointRequired", pointing_providers)
        self.assertIn("private let localOnly: () -> Bool", pointing_providers)

        audio = read("Sources/Zeus/Explanation/ExplanationAudio.swift")
        self.assertIn("private nonisolated static func writeUtterance(", audio)
        self.assertIn("toBufferCallback: receive", audio)
        self.assertIn("SystemSpeechMarkerAlignment.sentenceWordMarks(", audio)
        self.assertIn("PointingFailureRecovery()", audio)
        self.assertIn("DefaultOutputWatch.shared.subscribe", audio)
        self.assertIn("emittedHighWaterPosition", audio)

        guidance = read("Sources/Zeus/Overlay/GuidanceOverlayController.swift")
        self.assertIn("OverlaySampleClock", guidance)
        self.assertIn("clock.bargeIn()", guidance)

        speech_in = read("Sources/Zeus/Voice/SpeechInput.swift")
        self.assertIn("result.bestTranscription.segments", speech_in)

    def test_heyclicky_settings_exposed_and_opt_in_guarded(self):
        features = read("Sources/Zeus/Settings/GSFeaturesPage.swift")
        for token in (
            '"presence.nearCursor"',
            '"annotate.enabled"',
            '"pointing.memory.enabled"',
            '"explanation.localOnly"',
            "ShortcutConflicts.pointingWarnings(",
            "PointingSessionMemoryBridge",
            "WhiteboardGlassOverlay.shared.toggle()",
            "ExplanationSystemVoices.installed()",
        ):
            self.assertIn(token, features)

        annotation = read("Sources/Zeus/Mac/AnnotationController.swift")
        self.assertIn("SettingsStore.shared.bool(Self.enabledKey)", annotation)
        self.assertNotIn('UserDefaults.standard.object(forKey: Self.enabledKey) as? Bool ?? true', annotation)

        explain_cards = read("Sources/Zeus/App/ExplainCards/VoiceTurnExplainCards2.swift")
        self.assertIn("SettingsStore.shared.bool(AnnotationController.enabledKey)", explain_cards)

        settings_view = read("Sources/Zeus/App/SettingsView.swift")
        self.assertIn("SettingsStore.shared.boolBinding(AnnotationController.enabledKey)", settings_view)
        self.assertNotIn("@AppStorage(AnnotationController.enabledKey) private var annotateEnabled = true", settings_view)

        catalog = read("Sources/Zeus/App/SettingsCatalog.swift")
        for key in ('"explanation.localOnly"', '"pointing.memory.enabled"', '"annotate.enabled"'):
            self.assertIn(key, catalog)
            line = next(l for l in catalog.splitlines() if f"id: {key}" in l)
            self.assertIn('defaultValue: "false"', line, key)

        app = read("Sources/Zeus/App/AppDelegate.swift")
        self.assertIn("providers.speech.onFallback =", app)
        self.assertIn("PointingSurfaceBridge.shared = pointing", app)
        self.assertIn("ExplanationSurfaceBridge.shared = controller", app)
        self.assertIn("WhiteboardGlassOverlay.shared.clearTurnMarks()", app)


if __name__ == "__main__":
    unittest.main()
