import AppKit
import Carbon.HIToolbox
import Observation
import SwiftUI
import ZeusCore

struct DesktopActionReviewRequest: @unchecked Sendable {
    let step: DesktopActionStep
    let controlName: String?
    let previewImage: NSImage?
    let markerPoint: CGPoint?
    let previewSize: CGSize?
}

/// Non-activating, capture-protected visual review card for model-proposed desktop actions
/// (adapted from saadkamal/opensky controls/review.js, MIT License).
///
/// - Shows a 240x108 cropped target preview with crosshair for clicks, or action text/duration.
/// - Registers Cmd+Shift+Return ("Allow once") and Esc ("Cancel") ONLY while visible.
/// - Auto-cancels after 24 seconds or on display change / explicit cancel / stop.
@MainActor
@Observable
final class DesktopActionReviewController {
    static let shared = DesktopActionReviewController()

    private(set) var isReviewing = false
    private(set) var reviewCount: UInt64 = 0
    private(set) var activeRequest: DesktopActionReviewRequest?

    /// Test seam: overrides UI approval deterministically without raising a floating window.
    @ObservationIgnored var approvalOverride: (@MainActor (DesktopActionReviewRequest) async -> Bool)?

    @ObservationIgnored private var panel: NSPanel?
    @ObservationIgnored private var continuation: CheckedContinuation<Bool, Never>?
    @ObservationIgnored private var timeoutTask: Task<Void, Never>?
    @ObservationIgnored private var globalKeyMonitor: Any?
    @ObservationIgnored private var localKeyMonitor: Any?
    @ObservationIgnored private var screenObserver: NSObjectProtocol?

    init() {
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                if self?.isReviewing == true {
                    self?.resolve(allowed: false)
                }
            }
        }
    }

    func requestApproval(_ request: DesktopActionReviewRequest) async -> Bool {
        guard !Task.isCancelled else { return false }
        if let approvalOverride {
            reviewCount &+= 1
            return await approvalOverride(request)
        }
        guard !isReviewing else { return false }
        isReviewing = true
        reviewCount &+= 1
        let token = reviewCount
        activeRequest = request

        return await withTaskCancellationHandler {
            await withCheckedContinuation { cont in
                self.continuation = cont
                self.presentPanel(for: request)
                self.installKeyMonitors()
                self.timeoutTask?.cancel()
                self.timeoutTask = Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .seconds(24))
                    guard !Task.isCancelled, let self, self.reviewCount == token else { return }
                    self.resolve(allowed: false)
                }
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                guard let self, self.reviewCount == token else { return }
                self.resolve(allowed: false)
            }
        }
    }

    func cancelActive() {
        resolve(allowed: false)
    }

    func resolve(allowed: Bool) {
        guard isReviewing || continuation != nil else { return }
        timeoutTask?.cancel()
        timeoutTask = nil
        removeKeyMonitors()
        panel?.orderOut(nil)
        activeRequest = nil
        isReviewing = false
        let cont = continuation
        continuation = nil
        cont?.resume(returning: allowed)
    }

    private func presentPanel(for request: DesktopActionReviewRequest) {
        let width: CGFloat = 404
        let height: CGFloat = request.previewImage != nil ? 302 : 200
        let screen = NSScreen.screens.first ?? NSScreen.main
        let area = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        let origin = NSPoint(
            x: (area.midX - width / 2.0).rounded(),
            y: (area.midY - height / 2.0).rounded()
        )
        let frame = NSRect(origin: origin, size: NSSize(width: width, height: height))

        let p: NSPanel
        if let existing = panel {
            p = existing
        } else {
            p = DesktopActionReviewWindow(
                contentRect: frame,
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = true
            p.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 3)
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
            p.isReleasedWhenClosed = false
            panel = p
        }
        // Always exclude the approval card from screen capture so models never see or spoof it.
        ZeusWindowSharing.apply(to: p, visibleInShare: false, surface: .zeusStandard, force: true)
        p.sharingType = .none
        p.setFrame(frame, display: true)
        p.contentView = NSHostingView(rootView: DesktopActionReviewCardView(controller: self, request: request))
        p.orderFrontRegardless()
    }

    private func installKeyMonitors() {
        removeKeyMonitors()
        let monitors = Self.createMonitors { [weak self] allowed in
            Task { @MainActor in
                self?.resolve(allowed: allowed)
            }
        }
        globalKeyMonitor = monitors.global
        localKeyMonitor = monitors.local
    }

    private func removeKeyMonitors() {
        if let globalKeyMonitor { NSEvent.removeMonitor(globalKeyMonitor) }
        if let localKeyMonitor { NSEvent.removeMonitor(localKeyMonitor) }
        globalKeyMonitor = nil
        localKeyMonitor = nil
    }

    private nonisolated static func createMonitors(
        onDecision: @escaping @Sendable (Bool) -> Void
    ) -> (global: Any?, local: Any?) {
        func decision(for event: NSEvent) -> Bool? {
            let flags = event.modifierFlags.intersection([.command, .shift, .control, .option])
            if event.keyCode == UInt16(kVK_Escape), flags.isEmpty {
                return false
            }
            if (event.keyCode == UInt16(kVK_Return) || event.keyCode == UInt16(kVK_ANSI_KeypadEnter)),
               flags == [.command, .shift] {
                return true
            }
            return nil
        }

        let global = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { event in
            if let allow = decision(for: event) { onDecision(allow) }
        }
        let local = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if let allow = decision(for: event) {
                onDecision(allow)
                return nil
            }
            return event
        }
        return (global, local)
    }
}

private final class DesktopActionReviewWindow: NSPanel, CaptureAlwaysExcludedPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private struct DesktopActionReviewCardView: View {
    let controller: DesktopActionReviewController
    let request: DesktopActionReviewRequest

    private var detailsLine: String {
        let step = request.step
        if step.action.isClick {
            let pctX = Int(((step.x ?? 0) / 10.0).rounded())
            let pctY = Int(((step.y ?? 0) / 10.0).rounded())
            if let name = request.controlName, !name.isEmpty {
                return "\(name) · \(pctX)%, \(pctY)%"
            }
            return "\(pctX)%, \(pctY)%"
        }
        switch step.action {
        case .record:
            return "\(step.seconds ?? 3) s silent recording"
        case .copyRegion:
            return "Replace clipboard with screenshot"
        default:
            return step.text ?? step.action.reviewTitle
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "shield.lefthalf.filled")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color(red: 0.35, green: 0.65, blue: 1.0))
                Text("Review this action")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                Spacer()
                Text(request.step.action.reviewTitle)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color(red: 0.72, green: 0.85, blue: 1.0))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(.white.opacity(0.10)))
            }

            Text(detailsLine)
                .font(.system(size: 13, weight: .medium, design: .monospaced))
                .foregroundStyle(.white.opacity(0.92))
                .lineLimit(2)
                .truncationMode(.tail)

            if let image = request.previewImage {
                ZStack(alignment: .topLeading) {
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: .infinity, maxHeight: 112)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(.white.opacity(0.18), lineWidth: 1)
                        )
                    if let marker = request.markerPoint, let size = request.previewSize, size.width > 0, size.height > 0 {
                        GeometryReader { geo in
                            let scale = min(geo.size.width / size.width, geo.size.height / size.height)
                            let drawnW = size.width * scale
                            let drawnH = size.height * scale
                            let offsetX = (geo.size.width - drawnW) / 2.0
                            let offsetY = (geo.size.height - drawnH) / 2.0
                            let mx = offsetX + marker.x * scale
                            let my = offsetY + marker.y * scale
                            ZStack {
                                Circle()
                                    .stroke(.white, lineWidth: 4.5)
                                    .frame(width: 18, height: 18)
                                Circle()
                                    .stroke(Color(red: 0.08, green: 0.35, blue: 1.0), lineWidth: 2.5)
                                    .frame(width: 18, height: 18)
                            }
                            .position(x: mx, y: my)
                        }
                        .frame(maxWidth: .infinity, maxHeight: 112)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: 112)
            }

            Text("Check the active app before continuing. Esc cancels.")
                .font(.system(size: 11.5))
                .foregroundStyle(.white.opacity(0.64))

            HStack(spacing: 10) {
                Button("Cancel") {
                    controller.resolve(allowed: false)
                }
                .buttonStyle(.plain)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.white.opacity(0.88))
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.white.opacity(0.10)))
                .accessibilityLabel("Cancel proposed desktop action")

                Spacer()

                Button {
                    controller.resolve(allowed: true)
                } label: {
                    HStack(spacing: 6) {
                        Text("Allow once")
                            .font(.system(size: 13, weight: .semibold))
                        Text("⌘⇧↵")
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .opacity(0.8)
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color(red: 0.14, green: 0.45, blue: 0.96))
                    )
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Allow proposed desktop action once")
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(red: 0.08, green: 0.11, blue: 0.16).opacity(0.96))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(.white.opacity(0.16), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.45), radius: 22, y: 10)
    }
}
