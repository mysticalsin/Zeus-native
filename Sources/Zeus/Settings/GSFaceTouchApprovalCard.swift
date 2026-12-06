import SwiftUI
import ZeusCore

/// Privacy card for Face ID or Touch ID on an approval. The status word changes in place.
struct GSFaceTouchApprovalCard: View {
    let readout: FaceTouchReadout
    @Binding var isOn: Bool

    var body: some View {
        GSCard(FaceTouchApprovalMachine.cardTitle) {
            GSToggleRow(symbol: "lock", title: FaceTouchApprovalMachine.cardTitle,
                        text: FaceTouchApprovalMachine.cardText,
                        detail: FaceTouchApprovalMachine.cardDetail,
                        isOn: $isOn)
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

struct GSFaceTouchApprovalCardHost: View {
    private var controller: FaceTouchApprovalController { FaceTouchApprovalService.shared }
    private var store: SettingsStore { SettingsStore.shared }

    var body: some View {
        GSFaceTouchApprovalCard(readout: controller.readout, isOn: store.boolBinding(FaceTouchApprovalMachine.settingID))
            .onAppear { controller.launch(storedOn: store.bool(FaceTouchApprovalMachine.settingID)) }
            .onChange(of: store.bool(FaceTouchApprovalMachine.settingID)) {
                controller.setEnabled(store.bool(FaceTouchApprovalMachine.settingID))
            }
    }
}
