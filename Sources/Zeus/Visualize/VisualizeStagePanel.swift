import AppKit
import SwiftUI
import ZeusCore

/// Non-activating resizable floating stage panel for Zeus's native Visualize Studio.
///
/// Follows Zeus overlay window hygiene: disables system animation (`animationBehavior = .none`),
/// enforces `ZeusWindowSharing`, guards `TopBarStyle.isSnapshot`, forwards native close-button events
/// via `NSWindowDelegate`, reuses its mounted hosting view, and explicitly tears down `contentView`
/// before calling `.close()`.
@MainActor
final class VisualizeStagePanel: NSObject, NSWindowDelegate {
    private var panel: NSPanel?
    private var lastVisibleInShare: Bool = true
    private var suppressCloseCallback = false

    var onWindowClose: (() -> Void)?

    var isVisible: Bool {
        panel?.isVisible ?? false
    }

    func show<Content: View>(@ViewBuilder content: () -> Content) {
        guard !TopBarStyle.isSnapshot else { return }
        if let existing = panel {
            if existing.contentView == nil {
                existing.contentView = NSHostingView(rootView: content())
            }
            applyScreenSharePolicy(visibleInShare: currentShareVisibility())
            existing.orderFrontRegardless()
            return
        }

        let targetFrame = defaultCenteredFrame()
        let created = NSPanel(
            contentRect: targetFrame,
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        ZeusWindowSharing.applyCurrent(to: created)
        created.animationBehavior = .none
        created.titleVisibility = .hidden
        created.titlebarAppearsTransparent = true
        created.isMovableByWindowBackground = true
        created.isFloatingPanel = true
        created.hidesOnDeactivate = false
        created.level = .floating
        created.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        created.isReleasedWhenClosed = false
        created.minSize = NSSize(width: 720, height: 480)
        created.backgroundColor = .clear
        created.isOpaque = false
        created.hasShadow = true
        created.delegate = self
        created.contentView = NSHostingView(rootView: content())

        let visible = currentShareVisibility()
        lastVisibleInShare = visible
        ZeusWindowSharing.apply(to: created, visibleInShare: visible, surface: .zeusStandard, force: true)
        created.orderFrontRegardless()
        panel = created
    }

    func focusForInput() {
        panel?.makeKey()
    }

    func applyScreenSharePolicy(visibleInShare: Bool) {
        lastVisibleInShare = visibleInShare
        guard let panel else { return }
        ZeusWindowSharing.apply(to: panel, visibleInShare: visibleInShare, surface: .zeusStandard)
    }

    func hide() {
        panel?.orderOut(nil)
    }

    /// Hides the panel and drops its hosted SceneKit view, so only one stage host is mounted at a time.
    func hide(releasingContent: Bool) {
        panel?.orderOut(nil)
        if releasingContent { panel?.contentView = nil }
    }

    var hasContent: Bool { panel?.contentView != nil }

    func close() {
        guard let existing = panel else { return }
        suppressCloseCallback = true
        existing.delegate = nil
        existing.orderOut(nil)
        existing.contentView = nil
        existing.close()
        panel = nil
        suppressCloseCallback = false
    }

    func windowWillClose(_ notification: Notification) {
        guard !suppressCloseCallback else { return }
        if let existing = panel {
            existing.delegate = nil
            existing.contentView = nil
            panel = nil
        }
        onWindowClose?()
    }

    private func currentShareVisibility() -> Bool {
        let store = SettingsStore.shared
        return ZeusWindowSharing.policy(
            showInScreenSharing: store.bool(ZeusScreenSharePolicy.showInSharingKey),
            meetingActive: MeetingState.active,
            teleprompterSessionHidden: false
        )
    }

    private func defaultCenteredFrame() -> NSRect {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let width = min(980, max(760, visible.width * 0.68))
        let height = min(650, max(500, visible.height * 0.72))
        let x = visible.midX - width * 0.5
        let y = visible.midY - height * 0.5
        return NSRect(x: x.rounded(), y: y.rounded(), width: width.rounded(), height: height.rounded())
    }
}
