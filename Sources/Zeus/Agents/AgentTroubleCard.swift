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
/// The reason is every word, on its own lines. Open sits under the words at the width of its title.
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

    /// The measured card. The peek window uses this same plan, so the frame is the card and not a clip of it.
    @MainActor
    static func plan(kind: Kind, sessionID: String, agent: String, project: String, reason: String,
                     barHeight: CGFloat) -> FailedNoticeCard.Plan {
        let hidden = MeetingState.hideDetails
        let status = (kind == .failed ? AgentCardKind.failed : AgentCardKind.quiet).label
        return FailedNoticeCard.plan(
            agent: agent,
            project: hidden || project.isEmpty ? "" : project,
            reason: hidden ? "Details hidden (Settings > Privacy)" : reason,
            status: status,
            actionTitle: AgentTerminals.shared.canJump(to: sessionID) ? "Open" : nil,
            barHeight: Double(barHeight))
    }

    private var plan: FailedNoticeCard.Plan {
        Self.plan(kind: kind, sessionID: sessionID, agent: agent, project: project, reason: reason, barHeight: barHeight)
    }

    private func points(_ value: Double) -> CGFloat { CGFloat(value) }

    var body: some View {
        let plan = self.plan
        HStack(alignment: .top, spacing: points(FailedNoticeCard.rowGap)) {
            BotAvatarView.forAgent(agent, state: cardKind.avatarState, size: points(FailedNoticeCard.avatar))
            VStack(alignment: .leading, spacing: 0) {
                header(plan)
                    .padding(.top, points(FailedNoticeCard.verticalPad))
                if plan.contentHeight > 0 {
                    words(plan)
                        .padding(.top, points(FailedNoticeCard.sectionGap))
                }
                if plan.actionTitle != nil {
                    openButton
                        .padding(.top, points(FailedNoticeCard.sectionGap))
                }
            }
            .padding(.bottom, points(FailedNoticeCard.verticalPad))
            .frame(maxWidth: .infinity, alignment: .leading)
            AgentCardDismissButton(action: dismiss)
        }
        .padding(.horizontal, points(FailedNoticeCard.cardPadX))
        .frame(height: points(plan.height), alignment: .top)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(plan.spoken)
    }

    private func header(_ plan: FailedNoticeCard.Plan) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if plan.statusOnHeader {
                HStack(spacing: points(FailedNoticeCard.headerGap)) {
                    Text(plan.agent)
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.cloudPrimary)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                    Spacer(minLength: points(FailedNoticeCard.headerGap))
                    AgentStatusChip(kind: cardKind)
                }
                .frame(height: points(plan.headerHeight))
            } else {
                ForEach(Array(plan.agentLines.enumerated()), id: \.offset) { _, line in
                    Text(line)
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.cloudPrimary)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .frame(height: points(FailedNoticeCard.lineHeight))
                }
                Color.clear.frame(height: points(FailedNoticeCard.sectionGap))
                AgentStatusChip(kind: cardKind)
                    .frame(height: points(FailedNoticeCard.chipHeight), alignment: .leading)
            }
        }
        .frame(height: points(plan.headerHeight), alignment: .top)
    }

    private func words(_ plan: FailedNoticeCard.Plan) -> some View {
        let block = wordBlock(plan)
        return Group {
            if plan.scrolls {
                ScrollView { block }
            } else {
                block
            }
        }
        .frame(height: points(plan.viewport), alignment: .top)
    }

    private func wordBlock(_ plan: FailedNoticeCard.Plan) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if !plan.projectLines.isEmpty {
                stacked(plan.projectLines, height: FailedNoticeCard.projectLineHeight,
                        font: .system(size: 10.5, weight: .medium, design: .rounded), color: Theme.cloudQuiet)
            }
            if !plan.projectLines.isEmpty, !plan.reasonLines.isEmpty {
                Color.clear.frame(height: points(FailedNoticeCard.sectionGap))
            }
            if !plan.reasonLines.isEmpty {
                stacked(plan.reasonLines, height: FailedNoticeCard.lineHeight,
                        font: .system(size: 11, design: .rounded), color: Theme.cloudSecondary)
            }
        }
        .frame(height: points(plan.contentHeight), alignment: .top)
    }

    private func stacked(_ lines: [String], height: Double, font: Font, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                Text(line)
                    .font(font)
                    .foregroundStyle(color)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .frame(height: points(height))
            }
        }
    }

    private var openButton: some View {
        CardButton(title: "Open", tint: cardKind.tint, filled: true) {
            AgentTerminals.shared.jump(to: sessionID)
            dismiss()
        }
        .fixedSize(horizontal: true, vertical: true)
        .frame(height: points(FailedNoticeCard.actionHeight), alignment: .leading)
        .accessibilityHint("Brings \(agent)'s terminal forward.")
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
