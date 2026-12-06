import SwiftUI
import ZeusCore

/// The Privacy card for Touch ID approvals. It does not open the camera, store a secret, or unlock the Mac.
struct GSBiometricUnlockCard: View {
    let presentation: BiometricUnlock.Presentation
    @Binding var isOn: Bool
    var useTouchID: () -> Void = {}
    var cancel: () -> Void = {}

    var body: some View {
        GSCard("Unlock approvals") {
            VStack(alignment: .leading, spacing: 6) {
                Text(presentation.headline)
                    .font(GS.rowTitle)
                    .foregroundStyle(GS.text)
                Text(presentation.body)
                    .font(GS.rowText)
                    .foregroundStyle(GS.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(presentation.camera)
                    .font(GS.rowText)
                    .foregroundStyle(GS.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 12)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(presentation.introductionAccessibility)
            GSDivider()
            GSToggleRow(symbol: "touchid", title: "Use Touch ID for approvals", isOn: $isOn)
            GSDivider()
            GSRow(symbol: presentation.symbol, title: "Status", text: presentation.status)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(presentation.statusAccessibility)
            GSDivider()
            GSRow(symbol: "touchid", title: presentation.primaryTitle) {
                HStack(spacing: 8) {
                    Button(presentation.primaryTitle, action: useTouchID)
                        .buttonStyle(GSButtonStyle(prominent: true))
                        .disabled(!presentation.primaryEnabled)
                    Button(presentation.cancelTitle, action: cancel)
                        .buttonStyle(GSButtonStyle())
                        .disabled(!presentation.cancelEnabled)
                }
            }
        }
    }
}

/// The card on the Privacy page. The switch is off until the owner turns it on. The prompt is the system sheet.
struct GSBiometricUnlockCardHost: View {
    private var store: SettingsStore { SettingsStore.shared }
    @State private var machine = BiometricUnlock.State()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var storedOn: Bool { store.bool(BiometricUnlock.settingID) }

    var body: some View {
        GSBiometricUnlockCard(
            presentation: machine.presentation(reduceMotion: reduceMotion),
            isOn: Binding(get: { storedOn }, set: { on in
                store.set(BiometricUnlock.settingID, on ? "true" : "false")
                align(on)
            }),
            useTouchID: useTouchID,
            cancel: { machine = BiometricUnlock.reduce(machine, .cancel).state })
        .onAppear { align(storedOn) }
        .onChange(of: storedOn) { _, on in align(on) }
    }

    private func align(_ on: Bool) {
        guard machine.enabled != on else { return }
        machine = BiometricUnlock.reduce(machine, .setEnabled(on)).state
    }

    private func useTouchID() {
        let reduced = BiometricUnlock.reduce(machine, .useTouchID)
        machine = reduced.state
        guard reduced.effects.contains(.promptTouchID) else { return }
        Task {
            let outcome = await BiometricSystemPrompt.confirm()
            machine = BiometricUnlock.reduce(machine, .promptFinished(outcome, at: BiometricUnlock.clock(Date()))).state
        }
    }
}

/// Fixed cards for `Zeus --snapshots`. The render never prompts and never reads the Keychain.
enum BiometricUnlockCardFixtures {
    struct Fixture {
        let name: String
        let presentation: BiometricUnlock.Presentation
        let isOn: Bool
    }

    private static func state(_ events: [BiometricUnlock.Event]) -> BiometricUnlock.State {
        events.reduce(into: BiometricUnlock.State()) { state, event in
            state = BiometricUnlock.reduce(state, event).state
        }
    }

    static let all: [Fixture] = {
        let at = "2026-12-06T15:09:00Z"
        let on = BiometricUnlock.Event.setEnabled(true)
        func fixture(_ name: String, _ events: [BiometricUnlock.Event], isOn: Bool) -> Fixture {
            Fixture(name: "biometric-unlock-\(name)",
                    presentation: state(events).presentation(reduceMotion: true),
                    isOn: isOn)
        }
        return [
            fixture("off", [], isOn: false),
            fixture("ready", [on], isOn: true),
            fixture("confirming", [on, .useTouchID], isOn: true),
            fixture("approved", [on, .useTouchID, .promptFinished(.approved, at: at)], isOn: true),
            fixture("low-light", [on, .camera(.lowLight, at: at)], isOn: true),
            fixture("locked", [on] + Array(repeating: .camera(.timeout, at: at), count: BiometricUnlock.failureLimit), isOn: true),
            fixture("unavailable", [on, .useTouchID, .promptFinished(.unavailable, at: at)], isOn: true),
        ]
    }()
}
