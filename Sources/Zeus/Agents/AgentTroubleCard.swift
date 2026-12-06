import AppKit
import SwiftUI
import ZeusCore

/// Lets views that only hold the model reach the controller's few actions.
@MainActor
enum NotchControllerBridge {
    static weak var controller: NotchController?
    static func dismissFailure() { controller?.dismissFailure() }
    static func clickNotificationLine() { controller?.clickNotificationLine() }
    static func alertActions() -> AlertActions {
        AlertActions(open: { controller?.openAlert($0) }, reply: { controller?.replyAlert($0) }, dismiss: { controller?.dismissAlert($0) },
                     snooze: { controller?.snoozeAlert($0) })
    }
    static func alertHover(_ hovered: Bool) { controller?.setAlertHovered(hovered) }
    static func closePeek() { if controller?.model.presentation == .peek { controller?.show(.closed) } }
    /// Close the open panel even when pinned (the header X).
    static func dismissExplicitly() { controller?.dismissExplicitly() }
    static func stopAll() { controller?.stopAllSupervised() }
    static func applyScreenSharePolicy(visibleInShare: Bool) { controller?.applyScreenSharePolicy(visibleInShare: visibleInShare) }

    /// A tap on a system notification's Open action: the open panel on the Agents tab, with that
    /// agent's session picked when it is still running.
    static func openAgent(sessionID: String?) {
        guard let controller else { return }
        if let sessionID, controller.model.sessions.contains(where: { $0.id == sessionID }) {
            controller.model.peekSessionID = sessionID
        }
        controller.topBar?.selectedTab = .agents
        controller.show(.panel)
    }
}

/// The peek card for an agent in trouble: red when its turn failed, amber when it went quiet.
/// The reason wraps, and Open and Accept sit on their own row so the notch outline cannot clip them.
struct AgentTroubleCard: View {
    enum Kind { case failed, stalled }

    let kind: Kind
    let sessionID: String
    let agent: String
    let project: String
    let reason: String
    let barHeight: CGFloat
    let dismiss: () -> Void

    private var cardKind: AgentCardKind { kind == .failed ? .failed : .quiet }

    private var canOpen: Bool { AgentTerminals.shared.canJump(to: sessionID) || TopBarStyle.isSnapshot }

    var body: some View {
        let layout = NotchView.troubleCardLayout(reason: reason, canOpen: canOpen, barHeight: barHeight)
        let metrics = FailedNotificationCardLayout.self
        VStack(alignment: .leading, spacing: metrics.sectionSpacing) {
            header
                .frame(height: metrics.headerHeight)
            VStack(alignment: .leading, spacing: metrics.lineSpacing) {
                ForEach(Array(layout.lines.enumerated()), id: \.offset) { _, line in
                    reasonLine(line, primary: true)
                }
                if let more = layout.moreText {
                    reasonLine(more, primary: false)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(layout.spoken)
            HStack(spacing: 8) {
                Spacer(minLength: 8)
                if layout.showsOpen {
                    TroubleCardButton(title: metrics.openTitle, tint: cardKind.tint, filled: false) {
                        AgentTerminals.shared.jump(to: sessionID)
                        dismiss()
                    }
                    .accessibilityHint("Brings \(agent)'s terminal forward.")
                }
                TroubleCardButton(title: metrics.acceptTitle, tint: Theme.leaf, filled: true, action: dismiss)
                    .accessibilityHint(kind == .failed ? "Clears this failure." : "Clears this notice.")
            }
            .frame(height: metrics.actionRowHeight)
        }
        .padding(.horizontal, metrics.horizontalPadding)
        .padding(.bottom, metrics.bottomPadding)
        .accessibilityElement(children: .contain)
    }

    private var header: some View {
        let hidden = MeetingState.hideDetails
        return HStack(spacing: 10) {
            BotAvatarView.forAgent(agent, state: cardKind.avatarState, size: 30)
                .accessibilityLabel(agent)
            VStack(alignment: .leading, spacing: 1) {
                Text(agent)
                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.cloudPrimary)
                    .lineLimit(1)
                if !hidden, !project.isEmpty {
                    Text(project)
                        .font(.system(size: 10.5, weight: .medium, design: .rounded))
                        .foregroundStyle(Theme.cloudQuiet)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            AgentStatusChip(kind: cardKind)
        }
    }

    private func reasonLine(_ text: String, primary: Bool) -> some View {
        Text(text)
            .font(.system(size: primary ? 12.5 : 12, weight: .medium, design: .rounded))
            .foregroundStyle(primary ? Theme.cloudPrimary : Theme.cloudSecondary)
            .lineLimit(1)
            .frame(maxWidth: .infinity, minHeight: FailedNotificationCardLayout.lineHeight,
                   maxHeight: FailedNotificationCardLayout.lineHeight, alignment: .leading)
    }
}

/// Open and Accept on the failure card. Same capsule as the edit card's Accept, so the hit target is the full label.
private struct TroubleCardButton: View {
    let title: String
    let tint: Color
    let filled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(filled ? Theme.storm : tint)
                .padding(.horizontal, 14)
                .frame(minHeight: 28)
                .background(Capsule().fill(filled ? tint : Color.white.opacity(0.12)))
                .contentShape(Capsule())
        }
        .buttonStyle(PressableStyle())
        .fixedSize(horizontal: true, vertical: true)
        .accessibilityLabel(title)
    }
}

/// Watches the mirrored notifications and puts the newest one on the notch's slim line.
@MainActor
final class NotificationPeeker {
    weak var notch: NotchController?
    private var timer: Timer?
    private var lastSeen: Int64?
    private var lastStamp: Date?
    private var polling = false

    func start() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: TickRules.notificationPollSeconds, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        timer.tolerance = 1
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private var enabled: Bool { NotificationsController.shared.enabled && SettingsStore.shared.bool("notify.peek") && !TopBarStyle.isSnapshot }

    private func poll() {
        guard enabled, !polling else {
            if !enabled { lastSeen = nil; lastStamp = nil }
            return
        }
        polling = true
        let known = lastStamp
        let hasBaseline = lastSeen != nil
        Task.detached(priority: .utility) {
            // Nothing was written to the store since the last read: skip the open and the query.
            let stamp = NotificationMirror.changeStamp()
            if hasBaseline, let stamp, stamp == known {
                await MainActor.run { [weak self] in self?.polling = false }
                return
            }
            let result = NotificationMirror.recent(limit: 6)
            await MainActor.run { [weak self] in
                self?.polling = false
                if case .success(let items) = result { self?.lastStamp = stamp; self?.handle(items) }
            }
        }
    }

    func handle(_ items: [MirroredNotification]) {
        guard let notch else { return }
        let store = SettingsStore.shared
        let busy = notch.model.presentation != .closed || notch.model.approval != nil || notch.model.completion != nil || notch.model.failure != nil
        let quiet = MeetingState.active
            || (AgentSettings.shared.quietInFullScreen && FullScreenDetector.frontAppIsFullScreen())
        // The first poll only sets the baseline, so notifications that were already there never flash.
        let context = NotificationPeekRules.Context(
            lastSeenID: lastSeen ?? NotificationPeekRules.newestID(items) ?? 0,
            muted: NotificationPeekRules.mutedSet(store.string("notify.mutedApps")),
            ownBundleID: Bundle.main.bundleIdentifier ?? "app.zeus.mac", notchBusy: busy, quiet: quiet)
        let pick = lastSeen == nil ? nil : NotificationPeekRules.next(from: items, now: Date(), context: context)
        if let newest = NotificationPeekRules.newestID(items), !busy || lastSeen == nil { lastSeen = max(newest, lastSeen ?? newest) }
        guard let pick else { return }
        let name = NotificationsController.shared.appName(pick.app)
        let text = NotificationPeekRules.line(for: pick, appName: name, showDetails: store.bool("notify.peekDetails") && !MeetingState.hideDetails)
        notch.showNotificationLine(.init(id: pick.id, app: pick.app, title: text.title, detail: text.detail))
    }
}
