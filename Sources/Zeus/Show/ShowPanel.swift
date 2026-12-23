import AppKit
import QuartzCore
import SwiftUI
import UniformTypeIdentifiers
import ZeusCore

/// Where the sheet sits: 55% of the screen under the pointer, 760 to 1180 points wide, 12 points below
/// the notch or the menu bar.
enum ShowPanelLayout {
    static let gap: CGFloat = 12
    static let chromeHeight: CGFloat = 104

    static func frame(screen: NSRect, visible: NSRect, safeAreaTop: CGFloat) -> NSRect {
        let top = min(visible.maxY, screen.maxY - safeAreaTop) - gap
        let ratio = CGFloat(BoardMetrics.sheet.height / BoardMetrics.sheet.width)
        var width = min(1180, max(760, screen.width * 0.55))
        width = min(width, visible.width - 2 * gap)
        // A short screen limits the width through the height.
        width = min(width, (top - visible.minY - gap - chromeHeight) / ratio)
        width = max(320, width.rounded())
        let height = (width * ratio).rounded() + chromeHeight
        return NSRect(x: (screen.midX - width / 2).rounded(), y: (top - height).rounded(), width: width, height: height)
    }
}

/// Never takes focus: buttons work, the app in front stays in front.
final class ShowWindow: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// The floating sheet under the notch. It covers only itself, so clicks elsewhere reach the app below.
@MainActor
final class ShowPanel: ShowStaging {
    private var window: ShowWindow?
    private var monitors: [Any] = []
    private weak var director: ShowDirector?

    static func makeWindow(size: NSSize) -> ShowWindow {
        let window = ShowWindow(contentRect: NSRect(origin: .zero, size: size),
                                styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        window.animationBehavior = .none
        window.isFloatingPanel = true
        window.becomesKeyOnlyIfNeeded = true
        window.hidesOnDeactivate = false
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        return window
    }

    /// What the panel shows: the sheet, the caption and the controls.
    static func makeContent(_ director: ShowDirector, size: NSSize, save: @escaping () -> Void) -> NSView {
        let host = NSHostingView(rootView: ShowChromeView(director: director, save: save))
        host.sizingOptions = []
        host.frame = NSRect(origin: .zero, size: size)
        host.wantsLayer = true
        return host
    }

    func present(_ director: ShowDirector) {
        self.director = director
        guard !TopBarStyle.isSnapshot else { return }
        if window?.isVisible == true { return }
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main else { return }
        let frame = ShowPanelLayout.frame(screen: screen.frame, visible: screen.visibleFrame,
                                          safeAreaTop: screen.safeAreaInsets.top)
        let panel = window ?? Self.makeWindow(size: frame.size)
        panel.setFrame(frame, display: false)
        let host = Self.makeContent(director, size: frame.size, save: { [weak self] in self?.save() })
        panel.contentView = host
        ZeusWindowSharing.apply(to: panel, visibleInShare: Self.visibleInShare(), surface: .zeusStandard, force: true)
        window = panel
        panel.orderFrontRegardless()
        feed(host, reduceMotion: director.reduceMotion)
        installEscape()
    }

    func dismiss() {
        removeEscape()
        window?.orderOut(nil)
        window?.contentView = nil
        window?.close()
        window = nil
        director = nil
    }

    /// The paper comes out of the notch; with Reduce Motion it simply appears.
    private func feed(_ view: NSView, reduceMotion: Bool) {
        guard let layer = view.layer else { return }
        let animation: CABasicAnimation
        if reduceMotion {
            animation = CABasicAnimation(keyPath: "opacity")
            animation.fromValue = 0
            animation.toValue = 1
            animation.duration = 0.12
        } else {
            animation = CABasicAnimation(keyPath: "transform.translation.y")
            // The hosting view's layer is flipped, so a negative offset is above the window.
            animation.fromValue = view.isFlipped ? -view.bounds.height : view.bounds.height
            animation.toValue = 0
            animation.duration = 0.42
            animation.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 0.8, 0.24, 1)
        }
        layer.add(animation, forKey: "feed")
    }

    // MARK: Escape

    private func installEscape() {
        guard monitors.isEmpty else { return }
        // A global key monitor needs the Accessibility permission the pointing hotkey already uses.
        if AccessibilityGate.trusted, let global = NSEvent.addGlobalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in
            guard event.keyCode == 53 else { return }
            MainActor.assumeIsolated { self?.director?.close() }
        }) {
            monitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in
            guard event.keyCode == 53 else { return event }
            MainActor.assumeIsolated { self?.director?.close() }
            return event
        }) {
            monitors.append(local)
        }
    }

    private func removeEscape() {
        for monitor in monitors { NSEvent.removeMonitor(monitor) }
        monitors.removeAll()
    }

    // MARK: Save

    /// Only ever on a click: the finished sheet as a picture, where the person says.
    private func save() {
        guard let director, let drawing = director.drawing else { return }
        let theme: BoardTheme = window?.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? .night : .day
        let language = director.language
        let beat = max(0, director.beatCount - 1)
        director.pause()
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = "Zeus show.png"
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            Task.detached(priority: .userInitiated) {
                guard let image = BoardRenderer.image(drawing, at: .end(ofBeat: beat), theme: theme, scale: 2,
                                                      options: BoardRenderOptions(language: language, nib: .hidden,
                                                                                  dimsEarlierBeats: false)),
                      let data = BoardRenderer.png(image) else { return }
                try? data.write(to: url, options: .atomic)
            }
        }
    }

    private static func visibleInShare() -> Bool {
        ZeusWindowSharing.policy(showInScreenSharing: SettingsStore.shared.bool(ZeusScreenSharePolicy.showInSharingKey),
                                 meetingActive: MeetingState.active, teleprompterSessionHidden: false)
    }
}
