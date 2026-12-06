import AppKit
import SwiftUI
import ZeusCore

/// Saved preferences the person approved. Screen text is not a control on this card.
@MainActor
final class MemoryPreferenceModel: ObservableObject {
    @Published private(set) var controls: AssistantControlBoard.MemoryControls
    @Published var draft = ""
    @Published var editingID: UUID?
    @Published var editDraft = ""
    @Published private(set) var note = ""
    @Published private(set) var blocked = false

    private let persistence: UserMemoryPersistence
    private var held: AssistantMemoryGate.Held

    init(persistence: UserMemoryPersistence = .shared) {
        self.persistence = persistence
        let enabled = AssistantMemorySwitch.isOn(at: AssistantMemorySwitch.url(beside: persistence.url))
        var blocked = false
        var note = ""
        do {
            held = AssistantMemoryGate.Held(enabled: enabled, store: try persistence.loadChecked())
        } catch {
            blocked = true
            note = "The memory file couldn't be read, so nothing was changed."
            held = AssistantMemoryGate.Held(enabled: enabled)
        }
        self.blocked = blocked
        self.note = note
        controls = AssistantControlBoard.memoryControls(held)
    }

    func setEnabled(_ on: Bool) {
        AssistantControlBoard.setMemory(enabled: on, held: &held)
        if AssistantMemorySwitch.write(on, to: AssistantMemorySwitch.url(beside: persistence.url)) {
            note = on ? "Memory is on." : "Memory is off. Answers will not use it."
        } else {
            note = "Couldn't save the memory switch."
        }
        publish()
    }

    func remember() {
        guard !blocked else { return }
        switch AssistantControlBoard.remember(draft, held: &held) {
        case .kept:
            draft = ""
            let off = !held.enabled
            if commit() {
                note = off ? "Saved. Memory is off, so answers will not use it yet." : "Saved."
            }
        case .refused(let reason):
            note = reason
        }
    }

    func beginEdit(_ row: AssistantControlBoard.MemoryRow) {
        guard controls.remember, !blocked else { return }
        editingID = row.id
        editDraft = row.text
    }

    func cancelEdit() {
        editingID = nil
        editDraft = ""
    }

    func saveEdit() {
        guard let id = editingID, !blocked else { return }
        switch AssistantControlBoard.edit(id: id, replacement: editDraft, held: &held) {
        case .kept:
            editingID = nil
            editDraft = ""
            if commit() { note = "Updated." }
        case .refused(let reason):
            note = reason
        }
    }

    func delete(_ id: UUID) {
        guard !blocked else { return }
        switch AssistantControlBoard.delete(id: id, held: &held) {
        case .kept:
            if editingID == id { cancelEdit() }
            if commit() { note = "Deleted." }
        case .refused(let reason):
            note = reason
        }
    }

    private func commit() -> Bool {
        do {
            try persistence.save(held.store)
        } catch {
            note = "Couldn't save that, so nothing changed."
            if let store = try? persistence.loadChecked() { held.store = store }
            publish()
            return false
        }
        publish()
        return true
    }

    private func publish() {
        controls = AssistantControlBoard.memoryControls(held)
    }
}

struct MemoryPreferenceCard: View {
    @StateObject private var model = MemoryPreferenceModel()

    var body: some View {
        GlassCard(title: "What Zeus remembers") {
            GlassRow(title: "Use in answers",
                     note: model.controls.enabled
                        ? "Preferences you approve can be used when you talk to Zeus."
                        : "Answers are not using saved preferences.") {
                GlassToggle(isOn: Binding(get: { model.controls.enabled }, set: { model.setEnabled($0) }),
                            label: "Use memory in answers")
            }
            GlassDivider()
            if model.controls.rows.isEmpty {
                Text("Nothing is saved yet. What you ask Zeus to remember shows up here. Screen text is not stored.")
                    .font(Glass.caption)
                    .foregroundStyle(Glass.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("\(model.controls.rows.count) saved")
                    .font(Glass.caption)
                    .foregroundStyle(Glass.tertiary)
                    .monospacedDigit()
                    .accessibilityLabel("\(model.controls.rows.count) saved")
                ForEach(model.controls.rows) { row in
                    preferenceRow(row)
                    if row.id != model.controls.rows.last?.id { GlassDivider() }
                }
            }
            GlassDivider()
            HStack(alignment: .center, spacing: 8) {
                TextField("A preference to remember", text: $model.draft)
                    .textFieldStyle(.plain)
                    .font(Glass.body)
                    .foregroundStyle(Glass.text)
                    .onSubmit { model.remember() }
                    .accessibilityLabel("New preference")
                Button("Remember") { model.remember() }
                    .buttonStyle(GlassButtonStyle(kind: .primary, compact: true))
                    .disabled(model.blocked || !model.controls.remember || model.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityLabel("Remember")
            }
            .padding(.horizontal, 12).padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.black.opacity(0.35)))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Glass.hairline, lineWidth: 1))
            if !model.note.isEmpty {
                Text(model.note)
                    .font(Glass.caption)
                    .foregroundStyle(Glass.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel(model.note)
            }
            Text(model.controls.explanation)
                .font(Glass.caption)
                .foregroundStyle(Glass.tertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func preferenceRow(_ row: AssistantControlBoard.MemoryRow) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(row.kind)
                .font(Glass.caption)
                .foregroundStyle(Glass.tertiary)
            if model.editingID == row.id {
                TextField("Preference", text: $model.editDraft, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(Glass.body)
                    .foregroundStyle(Glass.text)
                    .lineLimit(2...4)
                    .accessibilityLabel("Edit preference")
                HStack(spacing: 8) {
                    Button("Save") { model.saveEdit() }
                        .buttonStyle(GlassButtonStyle(kind: .primary, compact: true))
                        .disabled(model.editDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    Button("Cancel") { model.cancelEdit() }
                        .buttonStyle(GlassButtonStyle(kind: .quiet, compact: true))
                        .keyboardShortcut(.cancelAction)
                }
            } else {
                Text(row.text)
                    .font(Glass.body)
                    .foregroundStyle(Glass.text)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                HStack(spacing: 8) {
                    Button("Edit") { model.beginEdit(row) }
                        .buttonStyle(GlassButtonStyle(kind: .quiet, compact: true))
                        .disabled(model.blocked || !model.controls.remember)
                        .accessibilityLabel("Edit \(row.text)")
                    Button("Delete") { model.delete(row.id) }
                        .buttonStyle(GlassButtonStyle(kind: .danger, compact: true))
                        .disabled(model.blocked)
                        .accessibilityLabel("Delete \(row.text)")
                }
            }
        }
        .accessibilityElement(children: .contain)
    }
}

/// Words for a job result. Open is offered only when the card is allowed to open its destination.
struct AssistantResultActions: View {
    let face: AssistantControlBoard.ResultControls
    var saveTitle: String?
    var save: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(face.kind)
                .font(.caption.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            Text(face.confirmation)
                .font(.caption)
                .foregroundStyle(.secondary)
            if !face.detail.isEmpty {
                Text(face.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(4)
                    .textSelection(.enabled)
            }
            HStack(spacing: 12) {
                if face.copy {
                    Button("Copy") { copy(face.detail) }
                        .accessibilityLabel("Copy")
                }
                if let saveTitle, let save {
                    Button(saveTitle, action: save)
                        .accessibilityLabel("Save to Brain")
                }
                if face.open, let destination = face.openDestination {
                    Button("Open") { open(destination) }
                        .accessibilityLabel("Open")
                        .help(destination)
                }
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    private func open(_ destination: String) {
        let url = destination.hasPrefix("/") ? URL(fileURLWithPath: destination) : URL(string: destination)
        guard let url else { return }
        NSWorkspace.shared.open(url)
    }
}
