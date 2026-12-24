import AppKit
import Observation
import SwiftUI
import ZeusCore

/// Click-through transparent full-display annotation overlay for Desktop Copilot marks
/// (`label` with directional pointer pill, `box` highlight, and `line` vector).
/// Auto-clears after 7 seconds, excludes itself from screen capture, and honors Reduce Motion.
@MainActor
@Observable
final class DesktopOverlayMarksController {
    static let shared = DesktopOverlayMarksController()

    struct Mark: Identifiable, Equatable {
        let id = UUID()
        let step: DesktopActionStep
    }

    private(set) var marks: [Mark] = []
    private(set) var displayFrame: CGRect = .zero

    @ObservationIgnored private var panel: NSPanel?
    @ObservationIgnored private var clearTask: Task<Void, Never>?
    @ObservationIgnored private var screenObserver: NSObjectProtocol?

    init() {
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.clear() }
        }
    }

    func show(mark step: DesktopActionStep, on screen: NSScreen? = nil) {
        guard step.action.isOverlayMark else { return }
        marks.append(Mark(step: step))
        if let targetScreen = screen ?? NSScreen.screens.first ?? NSScreen.main {
            displayFrame = targetScreen.frame
            ensurePanel(frame: targetScreen.frame)
            panel?.setFrame(targetScreen.frame, display: true)
            panel?.orderFrontRegardless()
        }

        if let text = step.text, !text.isEmpty, let app = NSApp {
            let announcement = "\(step.action.reviewTitle): \(text)"
            NSAccessibility.post(
                element: app as Any,
                notification: .announcementRequested,
                userInfo: [
                    .announcement: announcement,
                    .priority: NSAccessibilityPriorityLevel.medium.rawValue,
                ]
            )
        }

        clearTask?.cancel()
        clearTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(7))
            guard !Task.isCancelled else { return }
            self?.clear()
        }
    }

    func clear() {
        clearTask?.cancel()
        clearTask = nil
        marks.removeAll()
        panel?.orderOut(nil)
    }

    private func ensurePanel(frame: CGRect) {
        if let panel {
            ZeusWindowSharing.apply(to: panel, visibleInShare: false, surface: .zeusStandard)
            return
        }
        let p = DesktopOverlayMarksWindow(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        ZeusWindowSharing.applyCurrent(to: p)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.ignoresMouseEvents = true
        p.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 2)
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        p.isReleasedWhenClosed = false
        ZeusWindowSharing.apply(to: p, visibleInShare: false, surface: .zeusStandard)
        p.contentView = NSHostingView(rootView: DesktopOverlayMarksView(controller: self))
        panel = p
    }
}

private final class DesktopOverlayMarksWindow: NSPanel, CaptureAlwaysExcludedPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private struct DesktopOverlayMarksView: View {
    let controller: DesktopOverlayMarksController

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                ForEach(controller.marks) { mark in
                    markView(mark.step, size: geo.size)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
        }
        .allowsHitTesting(false)
        .ignoresSafeArea()
    }

    @ViewBuilder
    private func markView(_ step: DesktopActionStep, size: CGSize) -> some View {
        let sx = CGFloat((step.x ?? 500) / 1000.0) * size.width
        let sy = CGFloat((step.y ?? 400) / 1000.0) * size.height
        let sw = CGFloat((step.w ?? 0) / 1000.0) * size.width
        let sh = CGFloat((step.h ?? 0) / 1000.0) * size.height

        switch step.action {
        case .label:
            let flipBelow = sy < 86 && sy < size.height * 0.5
            let pillText = step.text ?? ""
            let clampedX = min(max(sx, 80), max(80, size.width - 80))
            VStack(spacing: 4) {
                if flipBelow {
                    Image(systemName: "arrowtriangle.up.fill")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(Color(red: 0.09, green: 0.40, blue: 0.91))
                        .shadow(color: .white.opacity(0.9), radius: 2)
                }
                Text(pillText)
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Color(red: 0.09, green: 0.40, blue: 0.91))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(.white.opacity(0.85), lineWidth: 1.5)
                    )
                    .shadow(color: .black.opacity(0.28), radius: 10, y: 4)
                    .frame(maxWidth: max(180, size.width * 0.36))
                if !flipBelow {
                    Image(systemName: "arrowtriangle.down.fill")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(Color(red: 0.09, green: 0.40, blue: 0.91))
                        .shadow(color: .white.opacity(0.9), radius: 2)
                }
            }
            .position(x: clampedX, y: flipBelow ? min(size.height - 36, sy + 36) : max(36, sy - 36))

        case .box:
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color(red: 0.27, green: 0.66, blue: 1.0).opacity(0.11))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(Color(red: 0.14, green: 0.47, blue: 1.0), lineWidth: 3)
                    )
                    .shadow(color: .white.opacity(0.65), radius: 2)
                    .frame(width: max(8, sw), height: max(8, sh))
                    .offset(x: sx, y: sy)

                if let caption = step.text, !caption.isEmpty {
                    Text(caption)
                        .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            Capsule(style: .continuous)
                                .fill(Color(red: 0.09, green: 0.40, blue: 0.91))
                        )
                        .offset(
                            x: min(max(8, sx), max(8, size.width - 220)),
                            y: max(8, sy - 32)
                        )
                }
            }

        case .line:
            ZStack(alignment: .topLeading) {
                Path { path in
                    path.move(to: CGPoint(x: sx, y: sy))
                    path.addLine(to: CGPoint(x: sx + sw, y: sy + sh))
                }
                .stroke(
                    Color(red: 0.15, green: 0.48, blue: 1.0),
                    style: StrokeStyle(lineWidth: 5, lineCap: .round)
                )
                .shadow(color: .white.opacity(0.75), radius: 2)

                if let caption = step.text, !caption.isEmpty {
                    Text(caption)
                        .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            Capsule(style: .continuous)
                                .fill(Color(red: 0.09, green: 0.40, blue: 0.91))
                        )
                        .offset(
                            x: min(max(8, sx), max(8, size.width - 220)),
                            y: max(8, sy - 32)
                        )
                }
            }

        default:
            EmptyView()
        }
    }
}
