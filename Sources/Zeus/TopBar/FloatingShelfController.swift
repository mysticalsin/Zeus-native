import AppKit
import Observation
import SwiftUI
import UniformTypeIdentifiers
import ZeusCore

/// Opt-in near-cursor floating Shelf tray (#36) and Notch Recent Downloads model (#48).
///
/// Launches off (`shelf.nearCursorTray` = false). Supports dropping files, parking clipboard
/// text or clean links, dragging files out, AirDrop, and native `NSSharingServicePicker`.
@MainActor
@Observable
final class FloatingShelfController {
    static let shared = FloatingShelfController()

    private(set) var isVisible = false
    private(set) var parkedItems: [FloatingShelfPolicy.ParkedItem] = []
    private(set) var recentDownloads: [NotchDownloadsPolicy.Entry] = []
    var dropTargeted = false

    @ObservationIgnored private var panel: BorderlessKeyPanel?
    @ObservationIgnored private weak var topBar: TopBarModel?
    @ObservationIgnored private var escapeMonitor: Any?
    @ObservationIgnored private var downloadsRefreshInFlight = false

    func toggle(topBar: TopBarModel) {
        if isVisible {
            close()
        } else {
            open(topBar: topBar)
        }
    }

    func open(topBar: TopBarModel) {
        guard !TopBarStyle.isSnapshot else { return }
        self.topBar = topBar
        let size = NSSize(width: 320, height: 220)
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        var x = mouse.x + 18
        var y = mouse.y - size.height / 2
        if let visible = screen?.visibleFrame {
            x = min(max(x, visible.minX + 12), visible.maxX - size.width - 12)
            y = min(max(y, visible.minY + 12), visible.maxY - size.height - 12)
        }
        let rect = NSRect(x: x.rounded(), y: y.rounded(), width: size.width, height: size.height)
        let hostPanel = panel ?? makePanel(frame: rect)
        hostPanel.onCancel = { [weak self] in self?.close() }
        panel = hostPanel
        hostPanel.setFrame(rect, display: false)
        hostPanel.contentView = FirstMouseHostingView(rootView: FloatingShelfTrayView(controller: self, topBar: topBar))
        ZeusWindowSharing.apply(to: hostPanel, visibleInShare: false, surface: .zeusStandard)
        NSApp.activate(ignoringOtherApps: true)
        hostPanel.makeKeyAndOrderFront(nil)
        isVisible = true
        installEscapeMonitor(for: hostPanel)
    }

    func sync() {
        if !SettingsStore.shared.bool(FloatingShelfPolicy.nearCursorTraySettingID) {
            close()
        }
    }

    func close() {
        isVisible = false
        if let escapeMonitor { NSEvent.removeMonitor(escapeMonitor) }
        escapeMonitor = nil
        panel?.orderOut(nil)
    }

    func parkClipboardText(topBar: TopBarModel) {
        guard let raw = NSPasteboard.general.string(forType: .string),
              let item = FloatingShelfPolicy.makeParkedTextOrLink(raw) else {
            topBar.show(.hint("No text or link on the clipboard to park."))
            return
        }
        park(item)
        topBar.show(.hint("Parked \(item.kind == .link ? "link" : "text") on shelf."))
    }

    func park(_ item: FloatingShelfPolicy.ParkedItem) {
        parkedItems.removeAll { $0.payload == item.payload && $0.kind == item.kind }
        parkedItems.insert(item, at: 0)
        if parkedItems.count > 24 {
            parkedItems.removeLast(parkedItems.count - 24)
        }
    }

    func removeParked(_ id: UUID) {
        parkedItems.removeAll { $0.id == id }
    }

    /// Presents macOS native `NSSharingServicePicker` anchored to the key view or window.
    func shareItems(_ items: [Any], anchorView: NSView? = nil) {
        guard !items.isEmpty else { return }
        let picker = NSSharingServicePicker(items: items)
        if let view = anchorView ?? NSApp.keyWindow?.contentView {
            let rect = NSRect(x: view.bounds.midX - 1, y: view.bounds.midY - 1, width: 2, height: 2)
            picker.show(relativeTo: rect, of: view, preferredEdge: .minY)
        }
    }

    /// Refreshes the read-only `~/Downloads` recent files list off the main actor.
    func refreshRecentDownloads() {
        guard !TopBarStyle.isSnapshot, !StartupPolicy.current.isQA, !downloadsRefreshInFlight else { return }
        guard SettingsStore.shared.bool(NotchDownloadsPolicy.settingID) else {
            recentDownloads = []
            return
        }
        downloadsRefreshInFlight = true
        Task.detached(priority: .utility) { [weak self] in
            let loaded = Self.scanDownloadsDirectory()
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.downloadsRefreshInFlight = false
                self.recentDownloads = loaded
            }
        }
    }

    private nonisolated static func scanDownloadsDirectory() -> [NotchDownloadsPolicy.Entry] {
        let fm = FileManager.default
        let dir = fm.homeDirectoryForCurrentUser.appendingPathComponent("Downloads", isDirectory: true)
        guard let urls = try? fm.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey, .isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }
        var entries: [NotchDownloadsPolicy.Entry] = []
        entries.reserveCapacity(urls.count)
        for url in urls {
            let vals = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
            entries.append(NotchDownloadsPolicy.Entry(
                path: url.path,
                name: url.lastPathComponent,
                sizeBytes: UInt64(max(0, vals?.fileSize ?? 0)),
                modifiedAt: vals?.contentModificationDate ?? .distantPast
            ))
        }
        return NotchDownloadsPolicy.filterAndSort(entries, limit: NotchDownloadsPolicy.maxItems)
    }

    private func makePanel(frame: NSRect) -> BorderlessKeyPanel {
        let created = BorderlessKeyPanel(
            contentRect: frame,
            nonActivating: true,
            level: NSWindow.Level(rawValue: GlanceTopBar.windowLayer + 1)
        )
        created.isMovableByWindowBackground = true
        return created
    }

    private func installEscapeMonitor(for target: BorderlessKeyPanel) {
        if let escapeMonitor { NSEvent.removeMonitor(escapeMonitor) }
        let targetWindowNumber = target.windowNumber
        escapeMonitor = Self.installLocalEscape(targetWindowNumber: targetWindowNumber) { [weak self] in
            self?.close()
        }
    }

    private nonisolated static func installLocalEscape(
        targetWindowNumber: Int,
        _ onEscape: @escaping @MainActor @Sendable () -> Void
    ) -> Any? {
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard event.keyCode == 53, targetWindowNumber > 0, event.windowNumber == targetWindowNumber else { return event }
            Task { @MainActor in onEscape() }
            return nil
        }
    }
}

private struct FloatingShelfTrayView: View {
    let controller: FloatingShelfController
    let topBar: TopBarModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "tray.and.arrow.down.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                Text("Drop Shelf")
                    .font(TopBarStyle.label(12, .bold))
                    .foregroundStyle(Theme.cloudPrimary)
                Spacer()
                Button("Park Clipboard") {
                    controller.parkClipboardText(topBar: topBar)
                }
                .buttonStyle(PressableStyle())
                .font(TopBarStyle.label(10, .semibold))
                .foregroundStyle(Theme.cloudPrimary)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Capsule().fill(Color.white.opacity(0.1)))
                Button {
                    controller.close()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.cloudQuiet)
                        .frame(width: 24, height: 24)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close drop shelf")
            }

            if topBar.shelf.isEmpty && controller.parkedItems.isEmpty {
                VStack(spacing: 4) {
                    Image(systemName: "arrow.down.doc")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(controller.dropTargeted ? Theme.accent : Theme.cloudQuiet)
                    Text("Drop files or park text and links here")
                        .font(TopBarStyle.label(10.5))
                        .foregroundStyle(Theme.cloudQuiet)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(controller.dropTargeted ? Theme.accent : Color.white.opacity(0.14), style: StrokeStyle(lineWidth: 1.2, dash: [4, 3]))
                )
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(controller.parkedItems) { item in
                            HStack(spacing: 6) {
                                Image(systemName: item.kind == .link ? "link" : "doc.plaintext")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(Theme.accent)
                                    .frame(width: 14)
                                Text(item.title)
                                    .font(TopBarStyle.label(10.5, .medium))
                                    .foregroundStyle(Theme.cloudPrimary)
                                    .lineLimit(1)
                                Spacer(minLength: 0)
                                Button {
                                    ScreenUtilitiesController.copyPlainString(item.payload, topBar: topBar)
                                } label: {
                                    Image(systemName: "doc.on.doc")
                                        .font(.system(size: 10))
                                        .foregroundStyle(Theme.cloudSecondary)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Copy \(item.title)")
                                Button {
                                    if item.kind == .link, let url = URL(string: item.payload) {
                                        controller.shareItems([url])
                                    } else {
                                        controller.shareItems([item.payload])
                                    }
                                } label: {
                                    Image(systemName: "square.and.arrow.up")
                                        .font(.system(size: 10))
                                        .foregroundStyle(Theme.cloudSecondary)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Share \(item.title)")
                                Button {
                                    controller.removeParked(item.id)
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundStyle(Theme.cloudQuiet)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Remove \(item.title)")
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.white.opacity(0.06)))
                        }
                        ForEach(topBar.shelf) { item in
                            HStack(spacing: 6) {
                                Image(nsImage: NSWorkspace.shared.icon(forFile: item.url.path))
                                    .resizable()
                                    .frame(width: 18, height: 18)
                                Text(item.name)
                                    .font(TopBarStyle.label(10.5, .medium))
                                    .foregroundStyle(Theme.cloudPrimary)
                                    .lineLimit(1)
                                Spacer(minLength: 0)
                                Button {
                                    controller.shareItems([item.url])
                                } label: {
                                    Image(systemName: "square.and.arrow.up")
                                        .font(.system(size: 10))
                                        .foregroundStyle(Theme.cloudSecondary)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Share \(item.name)")
                                Button {
                                    topBar.removeFromShelf(item.id)
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundStyle(Theme.cloudQuiet)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Remove \(item.name)")
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.white.opacity(0.06)))
                        }
                    }
                }
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.black.opacity(0.94))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
        )
        .onDrop(of: [.fileURL, .utf8PlainText], isTargeted: Binding(get: { controller.dropTargeted }, set: { controller.dropTargeted = $0 })) { providers in
            for provider in providers {
                if provider.canLoadObject(ofClass: URL.self) {
                    _ = provider.loadObject(ofClass: URL.self) { url, _ in
                        guard let url else { return }
                        DispatchQueue.main.async {
                            MainActor.assumeIsolated {
                                if url.isFileURL {
                                    topBar.addToShelf([url])
                                } else if let parked = FloatingShelfPolicy.makeParkedTextOrLink(url.absoluteString) {
                                    controller.park(parked)
                                }
                            }
                        }
                    }
                } else if provider.hasItemConformingToTypeIdentifier(UTType.utf8PlainText.identifier) {
                    provider.loadItem(forTypeIdentifier: UTType.utf8PlainText.identifier, options: nil) { item, _ in
                        let text: String?
                        if let str = item as? String { text = str }
                        else if let data = item as? Data { text = String(data: data, encoding: .utf8) }
                        else { text = nil }
                        guard let text else { return }
                        DispatchQueue.main.async {
                            MainActor.assumeIsolated {
                                if let parked = FloatingShelfPolicy.makeParkedTextOrLink(text) {
                                    controller.park(parked)
                                }
                            }
                        }
                    }
                }
            }
            return true
        }
    }
}
