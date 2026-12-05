import AppKit
import Observation
import SwiftUI
import ZeusCore

/// Opt-in floating Quick Panel favorites palette (#41).
///
/// Launches off (`quickPanel.enabled` = false). Opened via hotkey (`shortcut.util.quickPanel`, e.g. Ctrl+Cmd+V)
/// or Command Bar; pressing digits `1`-`8` launches the corresponding tool immediately, Escape closes.
@MainActor
@Observable
final class QuickPanelController {
    static let shared = QuickPanelController()

    private(set) var isVisible = false

    @ObservationIgnored private var panel: BorderlessKeyPanel?
    @ObservationIgnored private weak var topBar: TopBarModel?
    @ObservationIgnored private var keyMonitor: Any?
    @ObservationIgnored private var resignObserver: NSObjectProtocol?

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
        let size = NSSize(width: 400, height: 220)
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
            MainActor.assumeIsolated { self?.close() }
        }
    }

    func sync() {
        if !SettingsStore.shared.bool(QuickPanelPolicy.enabledSettingID) {
            close()
        }
    }

    func close() {
        isVisible = false
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        if let resignObserver { NotificationCenter.default.removeObserver(resignObserver) }
        resignObserver = nil
        panel?.orderOut(nil)
    }

    func trigger(_ tile: QuickPanelPolicy.Tile) {
        let tb = topBar
        close()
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
        let tileCount = QuickPanelPolicy.defaultTiles.count
        keyMonitor = Self.installLocalKeys(
            targetWindowNumber: targetWindowNumber,
            tileCount: tileCount,
            onEscape: { [weak self] in self?.close() },
            onDigit: { [weak self] index in
                guard let self, QuickPanelPolicy.defaultTiles.indices.contains(index) else { return }
                self.trigger(QuickPanelPolicy.defaultTiles[index])
            }
        )
    }

    private nonisolated static func installLocalKeys(
        targetWindowNumber: Int,
        tileCount: Int,
        onEscape: @escaping @MainActor @Sendable () -> Void,
        onDigit: @escaping @MainActor @Sendable (Int) -> Void
    ) -> Any? {
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard targetWindowNumber > 0, event.windowNumber == targetWindowNumber else { return event }
            if event.keyCode == 53 {
                Task { @MainActor in onEscape() }
                return nil
            }
            if let chars = event.charactersIgnoringModifiers,
               let digit = Int(chars),
               digit >= 1 && digit <= tileCount {
                Task { @MainActor in onDigit(digit - 1) }
                return nil
            }
            return event
        }
    }
}

private struct QuickPanelView: View {
    let controller: QuickPanelController
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 4)

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "bolt.fill")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Theme.bolt)
                Text("Quick Panel")
                    .font(TopBarStyle.label(12, .bold))
                    .foregroundStyle(Theme.cloudPrimary)
                Spacer()
                Text("1-8 or Esc")
                    .font(TopBarStyle.label(9.5).monospacedDigit())
                    .foregroundStyle(Theme.cloudQuiet)
            }
            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(QuickPanelPolicy.defaultTiles) { tile in
                    Button {
                        controller.trigger(tile)
                    } label: {
                        VStack(spacing: 5) {
                            Image(systemName: tile.symbol)
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(Theme.cloudPrimary)
                            Text(tile.title)
                                .font(TopBarStyle.label(9.5, .semibold))
                                .foregroundStyle(Theme.cloudPrimary)
                                .lineLimit(1)
                            Text(tile.shortcutHint)
                                .font(TopBarStyle.label(8.5).monospacedDigit())
                                .foregroundStyle(Theme.cloudQuiet)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(Color.white.opacity(0.07))
                                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.white.opacity(0.08), lineWidth: 1))
                        )
                        .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(PressableStyle())
                    .accessibilityLabel("\(tile.title), shortcut \(tile.shortcutHint)")
                }
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.black.opacity(0.95))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
        )
    }
}
