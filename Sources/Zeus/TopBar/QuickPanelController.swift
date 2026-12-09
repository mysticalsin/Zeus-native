import AppKit
import Observation
import SwiftUI
import UniformTypeIdentifiers
import ZeusCore

/// Opt-in floating Quick Panel favorites palette (#41).
///
/// Launches off (`quickPanel.enabled` = false). Supports customizable favorite apps, files,
/// folders, HTTPS URLs, and built-in Zeus tools persisted in `quick-panel.json`.
/// Pressing physical digits `1`-`9` launches the corresponding tile immediately; Escape closes.
@MainActor
@Observable
final class QuickPanelController {
    static let shared = QuickPanelController()

    private(set) var isVisible = false
    private(set) var selectedIndex = 0
    private(set) var tiles: [QuickPanelPolicy.Tile] = QuickPanelPolicy.defaultTiles
    var isEditing = false

    @ObservationIgnored private var loaded = false
    @ObservationIgnored private var panel: BorderlessKeyPanel?
    @ObservationIgnored private weak var topBar: TopBarModel?
    @ObservationIgnored private var keyMonitor: Any?
    @ObservationIgnored private var resignObserver: NSObjectProtocol?

    private static var storeURL: URL {
        ZeusPaths.supportDirectory.appendingPathComponent("quick-panel.json")
    }

    func loadTilesIfNeeded(force: Bool = false) {
        if loaded && !force { return }
        loaded = true
        guard !TopBarStyle.isSnapshot, !StartupPolicy.current.isQA else {
            tiles = QuickPanelPolicy.defaultTiles
            return
        }
        if let data = try? Data(contentsOf: Self.storeURL),
           let decoded = QuickPanelPolicy.decodeTiles(data), !decoded.isEmpty {
            tiles = decoded
        } else {
            tiles = QuickPanelPolicy.defaultTiles
        }
    }

    private func persistTiles() {
        tiles = QuickPanelPolicy.renumbered(tiles)
        guard !TopBarStyle.isSnapshot, !StartupPolicy.current.isQA,
              let data = QuickPanelPolicy.encodeTiles(tiles) else { return }
        TopBarServices.writeOwnerOnlyAtomic(data, to: Self.storeURL)
    }

    func addTile(_ tile: QuickPanelPolicy.Tile) {
        loadTilesIfNeeded()
        guard tiles.count < QuickPanelPolicy.maxTiles else { return }
        tiles.append(tile)
        persistTiles()
        resizePanelIfOpen()
    }

    func removeTile(id: String) {
        loadTilesIfNeeded()
        tiles.removeAll { $0.id == id }
        if tiles.isEmpty { tiles = QuickPanelPolicy.defaultTiles }
        persistTiles()
        selectedIndex = min(selectedIndex, max(0, tiles.count - 1))
        resizePanelIfOpen()
    }

    func moveTile(at index: Int, delta: Int) {
        loadTilesIfNeeded()
        let dest = index + delta
        guard tiles.indices.contains(index), tiles.indices.contains(dest), index != dest else { return }
        let moved = tiles.remove(at: index)
        tiles.insert(moved, at: dest)
        persistTiles()
    }

    func resetTilesToDefaults() {
        tiles = QuickPanelPolicy.defaultTiles
        persistTiles()
        selectedIndex = 0
        resizePanelIfOpen()
    }

    func addAppOrFileTile(chooseDirectories: Bool) {
        let openPanel = NSOpenPanel()
        openPanel.canChooseFiles = !chooseDirectories
        openPanel.canChooseDirectories = chooseDirectories
        openPanel.allowsMultipleSelection = false
        if !chooseDirectories {
            openPanel.directoryURL = URL(fileURLWithPath: "/Applications")
        }
        guard openPanel.runModal() == .OK, let url = openPanel.url else { return }
        let isApp = url.pathExtension.lowercased() == "app"
        let title = url.deletingPathExtension().lastPathComponent
        let kind: QuickPanelPolicy.TileKind = chooseDirectories ? .folder : (isApp ? .app : .file)
        let symbol = chooseDirectories ? "folder" : (isApp ? "app.badge" : "doc")
        addTile(QuickPanelPolicy.Tile(
            id: "custom-\(UUID().uuidString.prefix(8))",
            title: title.isEmpty ? url.lastPathComponent : title,
            symbol: symbol,
            shortcutHint: "",
            kind: kind,
            target: url.path
        ))
    }

    func addURLTile(title: String, urlString: String) {
        let cleanURL = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard cleanURL.lowercased().hasPrefix("https://") || cleanURL.lowercased().hasPrefix("http://") else { return }
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let host = URL(string: cleanURL)?.host ?? "Link"
        addTile(QuickPanelPolicy.Tile(
            id: "url-\(UUID().uuidString.prefix(8))",
            title: cleanTitle.isEmpty ? host : cleanTitle,
            symbol: "globe",
            shortcutHint: "",
            kind: .url,
            target: cleanURL
        ))
    }

    func toggle(topBar: TopBarModel) {
        if isVisible {
            close()
        } else {
            open(topBar: topBar)
        }
    }

    func open(topBar: TopBarModel) {
        guard !TopBarStyle.isSnapshot else { return }
        loadTilesIfNeeded(force: true)
        self.topBar = topBar
        selectedIndex = 0
        isEditing = false
        let size = panelSize()
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        let origin = screen.map {
            NSPoint(x: $0.visibleFrame.midX - size.width / 2, y: $0.visibleFrame.midY - size.height / 2 + 40)
        } ?? NSPoint(x: 340, y: 420)
        let rect = NSRect(origin: origin, size: size)
        let host = panel ?? makePanel(frame: rect)
        host.onCancel = { [weak self] in self?.close() }
        panel = host
        host.setFrame(rect, display: false)
        host.contentView = FirstMouseHostingView(rootView: QuickPanelView(controller: self))
        ZeusWindowSharing.apply(to: host, visibleInShare: false, surface: .zeusStandard)
        if let resignObserver { NotificationCenter.default.removeObserver(resignObserver) }
        resignObserver = nil
        NSApp.activate(ignoringOtherApps: true)
        host.makeKeyAndOrderFront(nil)
        isVisible = true
        installKeyMonitor(for: host)
        resignObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification,
            object: host,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.isEditing else { return }
                self.close()
            }
        }
    }

    func panelSize() -> NSSize {
        let rows = max(2, Int(ceil(Double(tiles.count) / 4.0)))
        let baseHeight = Double(rows) * 86.0 + 54.0 + (isEditing ? 78.0 : 0.0)
        return NSSize(width: 420, height: min(440, max(224, baseHeight)))
    }

    func resizePanelIfOpen() {
        guard isVisible, let host = panel else { return }
        let newSize = panelSize()
        var frame = host.frame
        let dy = newSize.height - frame.height
        frame.origin.y -= dy
        frame.size = newSize
        host.setFrame(frame, display: true)
    }

    func sync() {
        if !SettingsStore.shared.bool(QuickPanelPolicy.enabledSettingID) {
            close()
        }
    }

    func close() {
        isVisible = false
        isEditing = false
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        if let resignObserver { NotificationCenter.default.removeObserver(resignObserver) }
        resignObserver = nil
        panel?.orderOut(nil)
    }

    func moveSelection(delta: Int) {
        let count = tiles.count
        guard count > 0 else { return }
        selectedIndex = ((selectedIndex + delta) % count + count) % count
    }

    func triggerSelected() {
        guard !isEditing, tiles.indices.contains(selectedIndex) else { return }
        trigger(tiles[selectedIndex])
    }

    func trigger(_ tile: QuickPanelPolicy.Tile) {
        let tb = topBar
        close()
        switch tile.kind {
        case .app, .file, .folder:
            if let path = tile.target, !path.isEmpty {
                let url = URL(fileURLWithPath: path)
                if tile.kind == .app {
                    NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
                } else {
                    NSWorkspace.shared.open(url)
                }
            }
            return
        case .url:
            if let raw = tile.target, let url = URL(string: raw),
               let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http" {
                NSWorkspace.shared.open(url)
            }
            return
        case .builtIn:
            break
        }
        guard let tb else { return }
        switch tile.id {
        case "commandBar":
            CommandBarController.shared.open(topBar: tb)
        case "clipboard":
            tb.selectedTab = .clipboard
            NotchControllerBridge.controller?.openFromAccessibility()
        case "scratchpad":
            QuickUtilitiesController.shared.openScratchpad(topBar: tb)
        case "quickToggles":
            QuickUtilitiesController.shared.openQuickToggles(topBar: tb)
        case "quitApps":
            QuickUtilitiesController.shared.openQuitApps(topBar: tb)
        case "floatingShelf":
            FloatingShelfController.shared.open(topBar: tb)
        case "cameraPreview":
            CameraPreviewController.shared.toggle()
        case "cleaningLock":
            QuickUtilitiesController.shared.startCleaningLock()
        case "finderNewFile":
            if SettingsStore.shared.bool(FinderNewFilePolicy.settingID) {
                FinderUtilityController.shared.openNewFilePicker(topBar: tb)
            }
        case "nextWallpaper":
            _ = WallpaperController.shared.nextWallpaper(step: 1, topBar: tb)
        default:
            break
        }
    }

    private func makePanel(frame: NSRect) -> BorderlessKeyPanel {
        BorderlessKeyPanel(
            contentRect: frame,
            nonActivating: true,
            level: NSWindow.Level(rawValue: GlanceTopBar.windowLayer + 1)
        )
    }

    private func installKeyMonitor(for target: BorderlessKeyPanel) {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        let targetWindowNumber = target.windowNumber
        keyMonitor = Self.installLocalKeys(
            targetWindowNumber: targetWindowNumber,
            isEditing: { [weak self] in self?.isEditing ?? false },
            tileCount: { [weak self] in self?.tiles.count ?? 0 },
            onEscape: { [weak self] in
                guard let self else { return }
                if self.isEditing {
                    self.isEditing = false
                    self.resizePanelIfOpen()
                } else {
                    self.close()
                }
            },
            onMove: { [weak self] delta in self?.moveSelection(delta: delta) },
            onReturn: { [weak self] in self?.triggerSelected() },
            onDigit: { [weak self] index in
                guard let self, !self.isEditing, self.tiles.indices.contains(index) else { return }
                self.trigger(self.tiles[index])
            }
        )
    }

    /// Physical ANSI digit keyCodes 1...9 so non-US layouts (e.g. AZERTY) activate the same slot.
    private nonisolated static let digitKeyCodes: [UInt16: Int] = [
        18: 0, 19: 1, 20: 2, 21: 3, 23: 4, 22: 5, 26: 6, 28: 7, 25: 8,
    ]

    private nonisolated static func installLocalKeys(
        targetWindowNumber: Int,
        isEditing: @escaping @MainActor @Sendable () -> Bool,
        tileCount: @escaping @MainActor @Sendable () -> Int,
        onEscape: @escaping @MainActor @Sendable () -> Void,
        onMove: @escaping @MainActor @Sendable (Int) -> Void,
        onReturn: @escaping @MainActor @Sendable () -> Void,
        onDigit: @escaping @MainActor @Sendable (Int) -> Void
    ) -> Any? {
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard targetWindowNumber > 0, event.windowNumber == targetWindowNumber else { return event }
            let mods = event.modifierFlags.intersection([.command, .control, .option])
            if event.keyCode == 53 {
                MainActor.assumeIsolated { onEscape() }
                return nil
            }
            let editing = MainActor.assumeIsolated { isEditing() }
            if editing { return event }
            guard mods.isEmpty else { return event }
            let count = MainActor.assumeIsolated { tileCount() }
            switch event.keyCode {
            case 123: // Left
                MainActor.assumeIsolated { onMove(-1) }
                return nil
            case 124: // Right
                MainActor.assumeIsolated { onMove(1) }
                return nil
            case 126: // Up
                MainActor.assumeIsolated { onMove(-4) }
                return nil
            case 125: // Down
                MainActor.assumeIsolated { onMove(4) }
                return nil
            case 48: // Tab / Shift+Tab
                let step = event.modifierFlags.contains(.shift) ? -1 : 1
                MainActor.assumeIsolated { onMove(step) }
                return nil
            case 36, 76: // Return / Enter
                MainActor.assumeIsolated { onReturn() }
                return nil
            default:
                break
            }
            if let idx = Self.digitKeyCodes[event.keyCode], idx < count {
                MainActor.assumeIsolated { onDigit(idx) }
                return nil
            }
            if let chars = event.charactersIgnoringModifiers,
               let digit = Int(chars),
               digit >= 1 && digit <= min(9, count) {
                MainActor.assumeIsolated { onDigit(digit - 1) }
                return nil
            }
            return event
        }
    }
}

private struct QuickPanelView: View {
    let controller: QuickPanelController
    @State private var urlTitleDraft = ""
    @State private var urlDraft = ""
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 4)

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "bolt.fill")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Theme.bolt)
                Text("Quick Panel")
                    .font(TopBarStyle.label(12, .bold))
                    .foregroundStyle(Theme.cloudPrimary)
                Spacer()
                Button(controller.isEditing ? "Done" : "Edit") {
                    controller.isEditing.toggle()
                    controller.resizePanelIfOpen()
                }
                .buttonStyle(PressableStyle())
                .font(TopBarStyle.label(9.5, .semibold))
                .foregroundStyle(controller.isEditing ? Theme.accent : Theme.cloudSecondary)
                if !controller.isEditing {
                    Text("1-\(min(9, controller.tiles.count)), arrows, Esc")
                        .font(TopBarStyle.label(9.5).monospacedDigit())
                        .foregroundStyle(Theme.cloudQuiet)
                }
            }
            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(Array(controller.tiles.enumerated()), id: \.element.id) { idx, tile in
                    let selected = !controller.isEditing && idx == controller.selectedIndex
                    VStack(spacing: 4) {
                        Button {
                            if !controller.isEditing {
                                controller.trigger(tile)
                            }
                        } label: {
                            VStack(spacing: 5) {
                                Image(systemName: tile.symbol)
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(selected ? Theme.accent : Theme.cloudPrimary)
                                Text(tile.title)
                                    .font(TopBarStyle.label(9.5, .semibold))
                                    .foregroundStyle(Theme.cloudPrimary)
                                    .lineLimit(1)
                                Text(tile.shortcutHint.isEmpty ? " " : tile.shortcutHint)
                                    .font(TopBarStyle.label(8.5).monospacedDigit())
                                    .foregroundStyle(Theme.cloudQuiet)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(selected ? Theme.accent.opacity(0.18) : Color.white.opacity(0.07))
                                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .strokeBorder(selected ? Theme.accent.opacity(0.75) : Color.white.opacity(0.08), lineWidth: 1))
                            )
                            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        .buttonStyle(PressableStyle())
                        .accessibilityLabel("\(tile.title), shortcut \(tile.shortcutHint)")
                        .accessibilityAddTraits(selected ? [.isSelected] : [])

                        if controller.isEditing {
                            HStack(spacing: 4) {
                                Button {
                                    controller.moveTile(at: idx, delta: -1)
                                } label: {
                                    Image(systemName: "chevron.left").font(.system(size: 8.5, weight: .bold))
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle(Theme.cloudSecondary)
                                .disabled(idx == 0)
                                Button {
                                    controller.moveTile(at: idx, delta: 1)
                                } label: {
                                    Image(systemName: "chevron.right").font(.system(size: 8.5, weight: .bold))
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle(Theme.cloudSecondary)
                                .disabled(idx >= controller.tiles.count - 1)
                                Spacer(minLength: 0)
                                Button {
                                    controller.removeTile(id: tile.id)
                                } label: {
                                    Image(systemName: "trash").font(.system(size: 8.5, weight: .semibold))
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle(Theme.rose)
                                .accessibilityLabel("Remove \(tile.title)")
                            }
                            .padding(.horizontal, 4)
                        }
                    }
                }
            }

            if controller.isEditing {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Button("+ App / File") { controller.addAppOrFileTile(chooseDirectories: false) }
                            .buttonStyle(GSButtonStyle())
                        Button("+ Folder") { controller.addAppOrFileTile(chooseDirectories: true) }
                            .buttonStyle(GSButtonStyle())
                        Spacer()
                        Button("Reset") { controller.resetTilesToDefaults() }
                            .buttonStyle(GSButtonStyle())
                    }
                    HStack(spacing: 6) {
                        TextField("Label", text: $urlTitleDraft)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 96)
                        TextField("https://example.com", text: $urlDraft)
                            .textFieldStyle(.roundedBorder)
                        Button("Add Link") {
                            controller.addURLTile(title: urlTitleDraft, urlString: urlDraft)
                            urlTitleDraft = ""
                            urlDraft = ""
                        }
                        .buttonStyle(GSButtonStyle())
                        .disabled(!urlDraft.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().hasPrefix("http"))
                    }
                }
                .padding(.top, 2)
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.black.opacity(0.95))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
        )
        .preferredColorScheme(.dark)
    }
}
