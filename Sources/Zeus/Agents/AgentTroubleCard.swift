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
/// Says why, and offers the way back to its terminal.
struct AgentTroubleCard: View {
    enum Kind { case failed, stalled }

    let kind: Kind
    let sessionID: String
    let agent: String
    let project: String
    let reason: String
    var notice: FailedNoticeChrome.Layout? = nil
    let dismiss: () -> Void

    static var height: CGFloat { AgentCardLayout<EmptyView>.height }

    private var cardKind: AgentCardKind { kind == .failed ? .failed : .quiet }

    var body: some View {
        if kind == .failed, let notice {
            FailedNoticeBody(agent: agent, project: project, sessionID: sessionID, notice: notice, dismiss: dismiss)
        } else {
            AgentCardLayout(agent: agent, project: project, kind: cardKind, summary: reason, dismiss: dismiss) {
                if AgentTerminals.shared.canJump(to: sessionID) {
                    CardButton(title: "Open", tint: cardKind.tint, filled: true) {
                        AgentTerminals.shared.jump(to: sessionID)
                        dismiss()
                    }
                    .accessibilityHint("Brings \(agent)'s terminal forward.")
                }
            }
        }
    }
}

/// The red failure peek: every line of the reason, then Accept, which stays on screen.
private struct FailedNoticeBody: View {
    let agent: String
    let project: String
    let sessionID: String
    let notice: FailedNoticeChrome.Layout
    let dismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: FailedNoticeChrome.sectionGap) {
            HStack(spacing: 10) {
                BotAvatarView.forAgent(agent, state: AgentCardKind.failed.avatarState, size: 30)
                Text(agent)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.cloudPrimary)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .layoutPriority(3)
                if !MeetingState.hideDetails, !project.isEmpty {
                    Text(project)
                        .font(.system(size: 10.5, weight: .medium, design: .rounded))
                        .foregroundStyle(Theme.cloudQuiet)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                Spacer(minLength: 4)
                AgentStatusChip(kind: .failed)
            }
            .frame(height: FailedNoticeChrome.headerHeight)
            reasonLines
                .frame(height: notice.reasonHeight)
            HStack(spacing: 8) {
                if AgentTerminals.shared.canJump(to: sessionID) {
                    CardButton(title: "Open", tint: AgentCardKind.failed.tint, filled: false) {
                        AgentTerminals.shared.jump(to: sessionID)
                        dismiss()
                    }
                    .accessibilityHint("Brings \(agent)'s terminal forward.")
                }
                Spacer(minLength: 0)
                CardButton(title: FailedNoticeChrome.acceptTitle, tint: Theme.leaf, filled: true, action: dismiss)
                    .fixedSize(horizontal: true, vertical: false)
                    .layoutPriority(3)
                    .accessibilityHint("Clears this failure notice.")
            }
            .frame(height: FailedNoticeChrome.acceptRowHeight)
        }
        .padding(.horizontal, 2)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(agent). Failed. \(notice.notice)")
    }

    @ViewBuilder private var reasonLines: some View {
        let lines = VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(notice.lines.enumerated()), id: \.offset) { _, line in
                Text(line.isEmpty ? " " : line)
                    .font(.system(size: 11, design: .rounded))
                    .foregroundStyle(Theme.cloudSecondary)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, minHeight: FailedNoticeChrome.reasonLineHeight,
                           maxHeight: FailedNoticeChrome.reasonLineHeight, alignment: .leading)
            }
        }
        if notice.scrolls {
            PageScroll(.vertical) { lines.frame(maxWidth: .infinity, alignment: .leading) }
        } else {
            lines
        }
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
