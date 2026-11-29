import SwiftUI
import ZeusCore

/// The hotspot speaks whether a name is set and whether a password is saved. The name and the password stay unspoken.
enum HotspotSetupVoice {
    @MainActor static var speakHotspot: () -> Void = {}
}

/// The hotspot buttons speak whether Save is dim and whether Remove is on the page.
/// Nothing is saved or removed.
enum HotspotButtonVoice {
    @MainActor static var speakButtons: () -> Void = {}
}

/// The lid-closed rule speaks whether it is ready and how many apps freeze. Names stay unspoken, and the rule is not installed.
enum FreezeSetupVoice {
    @MainActor static var speakFreeze: () -> Void = {}
}

/// The admin-rule button speaks Remove, Set up, or Waiting, and whether the freeze list says Done.
/// Nothing is installed or removed.
enum RuleButtonVoice {
    @MainActor static var speakRule: () -> Void = {}
}

/// The freeze-list app buttons speak Remove, and whether Add is on the picker.
/// Nothing is added or removed.
enum AppsButtonVoice {
    @MainActor static var speakApps: () -> Void = {}
}

/// The Insomnia cards speak lid-closed mode, mute, and Low Power Mode. They do not install the rule.
enum InsomniaSetupVoice {
    @MainActor static var speakSetup: () -> Void = {}
    /// The Agents in tmux card speaks the nudge and the wait. It does not send a nudge.
    @MainActor static var speakNudge: () -> Void = {}
}

/// Drafts for the Insomnia page (this toolchain has no SwiftUI `@State` macro).
@MainActor
@Observable
final class InsomniaPageState {
    static let shared = InsomniaPageState()
    var passwordDraft = ""
    var pickerOpen = false
    var running: [InsomniaController.AppChoice] = []
}

/// Settings > Insomnia: the lid-closed admin rule, what happens when the lid closes, the hotspot
/// and agent nudges. Session length, battery and heat rules stay on the Keep awake card in General.
@MainActor
struct InsomniaSettingsPage: View {
    private var insomnia: InsomniaController { .shared }
    private var page: InsomniaPageState { .shared }
    private var ruleReady: Bool { insomnia.setup.isReady }

    var body: some View {
        GSPageHeading(section: .insomnia, subtitle: "Close the lid. Your agents keep working.")
            .padding(.bottom, -GS.cardGap)
        GSCard("Lid-closed mode") {
            HStack {
                Spacer(minLength: 0)
                GlyphButton(symbol: "speaker.wave.2.fill", size: 11, tint: Theme.bolt, label: "Say how Insomnia is set") { InsomniaSetupVoice.speakSetup() }
            }
            GSRow(symbol: "lock.shield", title: "Admin rule", text: insomnia.setup.text) {
                HStack(spacing: 10) {
                    GlyphButton(symbol: "speaker.wave.2.fill", size: 11, tint: Theme.bolt, label: "Say what the admin rule button says") { RuleButtonVoice.speakRule() }
                    GSStatus(ok: insomnia.setup.isReady, text: insomnia.setup.isReady ? "Set up" : "Not set up")
                    if insomnia.setup.isReady {
                        Button("Remove", action: insomnia.uninstallRule).buttonStyle(GSButtonStyle()).disabled(insomnia.setupBusy)
                    } else {
                        Button(insomnia.setupBusy ? "Waiting…" : "Set up", action: insomnia.installRule)
                            .buttonStyle(GSButtonStyle(prominent: true)).disabled(insomnia.setupBusy)
                    }
                }
            }
            if let message = insomnia.setupMessage { GSInfo(text: message) }
            GSInfo(text: "Setup asks macOS for your password once. Zeus never sees it. The rule lets only your account turn lid-closed sleep and Low Power Mode on and off, and sleep comes back on its own if Zeus quits mid-session.")
            GSDetails(text: "Adds \(InsomniaSudoers.path), which lets only your account run exactly four commands: pmset disablesleep 1 and 0, and lowpowermode 1 and 0. It also adds a small launchd agent that puts sleep back within a minute if Zeus quits or crashes mid-session.")
            GSDivider()
            // The next two switches need the admin rule. Without it they wait, read as off and say why.
            GSToggleRow(symbol: "laptopcomputer", title: "Keep working with the lid closed",
                        text: ruleReady ? "Insomnia sessions keep the Mac awake with the lid shut. Ending one, by hand, time, battery or heat, always puts sleep back." : "Needs the admin rule above. Set it up first.",
                        isOn: Binding(get: { insomnia.lidClosedMode && ruleReady }, set: { insomnia.lidClosedMode = $0 }))
                .disabled(!ruleReady).opacity(ruleReady ? 1 : 0.55)
        }
        GSCard("When the lid closes") {
            GSToggleRow(symbol: "speaker.slash", title: "Mute the sound", text: "The volume comes back when you open the lid.",
                        isOn: Binding(get: { insomnia.muteOnClose }, set: { insomnia.muteOnClose = $0 }))
            GSDivider()
            GSToggleRow(symbol: "leaf", title: "Low Power Mode on battery",
                        text: ruleReady ? "Switched on while the lid is closed, and back as it was when the lid opens." : "Needs the admin rule. Set it up first.",
                        isOn: Binding(get: { insomnia.lowPowerOnBattery && ruleReady }, set: { insomnia.lowPowerOnBattery = $0 }))
                .disabled(!ruleReady).opacity(ruleReady ? 1 : 0.55)
            GSDivider()
            HStack {
                Spacer(minLength: 0)
                GlyphButton(symbol: "speaker.wave.2.fill", size: 11, tint: Theme.bolt, label: "Say how the lid-closed rule is set") { FreezeSetupVoice.speakFreeze() }
            }
            GSRow(symbol: "snowflake", title: "Freeze these apps", text: "Paused while the lid is closed, resumed when it opens. Zeus, terminals, editors and agents are never frozen.") {
                HStack(spacing: 8) {
                GlyphButton(symbol: "speaker.wave.2.fill", size: 11, tint: Theme.bolt, label: "Say what the admin rule button says") { RuleButtonVoice.speakRule() }
                GlyphButton(symbol: "speaker.wave.2.fill", size: 11, tint: Theme.bolt, label: "Say what the freeze app button says") { AppsButtonVoice.speakApps() }
                Button(page.pickerOpen ? "Done" : "Add from running apps") {
                    page.running = insomnia.freezableRunningApps()
                    page.pickerOpen.toggle()
                }
                .buttonStyle(GSButtonStyle())
                }
            }
            if insomnia.freezeBundleIDs.isEmpty, !page.pickerOpen {
                GSInfo(text: "No apps yet. Chat apps like Slack or Discord are good picks.")
            }
            ForEach(insomnia.freezeBundleIDs, id: \.self) { id in
                HStack {
                    Text(name(for: id)).font(GS.rowText).foregroundStyle(GS.text).help(id)
                    Spacer()
                    Button("Remove") { insomnia.toggleFreeze(id) }.buttonStyle(GSButtonStyle())
                }
                .padding(.leading, 42).padding(.vertical, 4)
            }
            if page.pickerOpen {
                ForEach(page.running.filter { !insomnia.freezeBundleIDs.contains($0.bundleID) }) { app in
                    HStack {
                        Text(app.name).font(GS.rowText).foregroundStyle(GS.text).help(app.bundleID)
                        Spacer()
                        Button("Add") { insomnia.toggleFreeze(app.bundleID) }.buttonStyle(GSButtonStyle())
                    }
                    .padding(.leading, 42).padding(.vertical, 4)
                }
            }
        }
        GSCard("Hotspot") {
            HStack {
                Spacer(minLength: 0)
                GlyphButton(symbol: "speaker.wave.2.fill", size: 11, tint: Theme.bolt, label: "Say how the hotspot is set") { HotspotSetupVoice.speakHotspot() }
            }
            GSRow(symbol: "personalhotspot", title: "iPhone hotspot", text: "If the network drops while the lid is closed, Zeus tries to join it. macOS needs Location access for Zeus to see Wi-Fi names.") {
                field("iPhone name", text: Binding(get: { insomnia.hotspotSSID }, set: { insomnia.hotspotSSID = $0 }))
            }
            GSDivider()
            GSRow(symbol: "key", title: "Hotspot password", text: insomnia.hasHotspotPassword ? "Saved in your Keychain, never in a file." : "Optional. Kept in your Keychain only; without it Zeus uses the password macOS already knows.") {
                HStack(spacing: 10) {
                    GlyphButton(symbol: "speaker.wave.2.fill", size: 11, tint: Theme.bolt, label: "Say what the hotspot button says") { HotspotButtonVoice.speakButtons() }
                    SecureField(insomnia.hasHotspotPassword ? "Saved" : "Password", text: Binding(get: { page.passwordDraft }, set: { page.passwordDraft = $0 }))
                        .textFieldStyle(.plain)
                        .snapshotSafeText(page.passwordDraft, placeholder: insomnia.hasHotspotPassword ? "Saved" : "Password", secure: true)
                        .font(OB.font(13.5)).foregroundStyle(GS.text)
                        .padding(.horizontal, 10).frame(width: 150, height: 30)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(GS.window))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(GS.buttonStroke, lineWidth: 1))
                        .accessibilityLabel("Hotspot password")
                        .onSubmit(savePassword)
                    Button("Save", action: savePassword).buttonStyle(GSButtonStyle()).disabled(page.passwordDraft.isEmpty)
                    if insomnia.hasHotspotPassword {
                        Button("Remove") { insomnia.saveHotspotPassword("") }.buttonStyle(GSButtonStyle())
                    }
                }
            }
        }
        GSCard("Agents in tmux") {
            HStack {
                Spacer(minLength: 0)
                GlyphButton(symbol: "speaker.wave.2.fill", size: 11, tint: Theme.bolt, label: "Say how the agent nudge is set") { InsomniaSetupVoice.speakNudge() }
            }
            GSToggleRow(symbol: "arrow.uturn.right", title: "Nudge stalled agents", text: "Every 2 minutes Zeus looks at tmux panes running claude, codex, gemini, cursor-agent or node. One that has not changed for the time below gets \"continue\" and Enter, once per stall. Plain shells are never touched.",
                        isOn: Binding(get: { insomnia.nudgeAgents }, set: { insomnia.nudgeAgents = $0 }))
            GSDivider()
            GSRow(symbol: "hourglass", title: "Stalled after", text: "How long a pane must sit still before the nudge.") {
                GSPopup(selection: Binding(get: { "\(insomnia.nudgeMinutes) min" },
                                           set: { insomnia.nudgeMinutes = Int($0.split(separator: " ").first ?? "") ?? 10 }),
                        options: InsomniaController.nudgeChoices.map { "\($0) min" })
            }
        }
    }

    private func savePassword() {
        // Return in an empty field must not remove the saved password; Remove is the only way to delete it.
        guard !page.passwordDraft.isEmpty else { return }
        if insomnia.saveHotspotPassword(page.passwordDraft) { page.passwordDraft = "" }
    }

    private func name(for bundleID: String) -> String {
        page.running.first { $0.bundleID == bundleID }?.name
            ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID).map { FileManager.default.displayName(atPath: $0.path) }
            ?? bundleID
    }

    private func field(_ placeholder: String, text: Binding<String>) -> some View {
        TextField(placeholder, text: text)
            .textFieldStyle(.plain)
            .snapshotSafeText(text.wrappedValue, placeholder: placeholder)
            .font(OB.font(13.5)).foregroundStyle(GS.text)
            .padding(.horizontal, 10).frame(width: 170, height: 30)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(GS.window))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(GS.buttonStroke, lineWidth: 1))
            .accessibilityLabel(placeholder)
    }
}
