import SwiftUI
import ZeusCore

/// Touch ID for approvals. The status word is replaced in place. Nothing scales or travels.
struct GSBiometricApprovalCard: View {
    let card: BiometricApprovalCard
    @Binding var isOn: Bool

    var body: some View {
        GSCard("Touch ID for approvals") {
            GSToggleRow(symbol: "touchid", title: "Touch ID for approvals",
                        text: "Confirm an approval with Touch ID or Apple Watch.",
                        detail: "Off until you turn it on.",
                        isOn: $isOn)
            GSDivider()
            GSRow(symbol: card.statusSymbol, title: "Status") {
                Text(card.statusWord)
                    .font(GS.rowTitle)
                    .foregroundStyle(GS.text)
                    .accessibilityLabel("Approval check: \(card.statusWord)")
            }
            GSInfo(text: card.explanation)
            GSInfo(text: card.detail)
        }
    }
}

/// The Privacy card. The switch is stored with the other settings. The lock lives for this session.
struct GSBiometricApprovalCardHost: View {
    private var session: BiometricApprovalSession { .shared }
    private var store: SettingsStore { .shared }

    var body: some View {
        let on = store.bool(BiometricApproval.settingID)
        // Snapshots stay on the fixed Off card. They do not ask LocalAuthentication.
        let sensor: BiometricSensor = TopBarStyle.isSnapshot ? .none : LocalAuthenticationApproval.sensor()
        let locked = TopBarStyle.isSnapshot ? false : session.gate.locked
        let asking = TopBarStyle.isSnapshot ? false : session.gate.askingID != nil
        GSBiometricApprovalCard(
            card: BiometricApprovalCard.make(isOn: on, sensor: sensor, locked: locked, asking: asking),
            isOn: Binding(
                get: { store.bool(BiometricApproval.settingID) },
                set: { store.set(BiometricApproval.settingID, $0 ? "true" : "false"); session.setEnabled($0) }))
    }
}

/// Fixed cards for `Zeus --snapshots`. They do not call LocalAuthentication.
enum BiometricApprovalCardFixtures {
    struct Fixture {
        let name: String
        let card: BiometricApprovalCard
        let isOn: Bool
    }

    static let all: [Fixture] = [
        Fixture(name: "biometric-approval-off", card: .make(isOn: false, sensor: .touchID, locked: false, asking: false), isOn: false),
        Fixture(name: "biometric-approval-touch", card: .make(isOn: true, sensor: .touchID, locked: false, asking: false), isOn: true),
        Fixture(name: "biometric-approval-locked", card: .make(isOn: true, sensor: .touchID, locked: true, asking: false), isOn: true),
        Fixture(name: "biometric-approval-unavailable", card: .make(isOn: true, sensor: .faceIDReported, locked: false, asking: false), isOn: true),
    ]
}
