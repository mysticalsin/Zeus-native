import AppKit
import Darwin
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
    private(set) var activeDownloads: [NotchDownloadsProgressPolicy.ActiveDownload] = []
    var dropTargeted = false

    @ObservationIgnored private var panel: BorderlessKeyPanel?
    @ObservationIgnored private weak var topBar: TopBarModel?
    @ObservationIgnored private var escapeMonitor: Any?
    @ObservationIgnored private var dragShakeMonitor: Any?
    @ObservationIgnored private var lastDragChangeCount: Int = -1
    @ObservationIgnored private var lastDragX: CGFloat = 0
    @ObservationIgnored private var lastDragDirection: Int = 0
    @ObservationIgnored private var reversalTimes: [TimeInterval] = []
    @ObservationIgnored private var loadedParked = false
    @ObservationIgnored private var downloadsRefreshInFlight = false
    @ObservationIgnored private var downloadsWatcher: DispatchSourceFileSystemObject?
    @ObservationIgnored private var watchedDownloadsPath: String?
    @ObservationIgnored private var lastActiveDownloadNames: Set<String> = []

    private static var parkedStorageURL: URL {
        ZeusPaths.supportDirectory.appendingPathComponent("shelf-parked.json")
    }

    func attach(topBar: TopBarModel) {
        self.topBar = topBar
        loadParkedIfNeeded()
        sync()
    }

    func toggle(topBar: TopBarModel) {
        self.topBar = topBar
        loadParkedIfNeeded()
        if isVisible {
            close()
        } else {
            open(topBar: topBar)
        }
    }

    func open(topBar: TopBarModel) {
        guard !TopBarStyle.isSnapshot else { return }
        self.topBar = topBar
        loadParkedIfNeeded()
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
        hostPanel.makeKeyAndOrderFront(nil)
        isVisible = true
        installEscapeMonitor(for: hostPanel)
    }

    func sync() {
        guard !TopBarStyle.isSnapshot, !StartupPolicy.current.isQA else {
            stop()
            return
        }
        loadParkedIfNeeded()
        if SettingsStore.shared.bool(FloatingShelfPolicy.nearCursorTraySettingID) {
            installDragShakeMonitorIfNeeded()
        } else {
            removeDragShakeMonitor()
            close()
        }
        syncDownloadsWatcher()
    }

    func stop() {
        removeDragShakeMonitor()
        stopDownloadsWatcher()
        close()
    }

    func close() {
        isVisible = false
        if let escapeMonitor { NSEvent.removeMonitor(escapeMonitor) }
        escapeMonitor = nil
        panel?.orderOut(nil)
    }

    private func installDragShakeMonitorIfNeeded() {
        guard dragShakeMonitor == nil else { return }
        lastDragChangeCount = NSPasteboard(name: .drag).changeCount
        dragShakeMonitor = Self.installGlobalDragMonitor { [weak self] isUp, loc in
            self?.handleGlobalDragEvent(isUp: isUp, screenLocation: loc)
        }
    }

    private nonisolated static func installGlobalDragMonitor(
        _ handler: @escaping @MainActor @Sendable (Bool, NSPoint) -> Void
    ) -> Any? {
        NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDragged, .leftMouseUp]) { event in
            let isUp = event.type == .leftMouseUp
            let loc = NSEvent.mouseLocation
            Task { @MainActor in handler(isUp, loc) }
        }
    }

    private func removeDragShakeMonitor() {
        if let dragShakeMonitor { NSEvent.removeMonitor(dragShakeMonitor) }
        dragShakeMonitor = nil
        reversalTimes.removeAll()
        lastDragDirection = 0
    }

    private func handleGlobalDragEvent(isUp: Bool, screenLocation: NSPoint) {
        if isUp {
            reversalTimes.removeAll()
            lastDragDirection = 0
            lastDragChangeCount = NSPasteboard(name: .drag).changeCount
            return
        }
        guard !isVisible, let topBar else { return }
        let dragBoard = NSPasteboard(name: .drag)
        let currentDragChange = dragBoard.changeCount
        // Only summon when an actual macOS drag pasteboard session is active (files/text/URLs).
        guard currentDragChange != lastDragChangeCount else {
            lastDragX = screenLocation.x
            return
        }
        let dx = screenLocation.x - lastDragX
        if abs(dx) >= 22 {
            let dir = dx > 0 ? 1 : -1
            let now = ProcessInfo.processInfo.systemUptime
            if lastDragDirection != 0 && dir != lastDragDirection {
                reversalTimes.append(now)
                reversalTimes.removeAll { now - $0 > 0.55 }
                if reversalTimes.count >= 3 {
                    reversalTimes.removeAll()
                    lastDragDirection = 0
                    open(topBar: topBar)
                }
            }
            lastDragDirection = dir
            lastDragX = screenLocation.x
        }
    }

    private func loadParkedIfNeeded() {
        guard !loadedParked, !TopBarStyle.isSnapshot, !StartupPolicy.current.isQA else { return }
        loadedParked = true
        guard let data = try? Data(contentsOf: Self.parkedStorageURL),
              let decoded = try? JSONDecoder().decode([FloatingShelfPolicy.ParkedItem].self, from: data) else { return }
        parkedItems = Array(decoded.prefix(24))
    }

    private func saveParked() {
        guard !TopBarStyle.isSnapshot, !StartupPolicy.current.isQA else { return }
        guard let data = try? JSONEncoder().encode(parkedItems) else { return }
        TopBarServices.writeOwnerOnlyAtomic(data, to: Self.parkedStorageURL)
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
        loadParkedIfNeeded()
        parkedItems.removeAll { $0.payload == item.payload && $0.kind == item.kind }
        parkedItems.insert(item, at: 0)
        if parkedItems.count > 24 {
            parkedItems.removeLast(parkedItems.count - 24)
        }
        saveParked()
    }

    func removeParked(_ id: UUID) {
        parkedItems.removeAll { $0.id == id }
        saveParked()
    }

    var visiblePanelView: NSView? {
        panel?.isVisible == true ? panel?.contentView : nil
    }

    /// Presents macOS native `NSSharingServicePicker` anchored to the provided view, key window, or visible shelf panel.
    func shareItems(_ items: [Any], anchorView: NSView? = nil) {
        guard !items.isEmpty else { return }
        let picker = NSSharingServicePicker(items: items)
        if let view = anchorView ?? NSApp.keyWindow?.contentView ?? visiblePanelView {
            let rect = NSRect(x: view.bounds.midX - 1, y: view.bounds.midY - 1, width: 2, height: 2)
            picker.show(relativeTo: rect, of: view, preferredEdge: .minY)
        }
    }

    var downloadsDirectoryURL: URL {
        let custom = SettingsStore.shared.string(NotchDownloadsProgressPolicy.customFolderSettingID)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !custom.isEmpty {
            let expanded = (custom as NSString).expandingTildeInPath
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: expanded, isDirectory: &isDir), isDir.boolValue {
                return URL(fileURLWithPath: expanded, isDirectory: true)
            }
        }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads", isDirectory: true)
    }

    func syncDownloadsWatcher() {
        guard !TopBarStyle.isSnapshot, !StartupPolicy.current.isQA,
              SettingsStore.shared.bool(NotchDownloadsPolicy.settingID) else {
            stopDownloadsWatcher()
            recentDownloads = []
            activeDownloads = []
            return
        }
        let dirPath = downloadsDirectoryURL.path
        if watchedDownloadsPath == dirPath && downloadsWatcher != nil {
            return
        }
        stopDownloadsWatcher()
        let fd = Darwin.open(dirPath, O_EVTONLY)
        guard fd >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .rename, .delete, .attrib],
            queue: DispatchQueue.global(qos: .utility)
        )
        source.setEventHandler {
            Task { @MainActor in
                FloatingShelfController.shared.refreshRecentDownloads()
            }
        }
        source.setCancelHandler {
            Darwin.close(fd)
        }
        downloadsWatcher = source
        watchedDownloadsPath = dirPath
        source.resume()
        refreshRecentDownloads()
    }

    func stopDownloadsWatcher() {
        downloadsWatcher?.cancel()
        downloadsWatcher = nil
        watchedDownloadsPath = nil
        lastActiveDownloadNames.removeAll()
    }

    /// Refreshes recent downloads and tracks in-progress browser downloads off the main actor.
    func refreshRecentDownloads() {
        guard !TopBarStyle.isSnapshot, !StartupPolicy.current.isQA, !downloadsRefreshInFlight else { return }
        guard SettingsStore.shared.bool(NotchDownloadsPolicy.settingID) else {
            recentDownloads = []
            activeDownloads = []
            return
        }
        downloadsRefreshInFlight = true
        let dirURL = downloadsDirectoryURL
        Task { @MainActor [weak self] in
            let scanned = await Task.detached(priority: .utility) { () -> (recent: [NotchDownloadsPolicy.Entry], active: [NotchDownloadsProgressPolicy.ActiveDownload]) in
                Self.scanDownloadsDirectory(dirURL)
            }.value
            guard let self else { return }
            self.downloadsRefreshInFlight = false
            let previousActive = self.lastActiveDownloadNames
            let currentActiveNames = Set(scanned.active.map { NotchDownloadsProgressPolicy.displayName(for: $0.fileName) })
            let recentNames = Set(scanned.recent.map(\.name))
            for finishedName in previousActive.subtracting(currentActiveNames) where recentNames.contains(finishedName) {
                let tb = self.topBar ?? NotchControllerBridge.controller?.topBar
                tb?.show(.hint("Downloaded \(finishedName)"))
            }
            self.lastActiveDownloadNames = currentActiveNames
            self.recentDownloads = scanned.recent
            self.activeDownloads = scanned.active
        }
    }

    private nonisolated static func scanDownloadsDirectory(_ dir: URL) -> (recent: [NotchDownloadsPolicy.Entry], active: [NotchDownloadsProgressPolicy.ActiveDownload]) {
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey, .isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else { return ([], []) }
        var entries: [NotchDownloadsPolicy.Entry] = []
        var active: [NotchDownloadsProgressPolicy.ActiveDownload] = []
        entries.reserveCapacity(urls.count)
        for url in urls {
            let name = url.lastPathComponent
            let vals = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
            let bytes = Int64(max(0, vals?.fileSize ?? 0))
            if NotchDownloadsProgressPolicy.isInProgressFile(name) {
                active.append(NotchDownloadsProgressPolicy.ActiveDownload(
                    id: url.path,
                    fileName: name,
                    path: url.path,
                    bytesWritten: bytes
                ))
            } else {
                entries.append(NotchDownloadsPolicy.Entry(
                    path: url.path,
                    name: name,
                    sizeBytes: UInt64(max(0, bytes)),
                    modifiedAt: vals?.contentModificationDate ?? .distantPast
                ))
            }
        }
        return (
            NotchDownloadsPolicy.filterAndSort(entries, limit: NotchDownloadsPolicy.maxItems),
            active.sorted { $0.bytesWritten > $1.bytesWritten }
        )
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
    @State private var copiedItemID: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            headerRow
            if topBar.shelf.isEmpty && controller.parkedItems.isEmpty {
                emptyDropZone
            } else {
                itemsScrollView
            }
        }
        .padding(12)
        .background(trayBackground)
        .onDrop(
            of: [.fileURL, .utf8PlainText],
            isTargeted: Binding(get: { controller.dropTargeted }, set: { controller.dropTargeted = $0 }),
            perform: handleDrop
        )
    }

    private var trayBackground: some View {
        RoundedRectangle(cornerRadius: 14, style: .continuous)
            .fill(Color.black.opacity(0.94))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(
                        controller.dropTargeted ? Theme.accent : Color.white.opacity(0.14),
                        lineWidth: controller.dropTargeted ? 1.8 : 1
                    )
            )
    }

    private var headerRow: some View {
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
    }

    private var emptyDropZone: some View {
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
                .strokeBorder(
                    controller.dropTargeted ? Theme.accent : Color.white.opacity(0.14),
                    style: StrokeStyle(lineWidth: 1.2, dash: [4, 3])
                )
        )
    }

    private var itemsScrollView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 5) {
                ForEach(controller.parkedItems) { item in
                    parkedRow(item)
                }
                ForEach(topBar.shelf) { item in
                    shelfRow(item)
                }
            }
        }
    }

    private func parkedRow(_ item: FloatingShelfPolicy.ParkedItem) -> some View {
        HStack(spacing: 4) {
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
                copiedItemID = item.id
                let id = item.id
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(1200))
                    if copiedItemID == id { copiedItemID = nil }
                }
            } label: {
                Image(systemName: copiedItemID == item.id ? "checkmark" : "doc.on.doc")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(copiedItemID == item.id ? Theme.accent : Theme.cloudSecondary)
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(copiedItemID == item.id ? "Copied \(item.title)" : "Copy \(item.title)")
            Button {
                if item.kind == .link, let url = URL(string: item.payload) {
                    controller.shareItems([url], anchorView: controller.visiblePanelView)
                } else {
                    controller.shareItems([item.payload], anchorView: controller.visiblePanelView)
                }
            } label: {
                Image(systemName: "square.and.arrow.up")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.cloudSecondary)
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Share \(item.title)")
            Button {
                controller.removeParked(item.id)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(Theme.cloudQuiet)
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Remove \(item.title)")
        }
        .padding(.leading, 8)
        .padding(.trailing, 4)
        .padding(.vertical, 3)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.white.opacity(0.06)))
        .onDrag {
            if item.kind == .link, let url = URL(string: item.payload) {
                return NSItemProvider(object: url as NSURL)
            }
            return NSItemProvider(object: item.payload as NSString)
        }
    }

    private func shelfRow(_ item: TopBarModel.ShelfItem) -> some View {
        HStack(spacing: 4) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: item.url.path))
                .resizable()
                .frame(width: 18, height: 18)
            Text(item.name)
                .font(TopBarStyle.label(10.5, .medium))
                .foregroundStyle(Theme.cloudPrimary)
                .lineLimit(1)
            Spacer(minLength: 0)
            Button {
                controller.shareItems([item.url], anchorView: controller.visiblePanelView)
            } label: {
                Image(systemName: "square.and.arrow.up")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.cloudSecondary)
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Share \(item.name)")
            Button {
                topBar.removeFromShelf(item.id)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(Theme.cloudQuiet)
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Remove \(item.name)")
        }
        .padding(.leading, 8)
        .padding(.trailing, 4)
        .padding(.vertical, 3)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.white.opacity(0.06)))
        .onDrag {
            NSItemProvider(contentsOf: item.url) ?? NSItemProvider(object: item.url as NSURL)
        }
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        let shelf = controller
        let bar = topBar
        for provider in providers {
            if provider.canLoadObject(ofClass: URL.self) {
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    guard let url else { return }
                    DispatchQueue.main.async {
                        MainActor.assumeIsolated {
                            if url.isFileURL {
                                bar.addToShelf([url])
                            } else if let parked = FloatingShelfPolicy.makeParkedTextOrLink(url.absoluteString) {
                                shelf.park(parked)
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
                                shelf.park(parked)
                            }
                        }
                    }
                }
            }
        }
        return true
    }
}
