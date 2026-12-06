import SwiftUI
import ZeusCore

/// The Privacy card for biometric unlock. The status word changes in place. Nothing animates.
struct GSBiometricUnlockCard: View {
    let readout: BiometricUnlockReadout
    @Binding var isOn: Bool

    var body: some View {
        GSCard("Unlock") {
            GSToggleRow(symbol: "lock", title: "Biometric unlock", text: BiometricUnlockReadout.detail, isOn: $isOn)
            GSDivider()
            GSRow(symbol: readout.symbol, title: "Status") {
                Text(readout.word)
                    .font(GS.rowTitle.monospacedDigit())
                    .foregroundStyle(GS.text)
                    .accessibilityLabel(readout.accessibilityLabel)
            }
        }
    }
}

struct GSBiometricUnlockCardHost: View {
    private var controller: BiometricUnlockController { BiometricUnlockService.shared }
    private var store: SettingsStore { SettingsStore.shared }

    var body: some View {
        GSBiometricUnlockCard(
            readout: controller.readout,
            isOn: store.boolBinding(BiometricUnlockMachine.settingID))
        .onAppear {
            guard StartupPolicy.current.allows(.biometricUnlock) else { return }
            controller.launch(storedOn: store.bool(BiometricUnlockMachine.settingID))
        }
    }
}
