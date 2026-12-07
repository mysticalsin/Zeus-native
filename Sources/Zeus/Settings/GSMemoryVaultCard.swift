import AppKit
import SwiftUI
import ZeusCore

/// Settings › Integrations: Second brain vault connection (Obsidian or Markdown folder) and About You.
/// Reuses `MemorySettingsModel` and `VaultButtonVoice` so voice explanations and live UI stay in sync.
@MainActor
struct GSMemoryVaultCard: View {
    @StateObject private var model = MemorySettingsModel()

    var body: some View {
        GSCard("Second brain & memory") {
            GSRow(
                symbol: "folder.badge.gearshape",
                title: "Vault folder",
                text: model.connection.map { "\($0.source.name) · \($0.source.path)" }
                    ?? "Choose an Obsidian vault or Markdown folder to connect."
            ) {
                HStack(spacing: 8) {
                    Button("Choose…") { model.pickVault() }
                        .buttonStyle(GSButtonStyle(prominent: model.connection == nil))
                        .accessibilityLabel("Choose vault folder")
                    if model.connection != nil {
                        Button("Disconnect") { model.disconnect() }
                            .buttonStyle(GSButtonStyle())
                            .accessibilityLabel("Disconnect vault folder")
                    }
                }
            }
            GSDivider()
            let hasConnection = model.connection != nil
            GSRow(
                symbol: "lock.doc",
                title: "Access",
                text: "Writes only go to the ZEUS inbox or the chosen to-do note. Existing notes are never rewritten."
            ) {
                GSPopup(
                    selection: Binding(
                        get: { model.connection?.access == .readWrite ? "Read and write inbox" : "Read only" },
                        set: { value in model.setAccess(value == "Read and write inbox" ? .readWrite : .readOnly) }
                    ),
                    options: ["Read only", "Read and write inbox"],
                    label: "Vault access"
                )
            }
            .disabled(!hasConnection)
            .opacity(hasConnection ? 1 : 0.5)
            GSDivider()
            GSRow(
                symbol: "tray.and.arrow.down",
                title: "Inbox folder",
                text: model.connection?.inboxFolder ?? "ZEUS/Inbox"
            )
            GSDivider()
            GSRow(
                symbol: "person.text.rectangle",
                title: "About you",
                text: "Your name, your work and where your notes live. Nothing leaves this Mac."
            ) {
                Button("Teach Zeus About You…") { AboutYouWindow.shared.show() }
                    .buttonStyle(GSButtonStyle())
            }
            if !model.note.isEmpty {
                GSInfo(text: model.note)
            }
        }
        .onAppear { VaultButtonVoice.sync(linked: model.connection != nil) }
        .onDisappear { VaultButtonVoice.close() }
        .onChange(of: vaultToken) { VaultButtonVoice.sync(linked: model.connection != nil) }
    }

    private var vaultToken: String { model.connection == nil ? "Hidden" : "Shown" }
}
