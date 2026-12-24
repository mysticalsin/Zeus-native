import AppKit
import ApplicationServices
import SwiftUI
import ZeusCore

/// Non-activating confirmation card for gated pointing actions (for example clipboard writes or risky inserts).
/// Never becomes key or main, stays excluded from screen capture, and leaves the clipboard untouched on decline.
@MainActor
final class PointingConfirmationCardController {
    private var panel: PointingConfirmationPanel?
    private var escapeMonitors: [Any] = []
    private var activeID: String?
    var visibleInShare = false
    var onAccept: ((String) -> Void)?
    var onDecline: ((String) -> Void)?

    var isVisible: Bool { panel?.isVisible == true }
    var activeCardID: String? { activeID }
    var ownedWindows: [NSWindow] { panel.map { [$0] } ?? [] }

    isolated deinit {
        hide()
    }

    func show(_ card: PointingActionCard, near point: CGPoint) {
        present(.action(card), near: point)
    }

    func showURLConfirmation(id: String, host: String, summary: String, near point: CGPoint) {
        present(.openURL(id: id, host: host, summary: summary), near: point)
    }

    func applyScreenSharePolicy(visibleInShare: Bool) {
        self.visibleInShare = visibleInShare
        if let panel {
            ZeusWindowSharing.apply(to: panel, visibleInShare: visibleInShare, surface: .zeusStandard)
        }
    }

    private func present(_ presentation: PointingConfirmationPresentation, near point: CGPoint) {
        hide()
        activeID = presentation.id
        let size = CGSize(width: 320, height: 112)
        let origin = Self.frameOrigin(near: point, size: size)
        let rect = NSRect(origin: origin, size: size)
        let created = PointingConfirmationPanel(
            contentRect: rect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        ZeusWindowSharing.applyCurrent(to: created)
        created.isOpaque = false
        created.backgroundColor = .clear
        created.hasShadow = true
        created.animationBehavior = .none
        created.isReleasedWhenClosed = false
        created.hidesOnDeactivate = false
        created.level = .screenSaver
        created.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        ZeusWindowSharing.apply(to: created, visibleInShare: visibleInShare, surface: .zeusStandard)

        let id = presentation.id
        let view = PointingConfirmationCardView(
            presentation: presentation,
            onAccept: { [weak self] in
                self?.hide()
                self?.onAccept?(id)
            },
            onDecline: { [weak self] in
                self?.hide()
                self?.onDecline?(id)
            }
        )
        let host = FirstMouseHostingView(rootView: view)
        host.sizingOptions = []
        created.contentView = host
        created.setFrame(rect, display: true)
        panel = created
        created.orderFrontRegardless()
        installEscapeMonitor()
    }

    func hide() {
        removeEscapeMonitor()
        activeID = nil
        if let existing = panel {
            panel = nil
            existing.orderOut(nil)
            existing.contentView = nil
            existing.close()
        }
    }

    private func installEscapeMonitor() {
        removeEscapeMonitor()
        escapeMonitors = PointingConfirmationMonitors.installEscape { [weak self] in
            guard let self, let id = self.activeID else { return }
            self.hide()
            self.onDecline?(id)
        }
    }

    private func removeEscapeMonitor() {
        for monitor in escapeMonitors {
            NSEvent.removeMonitor(monitor)
        }
        escapeMonitors.removeAll()
    }

    private static func frameOrigin(near point: CGPoint, size: CGSize) -> CGPoint {
        let screen = NSScreen.screens.first { $0.frame.contains(point) } ?? NSScreen.main
        let bounds = screen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let rawX = point.x + 18
        let rawY = point.y - size.height - 18
        let x = min(max(bounds.minX + 12, rawX), bounds.maxX - size.width - 12)
        let y = min(max(bounds.minY + 12, rawY), bounds.maxY - size.height - 12)
        return CGPoint(x: x, y: y)
    }
}

private enum PointingConfirmationPresentation {
    case action(PointingActionCard)
    case openURL(id: String, host: String, summary: String)

    var id: String {
        switch self {
        case .action(let card): card.id
        case .openURL(let id, _, _): id
        }
    }

    var symbol: String {
        switch self {
        case .action(let card): card.kind == .writeClipboard ? "doc.on.clipboard" : "text.cursor"
        case .openURL: "safari"
        }
    }

    var title: String {
        switch self {
        case .action(let card):
            switch card.kind {
            case .writeClipboard: "Copy to clipboard"
            case .insertText: "Insert text"
            }
        case .openURL(_, let host, _):
            "Open \(host)"
        }
    }

    var summary: String {
        switch self {
        case .action(let card): card.summary
        case .openURL(_, _, let summary): summary
        }
    }

    var acceptLabel: String {
        switch self {
        case .action(let card):
            switch card.kind {
            case .writeClipboard: "Copy"
            case .insertText: "Insert"
            }
        case .openURL:
            "Open"
        }
    }
}

private enum PointingConfirmationMonitors {
    nonisolated static func installEscape(_ onEscape: @escaping @MainActor @Sendable () -> Void) -> [Any] {
        var installed: [Any] = []
        if let global = NSEvent.addGlobalMonitorForEvents(matching: .keyDown, handler: { event in
            guard event.keyCode == 53 else { return }
            MainActor.assumeIsolated { onEscape() }
        }) {
            installed.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { event in
            guard event.keyCode == 53 else { return event }
            MainActor.assumeIsolated { onEscape() }
            return nil
        }) {
            installed.append(local)
        }
        return installed
    }
}

private final class PointingConfirmationPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private struct PointingConfirmationCardView: View {
    let presentation: PointingConfirmationPresentation
    let onAccept: () -> Void
    let onDecline: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: presentation.symbol)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.bolt)
                Text(verbatim: presentation.title)
                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.cloudPrimary)
                Spacer(minLength: 4)
            }
            Text(verbatim: presentation.summary)
                .font(.system(size: 12, weight: .regular))
                .foregroundStyle(Theme.cloudSecondary)
                .lineLimit(2)
            HStack(spacing: 8) {
                Spacer(minLength: 0)
                Button("Decline", action: onDecline)
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.cloudSecondary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(Color.white.opacity(0.08)))
                Button(presentation.acceptLabel, action: onAccept)
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.storm)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(Theme.bolt))
            }
        }
        .padding(14)
        .frame(width: 320)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.black.opacity(0.94)))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(presentation.title): \(presentation.summary)")
    }
}

/// Live pointing action sink: writes clipboard with undo support and inserts text only into non-secure focused fields.
@MainActor
final class LivePointingActionSink: PointingActionSink {
    private(set) var previousClipboard: String?

    nonisolated func writeClipboard(_ text: String) {
        if Thread.isMainThread {
            MainActor.assumeIsolated { self.writeClipboardOnMain(text) }
        } else {
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated { self?.writeClipboardOnMain(text) }
            }
        }
    }

    private func writeClipboardOnMain(_ text: String) {
        let board = NSPasteboard.general
        previousClipboard = board.string(forType: .string)
        board.clearContents()
        board.setString(text, forType: .string)
    }

    @discardableResult
    func undoClipboard() -> Bool {
        guard let previous = previousClipboard else { return false }
        let board = NSPasteboard.general
        board.clearContents()
        board.setString(previous, forType: .string)
        previousClipboard = nil
        return true
    }

    nonisolated func insertText(_ text: String) {
        if Thread.isMainThread {
            MainActor.assumeIsolated { Self.insertTextOnMain(text) }
        } else {
            DispatchQueue.main.async {
                MainActor.assumeIsolated { Self.insertTextOnMain(text) }
            }
        }
    }

    private static func insertTextOnMain(_ text: String) {
        guard AXIsProcessTrusted(), !PointingTargetProbe.isFocusedElementSecure() else { return }
        let system = AXUIElementCreateSystemWide()
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(system, kAXFocusedUIElementAttribute as CFString, &focused) == .success,
              let focused, CFGetTypeID(focused) == AXUIElementGetTypeID() else { return }
        let element = focused as! AXUIElement
        var subroleRef: CFTypeRef?
        var roleRef: CFTypeRef?
        _ = AXUIElementCopyAttributeValue(element, kAXSubroleAttribute as CFString, &subroleRef)
        _ = AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &roleRef)
        if (subroleRef as? String) == "AXSecureTextField" || (roleRef as? String) == "AXSecureTextField" { return }
        _ = AXUIElementSetAttributeValue(element, kAXSelectedTextAttribute as CFString, text as CFTypeRef)
    }
}
