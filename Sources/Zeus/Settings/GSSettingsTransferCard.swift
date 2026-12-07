import AppKit
import SwiftUI
import UniformTypeIdentifiers
import ZeusCore

/// Settings › General: export or import every setting as JSON (keys and secrets are never included).
@MainActor
struct GSSettingsTransferCard: View {
    @State private var note = ""

    var body: some View {
        GSCard("Backup and restore") {
            GSRow(
                symbol: "square.and.arrow.up.on.square",
                title: "Export or import settings",
                text: note.isEmpty
                    ? "A JSON file of every option, to move Zeus to another Mac. Keys and secrets are never included."
                    : note
            ) {
                HStack(spacing: 8) {
                    Button("Export…") { exportFile() }
                        .buttonStyle(GSButtonStyle())
                        .accessibilityLabel("Export settings as JSON")
                    Button("Import…") { importFile() }
                        .buttonStyle(GSButtonStyle())
                        .accessibilityLabel("Import settings from JSON")
                }
            }
        }
    }

    private func exportFile() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "ZEUS Settings.json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try SettingsStore.shared.exportJSON().write(to: url, options: .atomic)
            note = "Saved \(url.lastPathComponent)."
        } catch {
            note = "Could not save: \(error.localizedDescription)"
        }
    }

    private func importFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let count = try SettingsStore.shared.importJSON(Data(contentsOf: url))
            note = "Imported \(count) values. Top Bar and Dictation values apply after a relaunch."
        } catch {
            note = "That file is not a Zeus settings export."
        }
    }
}
