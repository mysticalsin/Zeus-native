import SwiftUI
import ZeusCore

/// Settings → Assistant. Shows why each permission exists and how to recover it.
/// Nothing here starts the microphone, the camera, or a screen capture.
struct AssistantIntegrationCard: View {
    var body: some View {
        let fallback = AssistantPresence.make(
            turn: .init(), input: .init(), hasHardwareNotch: false, onExternalDisplay: true)
        let typing = UserDefaults.standard.object(forKey: "assistant.typingWithoutMicrophone") as? Bool
            ?? AssistantOnboardingGuide.reduce(.init(), .denyPermission).typingAvailable
        let shortcut = UserDefaults.standard.string(forKey: "opt.explanation.shortcut") ?? "Command-Shift-Space"
        let shortcutScope = AssistantHotkey(chord: shortcut, scope: .appLocal)
        GlassCard(title: "Talk, type, and permissions") {
            GlassRow(title: "Typing stays available",
                     note: typing
                        ? "Skipping or denying the microphone still leaves the composer. Talk starts only when you ask, and only after capture is actually on."
                        : "Typing is unavailable.") { EmptyView() }
            GlassDivider()
            GlassRow(title: "Displays without a notch",
                     note: "The compact surface uses a \(fallback.layout.rawValue) on a Mac without a notch and on an external display. It does not say it is listening while the microphone is off.") {
                EmptyView()
            }
            GlassDivider()
            GlassRow(title: "Shortcuts",
                     note: "\(shortcut) is \(shortcutScope.needsInputMonitoring ? "global and may need Input Monitoring" : "in-app and does not need Input Monitoring"). It activates once per press. A conflict is named instead of firing twice. Replay setup from Settings → General → Run setup again.") {
                EmptyView()
            }
            ForEach(AssistantPermissionGuide.rows(), id: \.kind.rawValue) { row in
                GlassDivider()
                GlassRow(title: AssistantPermissionGuide.pane(row.kind), note: "\(row.why) \(row.recovery)") { EmptyView() }
            }
        }
    }
}
